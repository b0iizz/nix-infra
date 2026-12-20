{
  lib,
  config,
  self,
  ...
}:
let
  rcfg = config.registry;
  cli = self.lib.cli;
  inherit (cli) relPath;

  hostsData = lib.mapAttrs (_name: host: {
    age = relPath host.hostkey.privateKeyFile;
    pub = relPath (host.path + "/host.pub");
    ageKey = relPath host.hostkey.agePrivateKeyFile;
    agePub = relPath (host.path + "/host-age.pub");
    targets = host.deploy.targetHosts;
    user = host.deploy.targetUser;
    sshOpts = host.deploy.sshOpts;
  }) rcfg.hosts;

  masterDir = relPath (rcfg.secretsDir + "/master");

  # A host with only one half of a key pair can neither decrypt nor be
  # encrypted to; `nix flake check` should catch that before a deploy does.
  halfPaired = lib.attrNames (
    lib.filterAttrs (
      _: host:
      builtins.pathExists host.hostkey.privateKeyFile != builtins.pathExists (host.path + "/host.pub")
      || builtins.pathExists host.hostkey.agePrivateKeyFile != (host.hostkey.agePublicKeyFile != null)
    ) rcfg.hosts
  );
in
{
  # The CLI reads this live (`nix eval .#hostKeysData`), so a host created
  # since the last build is known at once.
  flake.hostKeysData = hostsData;

  perSystem =
    { config, pkgs, ... }:
    let
      # Static host list: only used for tab completion, so staleness is fine.
      hostNames = pkgs.writeText "host-keys-hosts" (lib.concatStringsSep "\n" (lib.attrNames hostsData));

      host-keys = cli.mkCli pkgs {
        name = "host-keys";
        dataAttr = "hostKeysData";
        runtimeInputs = [
          pkgs.rage
          pkgs.age-plugin-fido2-hmac
          pkgs.age # age-plugin-pq: encrypting to a post-quantum master
          pkgs.gawk
          config.agenix-rekey.package
        ];

        completion = ''
          _host_keys() {
            local cur=''${COMP_WORDS[COMP_CWORD]} prev=''${COMP_WORDS[COMP_CWORD-1]}
            local cmd=''${COMP_WORDS[1]:-} opts=""

            if [ "$COMP_CWORD" -eq 1 ]; then
              mapfile -t COMPREPLY < <(compgen -W "list generate rotate deploy verify export show pub fingerprint completion help" -- "$cur")
              return
            fi
            [ "$prev" = --target ] && return

            case $cmd in
              generate) opts="--all" ;;
              rotate) opts="--only --rekey --deploy --local --target --restart-sshd" ;;
              deploy) opts="--local --target --restart-sshd" ;;
              verify) opts="--local --target" ;;
              show) opts="--yes --age" ;;
              pub) opts="--age" ;;
              completion)
                mapfile -t COMPREPLY < <(compgen -W "bash" -- "$cur")
                return
                ;;
            esac

            if [[ $cur == -* ]]; then
              mapfile -t COMPREPLY < <(compgen -W "$opts" -- "$cur")
              return
            fi

            case $cmd in
              generate | rotate | deploy | verify | show | pub | fingerprint)
                mapfile -t COMPREPLY < <(compgen -W "$(cat ${hostNames})" -- "$cur")
                ;;
              export)
                if [ "$COMP_CWORD" -eq 2 ]; then
                  mapfile -t COMPREPLY < <(compgen -W "$(cat ${hostNames})" -- "$cur")
                else
                  mapfile -t COMPREPLY < <(compgen -d -- "$cur")
                fi
                ;;
            esac
          }
          complete -F _host_keys host-keys
        '';

        text = ''
          master_dir=$root${lib.escapeShellArg masterDir}

          # Where NixOS (see secrets.nix) expects the host keys on the target.
          key_path=/etc/ssh/ssh_host_ed25519_key
          age_key_path=/etc/ssh/age_host_pq_key

          usage() {
            cat <<'EOF'
          Usage: host-keys <command> [args]

          A host has two keys, each stored age-encrypted to the master
          recipients in secrets/master/*.pub next to its plaintext public key:
            ssh  sshd's host key (ed25519), host.pub
            age  a post-quantum age identity (age-keygen -pq), host-age.pub;
                 agenix-rekey rekeys every host secret to it once it exists,
                 to the ssh key before that

          Commands:
            list                         Hosts, key state, deploy target
            generate <host>... | --all   Create the keys a host lacks
            rotate <host> [opts]         Replace the keys with fresh ones
                --only ssh|age             just this one
                --rekey                    run `agenix rekey` afterwards
                --deploy                   install the new key on the host afterwards
                (plus any deploy option below)
            deploy <host> [opts]         Install the key on the machine
                --local                    install on this machine
                --target [user@]addr       ssh there instead of the registry target
                --restart-sshd             restart sshd.service afterwards
            verify <host> [opts]         Check the machine has the registered key
                --local, --target          as for deploy
            export <host> <dir>          Write <dir>/etc/ssh/... for
                                         nixos-anywhere --extra-files <dir>
            show <host> [--yes] [--age]  Print the private ssh (or age) key to stdout
            pub <host> [--age]           Print the public ssh (or age) key
            fingerprint <host>           Print the ssh key's SHA256 fingerprint
            completion bash              Print the bash completion script:
                                         source <(host-keys completion bash)
            help

          Environment:
            FLAKE_ROOT  repository root (default: git toplevel or cwd)

          Without --local/--target, deploy and verify run locally if <host>
          is this machine's hostname, otherwise over ssh to the first of the
          registry's deploy.targetHosts that takes a login.

          deploy only talks to the machine holding the last committed key
          (git HEAD), so the private key can't go to an impostor. Without a
          committed key it falls back to accept-new.

          Typical rotation:  host-keys rotate <host> --rekey --deploy
          Then deploy the system as usual.
          EOF
          }

          kinds=(ssh age)
          # <host> [kind]: the encrypted private key, the public key
          age_path() { if [ "''${2:-ssh}" = age ]; then echo "$root$(field "$1" ageKey)"; else echo "$root$(field "$1" age)"; fi; }
          pub_path() { if [ "''${2:-ssh}" = age ]; then echo "$root$(field "$1" agePub)"; else echo "$root$(field "$1" pub)"; fi; }

          # <host> [kind] -> none | half | ok. A half pair means either nothing
          # can decrypt secrets for the host or nothing is encrypted to it:
          # never guess.
          key_state() {
            local a=0 p=0
            [ -f "$(age_path "$1" "''${2:-ssh}")" ] && a=1
            [ -f "$(pub_path "$1" "''${2:-ssh}")" ] && p=1
            case $a$p in
              00) echo none ;;
              11) echo ok ;;
              *) echo half ;;
            esac
          }
          die_half() {
            die "$1 has half a ''${2:-ssh} key pair ($(age_path "$1" "''${2:-ssh}"), $(pub_path "$1" "''${2:-ssh}")). Restore the missing half from git, or delete the other if nothing is encrypted to it yet."
          }

          recipient_args=()
          identity_args=()
          load_master() {
            shopt -s nullglob
            local f
            for f in "$master_dir"/*.pub; do recipient_args+=(-R "$f"); done
            for f in "$master_dir"/*.hmac; do identity_args+=(-i "$f"); done
            shopt -u nullglob
          }

          git_add() { git -C "$root" add -- "$@" 2>/dev/null || true; }

          # <host> [kind]
          decrypt() {
            local age
            age=$(age_path "$1" "''${2:-ssh}")
            [ -f "$age" ] || die "$1: no ''${2:-ssh} key at $age (run: host-keys generate $1)"
            load_master
            [ ''${#identity_args[@]} -gt 0 ] || die "no *.hmac in $master_dir"
            info "$1: touch your token if it blinks"
            rage -d "''${identity_args[@]}" "$age"
          }

          # <host> [kind]
          read_pub() {
            local pub
            pub=$(pub_path "$1" "''${2:-ssh}")
            [ -f "$pub" ] || die "$1: no ''${2:-ssh} public key at $pub"
            cat "$pub"
          }

          # -- generate ----------------------------------------------------

          # A post-quantum key encrypted to a classical master is only as
          # safe as the master, so refuse that (docs/pq-migration.md).
          master_is_pq() {
            local f
            for f in "$master_dir"/*.pub; do
              grep -q '^age1pq1' "$f" || return 1
            done
          }
          need_pq_master() {
            master_is_pq || die "a key in $master_dir is not post-quantum (age1pq1); refusing to encrypt a post-quantum host key to it"
          }

          # <host> <kind>
          gen_one() {
            local h=$1 kind=$2 age pub
            age=$(age_path "$h" "$kind")
            pub=$(pub_path "$h" "$kind")
            load_master
            [ ''${#recipient_args[@]} -gt 0 ] || die "no master *.pub in $master_dir"

            mk_tmp
            if [ "$kind" = age ]; then
              need_pq_master
              age-keygen -pq -o "$tmp/key" 2>"$tmp/keygen.log" || { cat "$tmp/keygen.log" >&2; exit 1; }
              age-keygen -y "$tmp/key" >"$tmp/key.pub"
            else
              ssh-keygen -q -t ed25519 -N "" -C "" -f "$tmp/key"
            fi
            mkdir -p "$(dirname "$age")" "$(dirname "$pub")"
            rage -a -e "''${recipient_args[@]}" -o "$age.new" "$tmp/key"
            awk '{ print $1, $2 }' "$tmp/key.pub" | sed 's/ $//' >"$pub.new"
            mv -f "$age.new" "$age"
            mv -f "$pub.new" "$pub"
            # Don't keep the plaintext around for the rest of the run.
            cleanup
            tmp=
            # Flakes only see tracked files.
            git_add "$age" "$pub"
            info "$h: wrote ''${age#"$root"/} and ''${pub#"$root"/}"
          }

          # Creates the keys of <host> that are missing; $made says whether
          # there were any. (Not a return code: `f || ...` turns off errexit
          # inside f.)
          made=0
          gen_missing() {
            local h=$1 kind
            made=0
            for kind in "''${kinds[@]}"; do
              case $(key_state "$h" "$kind") in
                half) die_half "$h" "$kind" ;;
                none)
                  if [ "$kind" = age ] && ! master_is_pq; then
                    info "$h: no age key yet: the master is not post-quantum (docs/pq-migration.md)"
                    continue
                  fi
                  gen_one "$h" "$kind"
                  made=1
                  ;;
              esac
            done
          }

          cmd_generate() {
            local all=0 hosts=() h kind
            while [ $# -gt 0 ]; do
              case $1 in
                --all) all=1 ;;
                -*) die "generate: unknown option $1" ;;
                *) hosts+=("$1") ;;
              esac
              shift
            done
            if [ $all = 1 ]; then
              mapfile -t hosts < <(all_hosts)
              for h in "''${hosts[@]}"; do
                gen_missing "$h"
                [ $made = 1 ] || info "$h: already has its keys, skipping"
              done
              return
            fi
            [ ''${#hosts[@]} -gt 0 ] || die "generate: give hosts or --all"
            for h in "''${hosts[@]}"; do
              need_host "$h"
              for kind in "''${kinds[@]}"; do
                [ "$(key_state "$h" "$kind")" != half ] || die_half "$h" "$kind"
              done
            done
            for h in "''${hosts[@]}"; do
              [ "$(key_state "$h" ssh)$(key_state "$h" age)" != okok ] || die "$h: already has its keys; use 'rotate' to replace them"
            done
            for h in "''${hosts[@]}"; do gen_missing "$h"; done
          }

          # -- deploy / verify ---------------------------------------------

          # Sets $mode (local|ssh) and the $targets to pick_dest from.
          mode=
          dest=
          targets=()
          resolve_target() {
            local h=$1 force_local=$2 target=$3
            if [ "$force_local" = 1 ]; then
              mode=local
              return
            fi
            targets=("$target")
            if [ -z "$target" ]; then
              if [ "$h" = "$(uname -n)" ]; then
                mode=local
                return
              fi
              mapfile -t targets < <(jq -r --arg h "$h" '.[$h].targets[]' <<<"$data")
              [ "''${#targets[@]}" -gt 0 ] || die "$h: no deploy.targetHosts and not this machine; pass --target"
            fi
            mode=ssh
          }

          # POSIX sh, no single quotes: it is passed through `sh -c '...'`.
          # shellcheck disable=SC2016
          install_script='set -eu; umask 077; d=/etc/ssh; mkdir -p "$d"; read -r pub; cat > "$d/.host_key.new"; chmod 600 "$d/.host_key.new"; command -v ssh-keygen >/dev/null || { echo "ssh-keygen is missing, cannot check the key, aborting" >&2; rm -f "$d/.host_key.new"; exit 1; }; got=$(ssh-keygen -y -f "$d/.host_key.new" | cut -d" " -f2); want=$(echo "$pub" | cut -d" " -f2); [ "$got" = "$want" ] || { echo "host key does not match public key, aborting" >&2; rm -f "$d/.host_key.new"; exit 1; }; printf "%s\n" "$pub" > "$d/.host_key.pub.new"; chmod 644 "$d/.host_key.pub.new"; mv -f "$d/.host_key.new" "$d/ssh_host_ed25519_key"; mv -f "$d/.host_key.pub.new" "$d/ssh_host_ed25519_key.pub"'

          # The same for the age key, minus the check: hosts have no
          # age-keygen, so deploy_one checks the pair before sending it.
          # shellcheck disable=SC2016
          age_install_script='set -eu; umask 077; d=/etc/ssh; mkdir -p "$d"; read -r pub; cat > "$d/.age_key.new"; chmod 400 "$d/.age_key.new"; [ -s "$d/.age_key.new" ] || { echo "empty age key, aborting" >&2; rm -f "$d/.age_key.new"; exit 1; }; printf "%s\n" "$pub" > "$d/.age_key.pub.new"; chmod 644 "$d/.age_key.pub.new"; mv -f "$d/.age_key.new" "$d/age_host_pq_key"; mv -f "$d/.age_key.pub.new" "$d/age_host_pq_key.pub"'

          parse_target_opts() {
            force_local=0 target="" restart=0 rest=()
            while [ $# -gt 0 ]; do
              case $1 in
                --local) force_local=1 ;;
                --target) target=''${2:?--target needs a value}; shift ;;
                --restart-sshd) restart=1 ;;
                *) rest+=("$1") ;;
              esac
              shift
            done
          }

          # The key the machine serves now: the last committed host.pub
          # (during a rotation the working tree already holds the new one).
          # Writes it to $tmp/<host>.committed.pub; fails if never committed.
          committed_pub() {
            local rel
            rel=$(field "$1" pub)
            git -C "$root" show "HEAD:''${rel#/}" >"$tmp/$1.committed.pub" 2>/dev/null
          }

          # Installs every key <host> has (the ssh key, and the age key once
          # there is one).
          deploy_one() {
            local h=$1 force_local=$2 target=$3 restart=$4 kind key pub script pin="" sudo="" got
            local -A keys=() pubs=() scripts=()
            resolve_target "$h" "$force_local" "$target"
            # touch the token before any ssh/sudo prompt
            for kind in "''${kinds[@]}"; do
              case $(key_state "$h" "$kind") in
                half) die_half "$h" "$kind" ;;
                none) continue ;;
              esac
              pubs[$kind]=$(read_pub "$h" "$kind")
              keys[$kind]=$(decrypt "$h" "$kind")
            done
            [ -n "''${keys[ssh]:-}" ] || die "$h: no ssh key (run: host-keys generate $h)"
            scripts[ssh]=$install_script
            if [ "$restart" = 1 ]; then scripts[ssh]="''${scripts[ssh]}; systemctl restart sshd.service"; fi
            if [ -n "''${keys[age]:-}" ]; then
              got=$(printf '%s\n' "''${keys[age]}" | age-keygen -y)
              [ "$got" = "''${pubs[age]}" ] || die "$h: the age key does not match host-age.pub, aborting"
              scripts[age]=$age_install_script
            fi

            if [ "$mode" = local ]; then
              if [ "$(id -u)" -ne 0 ]; then sudo=sudo; fi
            else
              mk_tmp
              if committed_pub "$h"; then pin=$tmp/$h.committed.pub; fi
              ssh_setup "$h" "$pin"
              pick_dest "$h" "$(field "$h" user)" "''${targets[@]}"
              if [ "''${dest%@*}" != root ]; then sudo="sudo -n"; fi
            fi
            # age first: restarting sshd could cut the shared connection
            for kind in age ssh; do
              [ -n "''${keys[$kind]:-}" ] || continue
              key=''${keys[$kind]} pub=''${pubs[$kind]} script=''${scripts[$kind]}
              if [ "$mode" = local ]; then
                info "$h: installing the $kind key locally"
                { echo "$pub"; printf '%s\n' "$key"; } | $sudo sh -c "$script"
              else
                info "$h: installing the $kind key on $dest"
                # shellcheck disable=SC2029
                { echo "$pub"; printf '%s\n' "$key"; } | ssh "''${sshopts[@]}" "$dest" "$sudo sh -c '$script'"
              fi
            done
          }

          cmd_deploy() {
            parse_target_opts "$@"
            set -- "''${rest[@]}"
            need_host "''${1:-}"
            [ $# -eq 1 ] || die "deploy: expected exactly one host"
            deploy_one "$1" "$force_local" "$target" "$restart"
          }

          # Not pinned: it sends nothing secret and reports a mismatch itself.
          cmd_verify() {
            parse_target_opts "$@"
            set -- "''${rest[@]}"
            need_host "''${1:-}"
            local h=$1 want got want_age="" got_age=""
            want=$(read_pub "$h" | awk '{ print $2 }')
            [ "$(key_state "$h" age)" != ok ] || want_age=$(read_pub "$h" age)
            resolve_target "$h" "$force_local" "$target"
            # The age key's public half as deploy wrote it ("none" if missing).
            local read_age="cat $age_key_path.pub 2>/dev/null || echo none"
            if [ "$mode" = local ]; then
              got=$(awk '{ print $2 }' "$key_path.pub")
              [ -z "$want_age" ] || got_age=$(sh -c "$read_age")
            else
              mapfile -t sshopts < <(jq -r --arg h "$h" '.[$h].sshOpts[]' <<<"$data")
              mk_tmp
              # one login for pick_dest and the reads, as in ssh_setup
              sshopts+=(-o ControlMaster=auto -o "ControlPath=$tmp/%C" -o ControlPersist=30m)
              pick_dest "$h" "$(field "$h" user)" "''${targets[@]}"
              # shellcheck disable=SC2029
              got=$(ssh "''${sshopts[@]}" "$dest" cat "$key_path.pub" | awk '{ print $2 }')
              # shellcheck disable=SC2029
              [ -z "$want_age" ] || got_age=$(ssh "''${sshopts[@]}" "$dest" "$read_age")
            fi
            if [ "$got" = "$want" ]; then
              info "$h: OK, machine has the registered ssh key"
            else
              die "$h: MISMATCH, machine has ssh key '$got', registry has '$want'"
            fi
            if [ -z "$want_age" ]; then
              info "$h: no age key registered"
            elif [ "$got_age" = "$want_age" ]; then
              info "$h: OK, machine has the registered age key"
            else
              die "$h: MISMATCH, machine's age key is not host-age.pub (run: host-keys deploy $h)"
            fi
          }

          cmd_export() {
            [ $# -eq 2 ] || die "export: expected <host> <dir>"
            need_host "$1"
            local h=$1 dir=$2/etc/ssh
            local pub key age_pub="" age_key=""
            [ "$(key_state "$h" age)" != half ] || die_half "$h" age
            pub=$(read_pub "$h")
            key=$(decrypt "$h")
            case $(key_state "$h" age) in
              ok)
                age_pub=$(read_pub "$h" age)
                age_key=$(decrypt "$h" age)
                ;;
            esac
            (
              umask 077
              mkdir -p "$dir"
              printf '%s\n' "$key" >"$dir/ssh_host_ed25519_key"
              printf '%s\n' "$pub" >"$dir/ssh_host_ed25519_key.pub"
              if [ -n "$age_key" ]; then
                printf '%s\n' "$age_key" >"$dir/age_host_pq_key"
                printf '%s\n' "$age_pub" >"$dir/age_host_pq_key.pub"
                chmod 400 "$dir/age_host_pq_key"
                chmod 644 "$dir/age_host_pq_key.pub"
              fi
              chmod 755 "$2/etc" "$dir"
              chmod 644 "$dir/ssh_host_ed25519_key.pub"
            )
            info "$h: wrote $dir; use: nixos-anywhere --extra-files $2 ..."
          }

          # -- rotate ------------------------------------------------------

          cmd_rotate() {
            local do_rekey=0 do_deploy=0 only="" kind args=()
            while [ $# -gt 0 ]; do
              case $1 in
                --rekey) do_rekey=1 ;;
                --deploy) do_deploy=1 ;;
                --only)
                  only=''${2:?--only needs ssh or age}
                  shift
                  ;;
                *) args+=("$1") ;;
              esac
              shift
            done
            case $only in
              "") ;;
              ssh | age) kinds=("$only") ;;
              *) die "rotate: --only takes ssh or age" ;;
            esac
            # Before the post-quantum master there is no age key to rotate:
            # failing after the ssh key was replaced would leave it half done.
            [ -n "$only" ] || master_is_pq || kinds=(ssh)
            parse_target_opts "''${args[@]}"
            set -- "''${rest[@]}"
            need_host "''${1:-}"
            [ $# -eq 1 ] || die "rotate: expected exactly one host"
            local h=$1
            for kind in "''${kinds[@]}"; do
              case $(key_state "$h" "$kind") in
                half) die_half "$h" "$kind" ;;
                none) info "$h: had no $kind key, generating a first one" ;;
              esac
            done
            for kind in "''${kinds[@]}"; do gen_one "$h" "$kind"; done
            kinds=(ssh age) # deploy installs whatever the host has
            if [ $do_rekey = 1 ]; then
              info "rekeying secrets"
              (cd "$root" && agenix rekey -a)
            fi
            if [ $do_deploy = 1 ]; then
              deploy_one "$h" "$force_local" "$target" "$restart"
            else
              info "$h: not deployed yet; run: host-keys deploy $h (before committing the new key)"
            fi
            [ $do_rekey = 1 ] || info "run 'agenix rekey -a' so secrets are encrypted to the new key"
            info "order matters: key on the host BEFORE the system with rekeyed secrets is switched"
            [ "$only" = age ] || info "sshd serves the ssh key: update known_hosts after deploying"
          }

          # -- read access -------------------------------------------------

          cmd_show() {
            local yes=0 h="" kind=ssh
            for a in "$@"; do
              case $a in
                --yes) yes=1 ;;
                --age) kind=age ;;
                *) h=$a ;;
              esac
            done
            need_host "$h"
            if [ -t 1 ] && [ $yes = 0 ]; then
              die "refusing to print a private key to a terminal; pipe it or pass --yes"
            fi
            decrypt "$h" "$kind"
          }

          cmd_pub() {
            local h="" kind=ssh a
            for a in "$@"; do
              case $a in
                --age) kind=age ;;
                *) h=$a ;;
              esac
            done
            need_host "$h"
            read_pub "$h" "$kind"
          }

          cmd_fingerprint() {
            need_host "''${1:-}"
            read_pub "$1" | ssh-keygen -lf - | awk '{ print $2 }'
          }

          cmd_list() {
            local h target state age
            printf '%-24s %-52s %-6s %s\n' HOST KEY AGE TARGET
            while read -r h; do
              case $(key_state "$h") in
                ok) state=$(ssh-keygen -lf "$(pub_path "$h")" | awk '{ print $2 }') ;;
                half) state="HALF A PAIR, repair before deploying" ;;
                none) state="none (run: host-keys generate $h)" ;;
              esac
              age=$(key_state "$h" age)
              target=$(jq -r --arg h "$h" '.[$h].targets | join(",")' <<<"$data")
              printf '%-24s %-52s %-6s %s\n' "$h" "$state" "$age" "''${target:-local only}"
            done < <(all_hosts)
          }

          [ $# -gt 0 ] || { usage; exit 1; }
          cmd=$1
          shift
          # Once, here: the helpers run in $(...) subshells, which can't
          # keep what they load.
          case $cmd in
            completion | help | -h | --help) ;;
            *) load_data ;;
          esac
          case $cmd in
            list) cmd_list ;;
            generate) cmd_generate "$@" ;;
            rotate) cmd_rotate "$@" ;;
            deploy) cmd_deploy "$@" ;;
            verify) cmd_verify "$@" ;;
            export) cmd_export "$@" ;;
            show | cat | private) cmd_show "$@" ;;
            pub | public) cmd_pub "$@" ;;
            fingerprint) cmd_fingerprint "$@" ;;
            completion) print_completion "$@" ;;
            help | -h | --help) usage ;;
            *) usage; die "unknown command '$cmd'" ;;
          esac
        '';
      };
    in
    {
      packages.host-key-cli = host-keys;
      make-shells.default = cli.shellFor host-keys;

      checks.host-keys = pkgs.runCommand "check-host-keys" { } (
        if halfPaired == [ ] then
          "touch $out"
        else
          ''
            echo "hosts with half a host key pair: ${toString halfPaired}" >&2
            echo "run: host-keys list" >&2
            exit 1
          ''
      );
    };
}
