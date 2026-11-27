# Applies the desired Jellyfin setup (JSON, argument 1, built by
# modules/roles/jellyfin.nix) to the running server through its API: first-run
# wizard, plugin repositories, libraries, plugins, network and users. Run it
# again and nothing changes: each change prints "changed: ...", nothing else.
set -euo pipefail

desired=$1
base=$(jq -r .baseUrl "$desired")
state_file=$(jq -r .stateFile "$desired")
client='MediaBrowser Client="jellyfin-setup", Device="nixos", DeviceId="jellyfin-setup", Version="1"'
restart=0
plugins_dir=$(jq -r .pluginsDir "$desired")
shopt -s nullglob

# The Authorization header (later with the session token) lives in a file, so it
# is not in the arguments of curl, which other users can read in the process
# list; passwords likewise go from their files into jq.
hdr=$(mktemp)
logout() {
  curl -sS -X POST -H "@$hdr" "$base/Sessions/Logout" >/dev/null 2>&1 || true
  rm -f "$hdr"
}
trap logout EXIT
printf 'Authorization: %s\n' "$client" >"$hdr"
d() { jq -r "$@" "$desired"; }
urlenc() { jq -rn --arg s "$1" '$s | @uri'; }
changed() { echo "changed: $*"; }
get() { curl -sS --fail-with-body -H "@$hdr" "$base$1"; }
del() { curl -sS --fail-with-body -X DELETE -H "@$hdr" "$base$1"; }
# method, path, JSON body (on stdin: a body can hold a password)
send() {
  printf '%s' "$3" | curl -sS --fail-with-body -X "$1" -H "@$hdr" \
    -H 'Content-Type: application/json' --data-binary @- "$base$2"
}

# Two versions of one plugin in the plugins folder make Jellyfin exit at start
# (the two assemblies clash) and stay down, so keep the newest of each declared
# plugin. Sets removed=1 when it deleted something.
removed=0
dedupe_plugins() {
  local name dirs stale
  while read -r name; do
    dirs=("$plugins_dir/$name"_*/)
    [ "${#dirs[@]}" -gt 1 ] || continue
    mapfile -t stale < <(printf '%s\n' "${dirs[@]%/}" | sort -V | head -n -1)
    rm -r -- "${stale[@]}"
    removed=1
    changed "plugin $name: removed old ${stale[*]##*/}"
  done < <(d '.plugins | keys[]')
}

# Up when the public info answers and the startup pages do: until then it is
# still migrating (the first start of a new major version takes minutes).
wait_api() {
  local ok=0 info startup state
  for _ in $(seq 300); do
    # a server that is down will not come up by waiting: say why
    state=$(systemctl is-active jellyfin.service || true)
    case $state in
    inactive | failed)
      journalctl -u jellyfin.service -n 20 --no-pager >&2
      echo "jellyfin.service is $state" >&2
      exit 1
      ;;
    esac
    info=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$base/System/Info/Public" || true)
    startup=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$base/Startup/Configuration" || true)
    if [ "$info" = 200 ] && { [ "$startup" = 200 ] || [ "$startup" = 204 ] || [ "$startup" = 401 ]; }; then
      ok=$((ok + 1))
    else
      ok=0
    fi
    [ "$ok" -ge 3 ] && return 0
    sleep 1
  done
  echo "Jellyfin did not come up" >&2
  exit 1
}

dedupe_plugins
[ "$removed" = 0 ] || systemctl restart jellyfin.service
wait_api
admin=$(d .admin.name)
admin_pw_file=$(d .admin.passwordFile)

if [ "$(curl -sS "$base/System/Info/Public" | jq -r .StartupWizardCompleted)" != true ]; then
  send POST /Startup/Configuration '{"UICulture":"en-US","MetadataCountryCode":"US","PreferredMetadataLanguage":"en"}' >/dev/null
  get /Startup/User >/dev/null # the server creates its first user on this call
  send POST /Startup/User "$(jq -n --arg n "$admin" --rawfile p "$admin_pw_file" '{Name: $n, Password: ($p | sub("\n+$"; ""))}')" >/dev/null
  send POST /Startup/RemoteAccess '{"EnableRemoteAccess":true}' >/dev/null
  send POST /Startup/Complete '' >/dev/null
  changed "setup wizard, first admin $admin"
  sleep 3
fi

# ponytail: the script's password cannot be rotated from the file alone. This
# login fails when the file differs from the password set. Jellyfin 12 will
# not open the wizard again once an admin exists, so rotate in this order:
# change the password with the old one (POST /Users/<id>/Password with
# CurrentPw and NewPw, or the dashboard), then deploy the new file. Upgrade: an
# API key put into the database.
login=$(send POST /Users/AuthenticateByName \
  "$(jq -n --arg n "$admin" --rawfile p "$admin_pw_file" '{Username: $n, Pw: ($p | sub("\n+$"; ""))}')")
token=$(jq -r .AccessToken <<<"$login")
admin_id=$(jq -r .User.Id <<<"$login")
printf 'Authorization: %s, Token="%s"\n' "$client" "$token" >"$hdr"

# the script's own account: an admin that is not on the login screen
policy=$(get "/Users/$admin_id" | jq -c .Policy)
want=$(jq -c '. + {IsAdministrator: true, IsHidden: true, IsDisabled: false}' <<<"$policy")
if [ "$want" != "$policy" ]; then
  send POST "/Users/$admin_id/Policy" "$want" >/dev/null
  changed "admin account policy"
fi

# -- plugin repositories (added, never removed)
conf=$(get /System/Configuration)
new=$(jq -c --argjson want "$(d -c .pluginRepositories)" '
  .PluginRepositories as $have
  | .PluginRepositories += [
      $want | to_entries[]
      | select(.value as $u | $have | map(.Url) | index($u) | not)
      | {Name: .key, Url: .value, Enabled: true}
    ]' <<<"$conf")
if [ "$new" != "$(jq -c . <<<"$conf")" ]; then
  send POST /System/Configuration "$new" >/dev/null
  changed "plugin repositories"
fi

# -- the server's own configurations (system, network, branding, encoding, ...):
# the declared keys merged into what the server has.
# ponytail: a key is only set; when it leaves the list the server keeps the value.
mapfile -t keys < <(d '.settings | keys[]')
for key in "${keys[@]}"; do
  path=/System/Configuration
  if [ "$key" != system ]; then path=/System/Configuration/$key; fi
  conf=$(get "$path")
  new=$(jq -c --argjson want "$(d -c --arg k "$key" '.settings[$k]')" '. * $want' <<<"$conf")
  if [ "$new" != "$(jq -c . <<<"$conf")" ]; then
    send POST "$path" "$new" >/dev/null
    changed "settings $key"
    # the proxies and ports are read at start
    if [ "$key" = network ]; then restart=1; fi
  fi
done

# -- the login screen image, uploaded when its file changes or the server has none
splash=$(d '.splashscreen // empty')
splash_hash=$(jq -r '.splash // ""' "$state_file" 2>/dev/null || true)
if [ -n "$splash" ]; then
  hash=$(sha256sum <"$splash" | cut -d' ' -f1)
  has=$(curl -s -o /dev/null -w '%{http_code}' "$base/Branding/Splashscreen" || true)
  if [ "$hash" != "$splash_hash" ] || [ "$has" != 200 ]; then
    case $splash in *.png) type=image/png ;; *) type=image/jpeg ;; esac
    # the API takes the image as base64 text
    base64 -w0 "$splash" | curl -sS --fail-with-body -X POST -H "@$hdr" -H "Content-Type: $type" \
      --data-binary @- "$base/Branding/Splashscreen" >/dev/null
    changed "login screen image"
  fi
  splash_hash=$hash
fi

# -- libraries (created and their paths reconciled, never deleted)
# ponytail: a changed type is refused; delete that library in the dashboard.
folders=$(get /Library/VirtualFolders)
while read -r lib; do
  name=$(jq -r .key <<<"$lib")
  type=$(jq -r .value.type <<<"$lib")
  have=$(jq -c --arg n "$name" '.[] | select(.Name == $n)' <<<"$folders")
  if [ -z "$have" ]; then
    send POST "/Library/VirtualFolders?name=$(urlenc "$name")&collectionType=$type&refreshLibrary=true" \
      "$(jq -c '{LibraryOptions: {PathInfos: [.value.paths[] | {Path: .}]}}' <<<"$lib")" >/dev/null
    changed "library $name"
    have=$(get /Library/VirtualFolders | jq -c --arg n "$name" '.[] | select(.Name == $n)')
  fi
  if [ "$(jq -r '.CollectionType // ""' <<<"$have")" != "$type" ]; then
    echo "library $name exists with another type; delete it in the dashboard first" >&2
    exit 1
  fi
  while read -r path; do
    [ -z "$path" ] && continue
    if ! jq -e --arg p "$path" '.Locations | index($p)' <<<"$have" >/dev/null; then
      send POST /Library/VirtualFolders/Paths \
        "$(jq -nc --arg n "$name" --arg p "$path" '{Name: $n, PathInfo: {Path: $p}}')" >/dev/null
      changed "library $name: add $path"
    fi
  done < <(jq -r '.value.paths[]' <<<"$lib")
  while read -r path; do
    [ -z "$path" ] && continue
    if ! jq -e --arg p "$path" '.value.paths | index($p)' <<<"$lib" >/dev/null; then
      del "/Library/VirtualFolders/Paths?name=$(urlenc "$name")&path=$(urlenc "$path")" >/dev/null
      changed "library $name: remove $path"
    fi
  done < <(jq -r '.Locations[]' <<<"$have")
  # the options, from the server's current state (the paths above are part of it)
  have=$(get /Library/VirtualFolders | jq -c --arg n "$name" '.[] | select(.Name == $n)')
  current=$(jq -c .LibraryOptions <<<"$have")
  merged=$(jq -c --argjson want "$(jq -c .value.options <<<"$lib")" '. * $want' <<<"$current")
  if [ "$merged" != "$current" ]; then
    send POST /Library/VirtualFolders/LibraryOptions \
      "$(jq -nc --arg id "$(jq -r .ItemId <<<"$have")" --argjson o "$merged" '{Id: $id, LibraryOptions: $o}')" >/dev/null
    changed "library $name: options"
  fi
done < <(d -c '.libraries | to_entries[]')
folders=$(get /Library/VirtualFolders)

# -- plugins, from the repositories above; they load after a restart
plugins=$(get /Plugins)
while read -r plugin; do
  name=$(jq -r .key <<<"$plugin")
  version=$(jq -r .value <<<"$plugin")
  have=$(jq -r --arg n "$name" '[.[] | select(.Name == $n) | .Version][0] // ""' <<<"$plugins")
  if [ "$have" != "$version" ]; then
    send POST "/Packages/Installed/$(urlenc "$name")?version=$(urlenc "$version")" '' >/dev/null
    changed "plugin $name $version"
    restart=1
  fi
done < <(d -c '.plugins | to_entries[]')

# Plugins load when the server starts: restart now, so that what was just
# installed (or a changed network setting) is there to be configured below.
if [ "$restart" = 1 ]; then
  dedupe_plugins
  systemctl restart jellyfin.service
  wait_api
  restart=0
fi

# Each declared plugin must now be there at its version. Jellyfin installs
# another version when the one asked for does not fit its own, and marks a
# plugin that failed to load: that is only a warning, as a plugin without
# settings does not stop the rest; its settings fail with a 404 just below.
plugins=$(get /Plugins)
while read -r plugin; do
  name=$(jq -r .key <<<"$plugin")
  version=$(jq -r .value <<<"$plugin")
  got=$(jq -r --arg n "$name" '[.[] | select(.Name == $n) | "\(.Version) \(.Status)"][0] // "missing"' <<<"$plugins")
  if [ "${got% *}" != "$version" ]; then
    echo "plugin $name: declared $version, Jellyfin has: $got (see the repository's manifest for versions that fit this Jellyfin)" >&2
    exit 1
  fi
  [ "${got#* }" = Active ] || echo "warning: plugin $name is ${got#* }, not Active" >&2
done < <(d -c '.plugins | to_entries[]')

# -- plugin settings, by the plugin's name in the dashboard, merged into its
# configuration. ponytail: the values are in the Nix store, so no passwords;
# add a file reference (like the users' passwordFile) when one is needed.
mapfile -t plugin_names < <(d '.pluginSettings | keys[]')
for name in "${plugin_names[@]}"; do
  id=$(jq -r --arg n "$name" '[.[] | select(.Name == $n) | .Id][0] // empty' <<<"$plugins")
  if [ -z "$id" ]; then
    echo "plugin $name is not installed: declare it in jellyfin.plugins, by the name the dashboard shows" >&2
    exit 1
  fi
  conf=$(get "/Plugins/$id/Configuration")
  new=$(jq -c --argjson want "$(d -c --arg n "$name" '.pluginSettings[$n]')" '. * $want' <<<"$conf")
  if [ "$new" != "$(jq -c . <<<"$conf")" ]; then
    send POST "/Plugins/$id/Configuration" "$new" >/dev/null
    changed "plugin $name: settings"
  fi
done

# -- users
# The state file lists the declared users with the hash of the password file
# last applied; it decides which users to delete when pruning is off, and
# whether a password changed.
users=$(get /Users)
mapfile -t names < <(d '.users | keys[]')
new_state='{}'
for name in "${names[@]}"; do
  lc=${name,,}
  pw_file=$(d --arg n "$name" '.users[$n].passwordFile')
  hash=$(sha256sum <"$pw_file" | cut -d' ' -f1)
  old=$(jq -r --arg n "$lc" '.users[$n] // ""' "$state_file" 2>/dev/null || true)
  id=$(jq -r --arg n "$lc" '.[] | select(.Name | ascii_downcase == $n) | .Id' <<<"$users")
  if [ -z "$id" ]; then
    id=$(send POST /Users/New \
      "$(jq -n --arg n "$name" --rawfile p "$pw_file" '{Name: $n, Password: ($p | sub("\n+$"; ""))}')" | jq -r .Id)
    changed "user $name created"
  elif [ "$hash" != "$old" ]; then
    # reset, then set: setting needs the current password, a reset one is empty.
    # An admin cannot be reset: demote it for now, the policy below restores it.
    send POST "/Users/$id/Policy" "$(get "/Users/$id" | jq -c '.Policy | .IsAdministrator = false')" >/dev/null
    send POST "/Users/$id/Password" '{"ResetPassword":true}' >/dev/null
    send POST "/Users/$id/Password" \
      "$(jq -n --rawfile p "$pw_file" '{CurrentPw: "", NewPw: ($p | sub("\n+$"; ""))}')" >/dev/null
    changed "user $name: password"
  fi
  new_state=$(jq -c --arg n "$lc" --arg h "$hash" '. + {($n): $h}' <<<"$new_state")

  want=$(d -c --arg n "$name" '.users[$n].libraries')
  ids=$(jq -c --argjson want "$want" '
    if $want == null then [] else [.[] | select(.Name | IN($want[])) | .ItemId] end' <<<"$folders")
  if [ "$want" != null ] && [ "$(jq length <<<"$want")" != "$(jq length <<<"$ids")" ]; then
    echo "user $name: a library listed for it is not declared" >&2
    exit 1
  fi
  current=$(get "/Users/$id" | jq -c .Policy)
  policy=$(jq -c --argjson ids "$ids" \
    --argjson extra "$(d -c --arg n "$name" '.users[$n].policy')" \
    --argjson admin "$(d --arg n "$name" '.users[$n].admin')" \
    --argjson disabled "$(d --arg n "$name" '.users[$n].disabled')" \
    --argjson all "$([ "$want" = null ] && echo true || echo false)" \
    '. + $extra + {IsAdministrator: $admin, IsDisabled: $disabled, IsHidden: false, EnableAllFolders: $all, EnabledFolders: $ids}' <<<"$current")
  if [ "$policy" != "$current" ]; then
    send POST "/Users/$id/Policy" "$policy" >/dev/null
    changed "user $name: policy"
  fi
done

# Pruning on: every user that is not declared goes. Off: only those this
# script put in the state file before, like NixOS's declarative users.
users=$(get /Users)
keep=$(d -c '[.users | keys[] | ascii_downcase] + [.admin.name | ascii_downcase]')
if [ "$(d .pruneUsers)" = true ]; then
  doomed=$(jq -r --argjson keep "$keep" \
    '.[] | select(.Name | ascii_downcase | IN($keep[]) | not) | .Id + " " + .Name' <<<"$users")
else
  managed=$(jq -c '.users // {} | keys' "$state_file" 2>/dev/null || echo '[]')
  doomed=$(jq -r --argjson keep "$keep" --argjson managed "$managed" \
    '.[] | select(.Name | ascii_downcase | IN($managed[]) and (IN($keep[]) | not)) | .Id + " " + .Name' <<<"$users")
fi
if [ -n "$doomed" ]; then
  while read -r id name; do
    del "/Users/$id" >/dev/null
    changed "user $name deleted"
  done <<<"$doomed"
fi

jq -nc --argjson u "$new_state" --arg s "$splash_hash" '{users: $u, splash: $s}' >"$state_file.tmp"
mv "$state_file.tmp" "$state_file"

if [ "$restart" = 1 ]; then
  systemctl restart jellyfin.service
  wait_api
fi
