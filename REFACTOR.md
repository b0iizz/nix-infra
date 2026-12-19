# Refactor plan (started 2026-12-19)

The refactor agreed on 2026-12-19, cut into sessions. Each session leaves `main` working: checks green, and the hardware checked where the session says so. Delete this file in the last session.

## Goals

1. **Wrapper engine:** replace infuse (`modules/lib/wrappers.nix`) with nix-wrapper-modules (github:nix-community/nix-wrapper-modules). Use its core (`evalPackage`, `.wrap`) with our own program modules, not its ready-made ones. files, theme and persist become modules that every wrapper imports, and `passthru.persist` stays, so `modules/impermanence.nix` does not change.
2. **Desktop overhaul, dendritic:**
   - niri is the only compositor. hyprland and sway go. Features write niri config directly, with no compositor layer of our own.
   - Startup programs become systemd user units started by `graphical-session.target`. The launcher's terminal becomes `xdg-terminal-exec`.
   - Aspects instead of `enable` options. `desktop` is built from many files that all write `flake.modules.nixos.desktop`. `greeter`, `drives` and `fingerprint` are their own aspects, and `greeter` and `drives` import `desktop`. Facts about the hardware (battery, Wi-Fi, Bluetooth) come from the facter report.
   - A static QML tree: one project, with `Shell.qml` and `Greeter.qml` as its entry points. Nix provides only `ShellData.json` and picks which folders get copied in.
   - One folder per feature under `modules/desktop/`, with each feature's tests next to its code.
3. **Cleanups:** split `hosts/atlas/default.nix`; remove the `users.nix` knobs that only ever take one value; one aspect per file outside the desktop too; the browser native-host bug; drop swaybg; rename `removable-media` to `drives`.

These do not change; they are general on purpose: the public proxy (including the `edge` tunnel), `wireguard.nix`, the disk layouts with `disk-select`, and the bash CLIs.

## How a session works

1. Read this file, CLAUDE.md and the session's section, and check **Findings** for anything that changes the plan.
2. Work on `main`. Make a WIP commit before each large step and before every VM test, and finish with one commit per task (`<area>: <what>`, after `nix fmt`).
3. **No-change proof:** sessions marked _no-op_ first record each host's `toplevel.drvPath` (see CLAUDE.md for the query file in worktree sessions):

   ```sh
   for h in prometheus atlas phoebe; do
     nix eval --raw .#nixosConfigurations.$h.config.system.build.toplevel.drvPath; echo
   done
   ```

   After the change the paths must be identical. If they differ, find the cause with `nix run nixpkgs#nix-diff -- <old> <new>` and either fix it or write it down as intended.

4. Checks: always `nix flake check --no-build` and `nix fmt`, plus the checks the session names. Make every new check fail once on purpose.
5. A second review only when CLAUDE.md, "How to work here", step 6 calls for one.
6. Tick the boxes here, write the **Log** entry and the **Findings**, and commit this file with the last commit.
7. **Hardware:** the user does it. Deploying prometheus (`deploy switch prometheus`), atlas or phoebe needs the user's go. A session that changes the session or QML is only done once the user has logged in through the greeter and read `quickshell log --pid $(pgrep -f 'quickshell --path')`. The TTY login is the way back if the greeter breaks.

## Order

```
S1 cleanups ─────────────────────────────── (independent, any time)
S2 removals ─┐
S3 spike ────┼─> S4 aspects ─> S5 compositor layer out ─> S6 niri on new engine ─> S7 quickshell + static QML ─> S8 folders, tests, docs
             └─> S9 simple wrappers ─> S10 neovim + remove infuse  (S10 needs S7 and S9)
```

S9 can come between any of S4 to S8.

---

## S1: Cleanups (_no-op_ apart from task 4)

- [x] **Split atlas.** Move the Jellyfin, Minecraft and copyparty blocks of `modules/hosts/atlas/default.nix` into `_jellyfin.nix`, `_minecraft.nix` and `_copyparty.nix` in the same folder, and import them in `registry.hosts.atlas.modules`. import-tree skips paths with `_` (the precedent is `modules/wrappers/neovim/_nixd-options.nix`). The file keeps the host's facts: roles, deploy, disks, network, the reverse-proxy entries if they read better there.
- [x] **users.nix knobs.** Remove `registry.userPolicy.mutableUsers`, `perHostPasswords` and `sudoNeedsPassword`, and hard-code their current values (`false`, `true`, `true`). Remove the commented-out key in `registry.adminKeys` (`modules/flake-root.nix`). If nothing sets `adminKeys` either, ask the user before removing the option and the two error messages that mention it (`images.nix`, `nixos-configurations.nix`).
- [x] **One aspect per file.** Move `laptop` out of `modules/roles/workstation.nix` into `roles/laptop.nix`, and `printing` and `scanning` out of `roles/office.nix` into their own files. Every header gets updated.
- [x] **Browser native hosts.** In `flake.lib.withBrowserExtensions` (`modules/wrappers/firefox/default.nix`), move `nativeMessagingHosts` out of `lib.optionalAttrs (config.browser.extensions != { })`. Extend `checks.browser-extensions` with a host whose role sets only a native host, and make it fail once without the fix. prometheus's drvPath stays the same, because keepassxc sets both.

Checks: `browser-extensions`; drvPaths identical (task 4 included).

## S2: Removals (hyprland, sway, swaybg)

- [x] Delete `modules/wrappers/hyprland/` and `modules/wrappers/sway/` (including `checks.sway-config`).
- [x] prometheus: drop `hyprland` and `sway` from `roles`, and drop `desktop.sessions.niri.order` with its "until the Hyprland setup is finished" comment.
- [x] `modules/desktop/wallpaper/wallpaper.nix`: awww only. Remove `setSwaybg`, `restoreSwaybg`, the `awww` and `swaybg` roles and the `daemon` option. Keep `desktop.wallpaper.default`, which `roles/jellyfin-theme.nix` on atlas reads.
- [x] Remove `desktop.workspaces` (only hyprland filled it), along with `ShellData.workspaces` and `settings.workspaces` in the quickshell wrapper.
- [x] `modules/desktop/check.nix`: remove `twoCompositors`, `threeCompositors`, `hyprOnly`, `bothDaemons` and their tests, and the sway and hyprland parts of `testOutputs` and of the shell script. In `checks.browser-extensions`, drop the two roles from the role list and their configs from the grep.
- [x] Headers and messages that name hyprland or sway: `options.nix`, `quickshell/default.nix`, `niri/default.nix` ("stand-in"), `power.nix`, the greeter's assertion, `WallpaperPicker.qml`.
- [x] CLAUDE.md: remove the "never run lock-before-sleep under hyprland and sway" rule and `sway-config` from the check list.
- [x] `grep -rniE 'hyprland|sway' modules CLAUDE.md` finds only `swayidle` (lock-before-sleep keeps using it).

Checks: `desktop-roles`, `browser-extensions`, `niri-config`. Hardware: log in, wallpaper picker, lock before sleep (close the lid).

## S3: Spike (questions, plus git on the new engine)

- [x] Add nix-wrapper-modules with `withInputs` in the module that uses it, then run `nix run .#write-flake`. Read in its store source how `exePath`, `wrapperVariants`, `constructFiles`, `passthru` and `wrapperImplementation` work and how `.override` reaches the package. Write the answers into Findings.
- [x] The new engine next to the old one. Settle the option name (for example `perSystem.wrapperModules.<name>`) and the features files, theme and persist as modules. Default to `wrapperImplementation = "shell"` or `"binary"`, not `"nix"`.
- [x] Port `git`, with a new check: `git config init.defaultBranch` returns `main`, and `GIT_CONFIG_GLOBAL` points at `~/.config/git/config`. `passthru.persist` still reaches the persist list.
- [x] Questions, each answered in Findings:
  - niri: how do `niri` and `niri-session` get wrapped so that the session runs niri with `NIRI_CONFIG`? (The package's `niri.service` starts the plain binary and inherits the environment.)
  - `qmllint` on today's finished shell tree: does it resolve Quickshell's types, and with which import path?
  - The environment of user units on prometheus, read only: `systemctl --user show-environment`. Are `WAYLAND_DISPLAY` and a full `PATH` there?
  - `key` deduplication: can an aspect built from two files and declaring options be imported twice (by the host and by another aspect)? Test it with a small `nixosSystem` evaluation. flake-parts sets no `key` (`# TODO: set key?` in `extras/modules.nix`).
- [x] Adjust S4 to S10 to fit the answers.

Checks: the new git check, `nix flake check --no-build`. Hardware: none (`git` is used on prometheus, so trying it after the deploy is enough).

## S4: Desktop as aspects (old engine, generated QML still)

- [x] Every desktop file writes `flake.modules.nixos.desktop`, including today's quickshell and niri roles. Remove the `desktop-*` names, the import list of the quickshell role, and the `imports = [ self.modules.nixos.desktop ]` lines. Keep a `key` (`key = "modules/<path>.nix"`) on every desktop file that declares options: `desktop` is imported by the host and by `greeter`/`drives`, and without a key its options are declared twice (S3 Findings). `session.nix` and `theme.nix` are part of `desktop`.
- [x] `greeter` imports `desktop`. Rename `removable-media` to `drives`, which imports `desktop`.
- [x] A new `fingerprint` aspect: fprintd plus the PAM services of the lock, greeter and polkit. The shell reads `config.services.fprintd.enable`, and `desktop.fingerprint` goes.
- [x] Remove `desktop.idle.enable` (idle belongs to `desktop`), `desktop.batteryWarning.enable` (only the facter report counts) and `desktop.bar.items.<x>.enable` (Wi-Fi and Bluetooth come from the facter report via `optionalAttrs`).
- [x] prometheus: `roles` contain `desktop`, `greeter`, `drives`, `fingerprint` instead of `quickshell`, `removable-media`, `greeter`, `niri`.
- [x] `check.nix`: `hostWith` takes combinations of aspects: `desktop` alone, with `greeter`, with `drives`, with `fingerprint`, all together. `testNoReader` becomes `desktop` without `fingerprint`, and the widget tests change to match the facter conditions.

Checks: `desktop-roles`, `browser-extensions`, `niri-config`; prometheus's drvPath ideally identical (the values do not change), otherwise nix-diff and a note. Hardware: only if the drvPath differs.

## S5: Removing the compositor layer

- [x] niri declares its settings as NixOS options in its file (for example `niri.binds`, `niri.outputs`), which it forwards to the wrapper. Features write them directly.
- [x] `desktop.startup` becomes user units with `wantedBy`/`partOf = [ "graphical-session.target" ]`: quickshell, `awww-daemon`, `wallpaper-default`, `lock-before-sleep`, udiskie (drives), keepassxc (`roles/keepassxc.nix`, which then no longer imports `desktop`). niri's `startup` setting goes. Units that start other programs (quickshell's launcher, udiskie) set `enableDefaultPath = false`, or NixOS's default `PATH` replaces the session's (S3 Findings).
- [x] `desktop.lock.command` and `desktop.launcherCommand` become fixed values (`self.lib.quickshellIpc`). The lock and launcher features write their binds into niri. The `lock == null` branch in power goes.
- [x] `desktop.terminal` becomes `xdg.terminal-exec` in the alacritty role (read its module in nixpkgs first), and the launcher runs `xdg-terminal-exec`. Remove `ShellData.terminal`, and alacritty no longer imports `desktop`.
- [x] `desktop.sessions` goes. The greeter starts `niri-session` from the niri wrapper directly, and the power menu's "Log out" is unconditional.
- [x] `desktop.outputs` becomes `niri.outputs`. The greeter's `greeter-scale` reads it, and prometheus is updated to match.
- [x] `check.nix`: user units exist, their executables exist and they are bound to `graphical-session.target` (replacing `test -x` on `desktop.startup`). The greeter starts the wrapped `niri-session`. keepassxc and bitwarden evaluate without `desktop`.
- [x] CLAUDE.md: the `test -x` pitfall, and the log command if quickshell now runs as a unit (`journalctl --user -u quickshell` as an alternative).

Checks: `desktop-roles`, `browser-extensions`, `niri-config`. Hardware: a full login cycle; are quickshell, awww, udiskie, keepassxc and lock-before-sleep running; does the launcher open terminal programs; lock, suspend, log out.

## S6: niri on the new engine

- [x] Port the niri wrapper (settings, KDL in `constructFiles`, `xwayland-satellite` in `runtimePkgs`, `providedSessions` in `passthru`) and keep `checks.niri-config`. Wrap only `bin/niri` with `env.NIRI_CONFIG`, and put `lib/systemd/user/niri.service` and `share/systemd/user/niri.service` into `filesToPatch`, so the unit starts the wrapper (as upstream's niri module does). `niri-session` stays unwrapped. _Done with upstream's module itself (`wlib.wrapperModules.niri`, the user's choice), which does all of this; our file holds only the settings._
- [x] NixOS side: hand the `niri.*` options from S5 to the new wrapper and set `programs.niri.package` to it (its `systemd.packages` installs the patched unit). No install module (S3 Findings). Check that the greeter's `niri-session` path and the unit's `ExecStart` both lead to the wrapper. _`niri.binds`/`niri.outputs` became one `niri.settings` in upstream's format._

Checks: `niri-config`, `desktop-roles`, `browser-extensions`. Hardware: log in, binds, lock bind, outputs scale.

## S7: quickshell on the new engine and a static QML tree

Make WIP commits; the user tests the hardware after each of the three steps.

- [x] **Static shell.** A hand-written `Bar.qml` (a Repeater over `ShellData.bar` with a `Loader`). `Theme.qml` reads from `ShellData`. Nix writes `ShellData.json` and copies the feature folders' QML into the tree. Remove `flake.lib.quickshell` (the generators). _Done with upstream's `wlib.wrapperModules.quickshell`; ShellData is its `info` module; the bar creates its items without a Loader (S7 Findings); the generators went with step 2._
- [x] **The greeter in the same tree.** `Greeter.qml` is the second entry point. `GreeterData` becomes `ShellData`, `greeter.nix` stops being a tree builder of its own, and the `cmp` of `AuthView` and `AuthForm` goes.
- [x] **qmllint** as a check over the tree (S3 found it works): the tree as real files (not a linkFarm of symlinks), `-I <quickshell>/lib/qt-6/qml -I <qtdeclarative>/lib/qt-6/qml -I <tree>`, the qtdeclarative quickshell links, `--max-warnings 0`. Disable `uncreatable-type`, `unresolved-type` and `missing-property` (gaps in Quickshell's typeinfo: `PanelWindow`, `BluetoothAdapter`, `UntypedObjectModel.values`), and fix the ~73 `unqualified` warnings (`pragma ComponentBehavior: Bound`, required `modelData`) or disable them too. _In desktop-roles, over a laptop test host's greeter tree. `unqualified` and `uncreatable-type` are off; `missing-property` and `unresolved-type` stay on (they catch `ShellData` typos) with `// qmllint disable` on the gap lines._
- [x] `check.nix`: the test that every `ShellData` key the QML reads is set works on the JSON (_done in step 1: it reads the shell's `configuration.info`_). CLAUDE.md: the line "qmlformat is the only thing that parses QML" (_the `ShellData` convention is done_).

Checks: `desktop-roles`, qmllint if possible. Hardware: the shell (bar, launcher, power menu, wallpaper picker, notifications, lock screen, polkit prompt, drives, battery warning) and the greeter (log out, log in, fingerprint). The looks should not change; if they do, take screenshots.

## S8: Folders, tests, docs (_no-op_ for the moves)

- [x] Lay out `modules/desktop/`: `shell/`, `launcher/` (with `Launcher.qml` from `wrappers/quickshell/`), `auth/`, `greeter/` (with `cage-tap.patch`), `power/`, `bar/`, `wallpaper/`, `notifications/`, `drives/` (from `roles/drives.nix` and `desktop/drives/`), `session/` (`session.nix` and the GTK/Qt `theme.nix`), `niri/` (from `wrappers/niri/`). The drvPath should stay identical; QML files keep their names, so their store paths stay too. _`options.nix` stays at the top (the contract); the launcher's bind and `xdg.terminal-exec` moved into a new `launcher/launcher.nix`._
- [x] Tests next to their features: a collected option `perSystem.desktopTests.<name>`, which `shell/check.nix` runs against the shared hosts. widgets go to `bar/`, idle, battery and hibernate to `power/`, fingerprint and no reader to `auth/`, keyring to keepassxc and bitwarden, wallpaper copy to `wallpaper/`, drives to `drives/`, outputs to `niri/`. Only the tests that cut across features stay central. _The script part (greps over the built trees, qmllint) stays in `shell/check.nix`._
- [x] Every header updated. CLAUDE.md: "Where things are" (Desktop), the checks. _QML comments too, in a commit of their own._

Checks: `desktop-roles`, drvPaths identical. Hardware: none if identical.

## S9: The simpler wrappers on the new engine

- [x] alacritty, prismlauncher, spotify-player (both variants), firefox and librewolf, as `perSystem.wrapperModules.<name>` like git (translation table in S3 Findings). For firefox, keep the shallow merge of the policies with `//` (as `wrapFirefox` merges them). The extra wrapper layer around `wrapFirefox` is harmless; check the `.desktop` file and `checks.browser-extensions`.

Checks: `browser-extensions`, plus a short self-check per wrapper where none exists. Hardware: start each program once.

## S10: neovim, remove infuse, wrap up

- [ ] Port neovim: `default.nix` and the feature files (`keyboard`, `which-key`, `gitsigns`, `backup`, `languages`). `settings.init` becomes `types.lines` with explicit order, and the plugin and server specs get types. All neovim checks stay green.
- [ ] Delete `modules/lib/wrappers.nix`, `modules/wrappers/base.nix`, `files.nix`, `persist.nix`, `theme.nix` in their old form, and the `infuse` input (then `nix run .#write-flake`). Keep the `flake.modules.wrapper.default` parts of `theme.nix` and `persist.nix`. CLAUDE.md: point to the header of `modules/wrappers/modules.nix` instead of `modules/lib/wrappers.nix`. Optional: with `perSystem.wrappers` gone, upstream's `flakeModules.wrappers` (`flake.wrappers.<name>`) could replace `modules.nix`; only if it is shorter.
- [ ] Delete this file and the line about it in CLAUDE.md "Current state".

Checks: `neovim`, `neovim-keyboard`, `neovim-which-key`, `neovim-gitsigns`, a full `nix flake check --no-build`. Hardware: neovim with LSP, completion and the keymaps.

---

## Findings

What sessions learned that changes later sessions. Newest at the bottom.

- S1: **the drvPath no-change proof cannot hold as written.** The `current-flake` activation snippet links the flake's own source to `/run/current-flake`, and atlas's `jellyfin-setup` restart triggers name secret files inside that source, so every commit changes every host's drvPath. Instead, run `nix-diff` and check that only `The input source named source` differs. Also, a query file that `toJSON`s drvPaths needs `builtins.unsafeDiscardStringContext`, or `writeText` builds all three systems. The user, 2026-12-19: identical drvPaths are a sanity check, not a gate.
- S1: `registry.adminKeys` is gone (the user's choice). `registry.rootKeys` is now only the admins' generated FIDO2 keys.
- S1: `_copyparty.nix` is a function of the flake's `{ config, lib }`, not a NixOS module, because it reads `config.wireguard.resolved` and `config.registry.secretsDir`. `_jellyfin.nix` also took the Jellyfin lines from atlas's facts module (gateway entry, port 8096, memory limit, `mediaPaths`).
- S2: dropping `programs.hyprland` and `programs.sway` loses nothing prometheus needs (nixpkgs 4fe25e1): niri's module keeps polkit, dconf, `graphical-desktop` and the gnome/gtk portals, rtkit comes from `session.nix`, and xwayland-satellite brings its own Xwayland. Gone: the wlr and hyprland portals, the system-wide `programs.xwayland`, `/etc/sway`.
- S2: `check.nix` tests on niri now. `testFullHost` reads niri's `startup` and `launcher` (S5 replaces them with user units). The awww role is gone with the swaybg one; `desktop-wallpaper` is still imported by quickshell, lock and greeter.
- Worktree sessions: `EnterWorktree` branches from `origin/main`, which was far behind the local `main` on 2026-12-19. Check `git log HEAD..main` first, or `git reset --hard main` in a fresh worktree.
- S3, **the new engine**: `modules/wrappers/modules.nix` (input `nix-wrapper-modules`, fc3e657). `perSystem.wrapperModules.<name>` is a module evaluated with `wlib.evalPackage [ wlib.modules.default self.modules.wrapper.default { pkgs; wrapperImplementation = "shell"; outputs = [ "out" ]; } <module> ]` into `packages.<name>`. Upstream's flake-parts module was not used because it declares `perSystem.wrappers`, the old engine's option. The shared features are the flake-parts aspect `flake.modules.wrapper.default`, written by `theme.nix` (option `theme`, every leaf `mkDefault`, so `.wrap { theme.colors.base05 = …; }` changes one color) and `persist.nix` (options `persist.{directories,files}` → `passthru.persist`; `impermanence.nix` unchanged). There is no `files` feature: upstream's `constructFiles` and `runtimePkgs` replace it. `outputs = [ "out" ]` because the default mirrors every output of the package, and building git then fetched its 57 MiB `debug` output.
- S3, **how nix-wrapper-modules works** (store source, `lib/core.nix`, `modules/*/module.nix`):
  - `exePath` is the one executable that gets wrapped (default: `getExe package` relative to the package). symlinkScript `lndir`s the rest of the package and rewrites self-references in `filesToPatch` (default: the `.desktop` files).
  - `wrapperVariants.<bin>` wraps further binaries, with the top level's env/flags/runShell by default (`mirror`).
  - `constructFiles.<n>` writes a file into the wrapper's own output: `.path` inside the module, `.outPath` from outside (`pkg.configuration.constructFiles.<n>.outPath`).
  - `passthru` is lazy (no `mkIf`, use `optionalAttrs`) and ends up next to `configuration`, `wrap`, `eval`, `apply`, `extendModules`, `override`, `overrideAttrs`.
  - `wrapperImplementation`: `"nix"` (default), `"shell"` (makeWrapper) or `"binary"` (no `runShell`). With shell/binary, values are escaped at build time, so `$HOME` goes in `runShell`, as git's `GIT_CONFIG_GLOBAL` does.
  - `wrapper.override`/`.overrideAttrs` re-wrap with an entry in `config.overrides`, which the `package` option's `apply` folds over the package. They reach the package and keep the wrapper, as infuse's `decorate` did; name and version are the package's.
- S3, **translation table** for S6, S7, S9, S10 (old → new):
  - `withPackage p` → `package = p`
  - `passthru.settings.x` → an option of the program module
  - `passthru.files."f"` → `constructFiles.f`
  - `passthru.config.file."f"` → `config.constructFiles.f.path` inside, `.configuration.constructFiles.f.outPath` outside
  - `passthru.path` → `runtimePkgs`
  - `passthru.wrapper.{env,envDefault,flags}` → `env`, `envDefault`, `flags`/`addFlag`
  - `passthru.wrapper.exes` → `exePath` plus `wrapperVariants`
  - `--run` → `runShell`
  - `binary = true` → `wrapperImplementation = "binary"`
  - `passthru.persist.directories = old: old ++ [ … ]` → `persist.directories = [ … ]`
  - `.extend` → `.wrap`
  - `passthru.theme` → `config.theme`
- S3, **niri**: `niri-session` runs `systemctl --user import-environment` and `systemctl --user --wait start niri.service`, and the package's unit has `ExecStart=<niri>/bin/niri --session`. Today the wrapped `niri-session` exports `NIRI_CONFIG` into the user manager (it is there in `show-environment`). Upstream's niri module (`wrapperModules/n/niri`) wraps only `bin/niri` and patches the unit through `filesToPatch`. NixOS `programs.niri` installs `systemd.packages = [ cfg.package ]`, so with the wrapper as `programs.niri.package` the patched unit runs the wrapper, and `niri-session` needs nothing. The install module (`getInstallModule`) adds nothing over setting `programs.niri.package`.
- S3, **user-unit environment** on prometheus (`systemctl --user show-environment`): `WAYLAND_DISPLAY=wayland-1`, `DISPLAY=:0`, `XDG_CURRENT_DESKTOP=niri`, `NIRI_CONFIG`, and the full login PATH (`/run/wrappers/bin`, the user profiles, `/run/current-system/sw/bin`). However, a unit from `systemd.user.services` gets `environment.PATH` = `path` plus NixOS's default path (`nixos/lib/systemd-lib.nix:702`), which replaces that PATH. Hence `enableDefaultPath = false` on units that start programs (nixpkgs does the same for `niri.service`).
- S3, **qmllint** (qtdeclarative 6.12.0, the one quickshell 0.3.2 links) resolves Quickshell's modules with `-I <quickshell>/lib/qt-6/qml -I <qtdeclarative>/lib/qt-6/qml -I <tree>`, but only on real files. On today's tree (the `quickshell-config` linkFarm, symlinks into separate store paths) it cannot find siblings or the `Theme` singleton (39 `import`, 184 `unqualified`). On a `cp -rL` copy, 0 `import` remain, with 73 `unqualified` (delegates), 3 `uncreatable-type PanelWindow`, 3 `missing-property` and 1 `unresolved-type BluetoothAdapter` (typeinfo gaps), and 4 style warnings. It exits 0 on warnings; `--max-warnings 0` makes it fail (255).
- S3, **key deduplication**, tested with flake-parts' `lazyAttrsOf deferredModule` merge and `nixos/lib/eval-config.nix`: an aspect from two definitions, one declaring `options.desktop.x`, imported by the host and by a second aspect, fails with ``The option `desktop.x' … is already declared in …``. The module system keys anonymous imports by position (`<parent>:anon-<n>`), so the two imports differ. With `key` on the declaring definition it evaluates. So the aspects keep `key` on files that declare options (S4 updated). Definitions without options may be imported twice, but list options then get duplicates.
- S3: the shell running on prometheus on 2026-12-19 (`quickshell-config` `himfa…`, started 2026-12-18) still has `SwayWorkspaces.qml`; the current build is `27ya…`. It predates the S2 switch, so the next login runs S2's tree for the first time.
- S4, **a `key` on every part of `desktop`**, not only on those that declare options: `desktop` is imported by the host, `greeter`, `drives`, and until S5 `alacritty` and `keepassxc`. Without a key, a part's definitions count once per import: `desktop.startup` doubles (`testImportedTwice` catches it), and a unique option such as `desktop.data.terminal` fails to evaluate. New parts in S5–S8 need a key too.
- S4, **`fingerprint` is only `services.fprintd.enable = mkDefault true`**, unlike what the plan says. nixpkgs' facter module (`nixos/modules/hardware/facter/fingerprint/`) turns fprintd on by itself for a supported USB reader. So the PAM tweaks stay with the screens and follow `services.fprintd.enable`: the lock's reader service in lock.nix, the password-first order of polkit-1 in polkit.nix and of `quickshell-greeter-auth` in greeter.nix. Otherwise a host with a reader and no `fingerprint` role would offer the reader on the lock screen with no PAM service behind it (`testReaderWithoutAspect`). `/var/lib/fprint` is persisted by `workstation` (already conditional on fprintd).
- S4: until S5, `alacritty` and `keepassxc` import the whole `desktop`, so either of them brings niri and the shell. The greeter's `desktop.sessions != { }` assertion is gone, because `desktop` always has niri. The `test -x` over `desktop.startup` in check.nix runs on `desktop` alone, because udiskie's entry has arguments (S5 makes it a unit).
- S4: tests give a host a facter report through a `withReport` module that declares `host-context` itself (check.nix), as the test hosts have no registry.
- S4, **drvPaths**: prometheus differs only by two QML comments (`roles/drives.nix` in `Drives.qml` and `DriveList.qml`), the order of the `systemd.tmpfiles.rules` (the wallpaper lines now come first) and the flake source. niri's `config.kdl` and the PAM files are unchanged. atlas and phoebe differ only by the flake source (jellyfin-setup's restart trigger on atlas).
- S5, **a deploy restarts changed user units**: this nixpkgs' switch-to-configuration-ng (`do_user_switch`) stops, restarts and starts user units like system ones and honours `restartIfChanged`. Programs the launcher starts (`Quickshell.execDetached`) stay in `quickshell.service`'s cgroup, so quickshell has `KillMode = "process"`: a restart stops the shell only. The same keeps the "Log out" command alive after it stops `graphical-session.target`. keepassxc has `restartIfChanged = false`.
- S5: session programs are `self.lib.sessionService exec` (options.nix): `wantedBy`/`partOf`/`after` `graphical-session.target`, `enableDefaultPath = false`, `Restart = "on-failure"`. `checks.desktop-roles` lists them in `sessionUnits`. `XDG_SESSION_ID` is in the user manager's environment (imported by niri-session), so the logout action works from the unit.
- S5, **for S6**: niri's NixOS options are `niri.binds` (key → KDL action, over the wrapper's own) and `niri.outputs.<name>.scale`; `self.lib.niriSpawn argv` makes a spawn action. The wrapper's settings are `binds`, `lockedBinds`, `outputs`, `extraConfig`; `startup`, `launcher` and `lock` are gone. The greeter reads `niri-session` from `programs.niri.package` (GreeterData `session`, one argv; the chooser is gone), so S6's wrapper must keep `bin/niri-session`.
- S5: `xdg.terminal-exec` is on in `desktop` (the launcher needs the binary) and in `alacritty`, which sets `settings.default = [ "Alacritty.desktop" ]`. The launcher lists terminal applications always.
- S6, **niri is upstream's module** (`wlib.wrapperModules.niri`, imported in our `perSystem.wrapperModules.niri`; `wlib` is a specialArg of the wrapper evaluation, so no second `withInputs`). It renders `settings` with `wlib.generators.toKdl` (KDL v1), runs `niri validate` at build time (so `checks.niri-config` is just the package), wraps only `bin/niri`, patches `niri.service` and sets `passthru.providedSessions`. The KDL from outside: `.configuration.constructFiles.generatedConfig.outPath`. A bind is an action node: `"Mod+Q".close-window = _: { };`, `"Mod+1".focus-workspace = 1;`, `.spawn = argv`; `allow-when-locked` goes in `props`. `self.lib.niriSpawn` is gone.
- S6: the NixOS option is `niri.settings`, of upstream's type `wlib.types.lazyAttrsRecursive` (exported as `self.lib.wlib` from modules.nix), so lists such as `window-rules` concatenate as they do in the wrapper. It is handed over with `.wrap { settings = …; }`. Binds add to the wrapper's: a key bound in both gets two actions, which `niri validate` rejects at build time, so a host cannot rebind one of the wrapper's keys (S5's `old // new` is gone; no feature collides today). The greeter's scale reads only outputs written as sets.
- S6, **niri config reloads on deploy**: upstream's `wlib.modules.systemd` appends `ExecReload = niri msg action load-config-file --path <kdl>`, `X-ReloadIfChanged=true` and `X-Reload-Triggers` to the patched unit. switch-to-configuration-ng checks `X-ReloadIfChanged` before nixpkgs' `X-RestartIfChanged=false` drop-in (`main.rs:728`), so a deploy reloads the running niri instead of skipping it, never restarts it. `NIRI_SOCKET` is in the user manager's environment on prometheus. `NIRI_CONFIG` no longer reaches the user manager (only `bin/niri` sets it).
- S6: prometheus's new KDL has the same 86 binds, input, layout and output scale as S5's (normalised diff); only the formatting differs (quoted node names, one node per line, sorted).
- S7, **the shell is upstream's module** (`wlib.wrapperModules.quickshell`). Nix data reaches QML only through its `info` option, renamed `ShellData`: a QML module of its own on `QML2_IMPORT_PATH`, so a file that reads it needs `import ShellData` (checked in desktop-roles). The tree is plain files (`builtins.readFile`, not upstream's symlinks) in `<wrapper>/quickshell-config`, ShellData in `<wrapper>/qml-path-dirs/ShellData/ShellData.qml`. `desktop.shell` (read-only, internal) is the host's shell package.
- S7, **no qmldir of our own**: Quickshell serves the tree under its own URLs, so QML's fallback to `<Type>.qml` beside the file does not apply, and it writes a full qmldir (singletons from `pragma Singleton`) only for a directory without one (src/core/scan.cpp). A hand-written qmldir with only `Theme` made every other type unknown on hardware ("Bar is not a type"); qmllint did not see it, as it reads plain files. desktop-roles now fails on a qmldir in the tree. Step 3's qmllint needs a qmldir in its own copy of the tree.
- S7: bar items are created with `Qt.createComponent(name + ".qml").createObject(row)`, not through a Loader: a RowLayout skips only children whose own `visible` is false, so a Loader around a hidden item left a gap. Overlays use `Variants` + `LazyLoader { source }`. A part that fails to load is one log line (`bar item …` or the LazyLoader's warning) and the rest runs.
- S7, **the greeter is the shell's tree**: `desktop.shell.wrap` with `flags."--path" = mkForce "<tree>/Greeter.qml"` (Quickshell takes a file as `--path`) and `info.users`/`info.session`. `info` merges like attrsRecursive, so nothing in `desktop.data` may be called `users` or `session`. The key check in desktop-roles reads the shell's info, so a nested read of a greeter-only key (`ShellData.session.x`) would fail it wrongly.
- S7: qmllint reports `Type Theme not declared as singleton in qmldir but using pragma Singleton` when Theme.qml itself is linted, also on S5's tree; the files that use Theme resolve it.
- S7, **qmllint** (desktop-roles): runs over the greeter tree of `fullLaptop` (every role and the laptop facter report), which has every file and every ShellData key; `full` alone lacks the battery, Wi-Fi and Bluetooth parts, and the shell's own tree lacks `users` and `session`, with a qmldir written like Quickshell's in a copy. Theme.qml itself is left out (the singleton quirk has no line a directive could mark). `--max-warnings 0` counts warnings the text output does not print: when it fails silently, `--json <file>` shows them. Typeinfo gaps (`PanelWindow` margins, `UntypedObjectModel.values`, `BluetoothAdapter`, `Qt.styleHints`) carry `// qmllint disable <category>` at the end of their line.
- S7: the fingerprint on the lock screen after a sleep (found on hardware): after five quick failures the reader is now retried every 30 s while locked, never given up; `lock-before-sleep` also calls `quickshell ipc call lock resume` after each sleep for a quick restart. The journal held no failing resume, so the cause (a reader slow to come back) is a guess the review backed from fprintd's and pam_fprintd's source.
- S7: the greeter shows one AuthView per screen (cage stretches one window over all of them; cage has xdg-output, so `Quickshell.screens` has their positions).
- S8, **desktop tests**: `perSystem.desktopTests.test<Name> = h: { expr; expected; }` (type `lazyAttrsOf raw`, so a name defined twice fails to evaluate), declared and run in `modules/desktop/shell/check.nix`, whose `h` holds the shared hosts and helpers (`shell`, `full`, `laptop`, `withGreeter`, `withDrives`, `scaledGreeter`, `hostWith`, `host`, `quickshell`, `overlays`, `pam`, `passwordFirst`, `niri`, `unit`, `execStart`). A file with a `perSystem` function of its own (niri) puts its tests inside it, as two `perSystem` attributes clash. testIdleAndBattery and testKeyring were split by feature (19 tests became 21, with the same assertions).
- S8, **drvPaths**: the moves change only the order of `environment.systemPackages` (quickshell and awww swap places in `system-path`; import-tree loads the files by path), which dbus-1 and polkit's units pick up, and the flake source. The QML comment commit changes only those comment lines in the shell's and the greeter's tree.
- S9, **alacritty is upstream's module** (`wlib.wrapperModules.alacritty`: `settings` → `constructFiles.generatedConfig` → `--config-file`), as for niri and quickshell. The themed defaults are `mkDefault` leaves, so `.wrap { settings.window.opacity = 1.0; }` replaces one value (`checks.alacritty`). firefox, spotify-player and prismlauncher have no upstream module and are our own.
- S9: `constructFiles` with `format = "toml"; value = …` replaces the old `fileHelpers`, which nothing uses any more (neovim does not). A file that may be absent is `constructFiles.<n> = mkIf cond { … }`. spotify-player's theme file option is `themeToml`, since `theme` is the shared feature. Its default variant writes app.toml too (the generated theme sets `theme = "wrapper"` there), as before; the rendered files of both variants are equal to the old engine's (parsed TOML).
- S9, **firefox/librewolf**: `program browser` is a module whose `package = browser.override { extraPolicies; extraPrefs; nixExtensions; nativeMessagingHosts; }`; the inner `wrapFirefox` drvs of firefox, librewolf and prometheus' librewolf (with the host's extensions) are identical to S8's. `policies` is `attrsOf anything`, so two modules setting the same top-level policy now deep-merge (or conflict) instead of the last one winning; nothing does that today. The wrapper is found among `systemPackages` by `p.configuration.binName`, its package is `.configuration.package`. The `.desktop` files say `Exec=librewolf` by name, so PATH picks the host's wrapper, as before.
- S9, **drvPaths**: prometheus differs by the four wrappers and what references them: niri (Mod+T spawns alacritty by store path), and through niri the shell, the greeter, the session files, dbus and polkit. atlas and phoebe differ only by the flake source.
- Worktree sessions: the sandbox refuses any command whose text contains `checks.x86_64-linux.git` (it reads it as git). Build it through a query file (`"${f.checks.x86_64-linux.git}"`).

## Log

| Session             | Date       | Result                                                                                                                                                                                                                                                                                                                                                                           | Not done / risks                                                                                                                                                                         |
| ------------------- | ---------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| S0 plan             | 2026-12-19 | this file                                                                                                                                                                                                                                                                                                                                                                        | —                                                                                                                                                                                        |
| S1 cleanups         | 2026-12-19 | 4 commits, flake check and browser-extensions green; drvPaths differ only by the flake source                                                                                                                                                                                                                                                                                    | not deployed (nothing changes but `/run/current-flake`)                                                                                                                                  |
| S2 removals         | 2026-12-19 | hyprland, sway, swaybg and `desktop.workspaces` gone; flake check, desktop-roles, browser-extensions, niri-config green; prometheus builds                                                                                                                                                                                                                                       | deployed to prometheus; login, wallpaper picker and lock on lid close checked by the user                                                                                                |
| S3 spike            | 2026-12-19 | nix-wrapper-modules next to infuse (`modules/wrappers/modules.nix`), git ported with `checks.git`; four questions answered in Findings; S4, S5, S6, S7, S9, S10 adjusted                                                                                                                                                                                                         | deployed to prometheus: `git` is the new wrapper, `init.defaultBranch` from its own gitconfig, user from `/etc/gitconfig`; atlas and phoebe not deployed (only the flake source differs) |
| S4 aspects          | 2026-12-19 | `desktop`, `greeter`, `drives`, `fingerprint` aspects; flake check, desktop-roles, browser-extensions, niri-config green; second review taken in (fingerprint via fprintd)                                                                                                                                                                                                       | not deployed: prometheus differs only by two QML comments and the tmpfiles order; worktree branch `worktree-s4-aspects` to merge into main                                               |
| S5 compositor layer | 2026-12-19 | session programs are user units (`self.lib.sessionService`), `niri.binds`/`niri.outputs`, `xdg-terminal-exec`, greeter starts niri-session directly; flake check, desktop-roles, browser-extensions, niri-config green, prometheus builds; second review: nothing serious (wallpaper-default no restart taken in)                                                                | merged into main and deployed to prometheus; the switch starts no session unit (the target refuses a manual start), they start at the next login                                         |
| S6 niri             | 2026-12-19 | niri is upstream's `wlib.wrapperModules.niri` with our settings; `niri.settings` replaces `niri.binds`/`niri.outputs`; the unit starts the wrapper and reloads the config on deploy; flake check, desktop-roles, browser-extensions, niri-config, git green, prometheus builds, KDL equal to S5's by meaning; second review: `lazyAttrsRecursive` and the bind comments taken in | deployed to prometheus with S7; binds, lock, scale and the live reload used by the user                                                                                                  |
| S7 quickshell       | 2026-12-19 | the shell on upstream's `wlib.wrapperModules.quickshell`, a static tree, ShellData from its `info`; the greeter is the same tree at Greeter.qml, one view per screen; qmllint in desktop-roles; fingerprint retried after sleep; flake check, desktop-roles, browser-extensions, niri-config green, prometheus builds                                                            | steps 1 and 2 deployed and checked by the user (shell, greeter on two screens, fingerprint after sleep); step 3 changes only comments and one function in Launcher.qml                   |
| S8 folders, tests   | 2026-12-20 | one folder per feature under `modules/desktop/`, tests as `perSystem.desktopTests` next to their features, headers, QML comments and CLAUDE.md updated; flake check, desktop-roles, niri-config, browser-extensions green; both new failure modes failed once                                                                                                                    | not deployed: prometheus differs only by the `systemPackages` order and QML comments; branch `worktree-s6-niri` to merge into main                                                       |
| S9 simple wrappers  | 2026-12-20 | prismlauncher, alacritty (upstream module), spotify-player (both variants), firefox and librewolf on the new engine; new `checks.alacritty` and `checks.spotify-player`, each failed once; flake check, browser-extensions, desktop-roles, niri-config, git, treefmt green; rendered spotify-player files and inner wrapFirefox drvs equal to S8                                 | not deployed; hardware: start alacritty, spotify-player, prismlauncher, librewolf once; branch `worktree-s6-niri` to merge into main                                                     |
