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
5. Get a second review before declaring the session done (CLAUDE.md, "How to work here", step 6).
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

- [ ] Add nix-wrapper-modules with `withInputs` in the module that uses it, then run `nix run .#write-flake`. Read in its store source how `exePath`, `wrapperVariants`, `constructFiles`, `passthru` and `wrapperImplementation` work and how `.override` reaches the package. Write the answers into Findings.
- [ ] The new engine next to the old one. Settle the option name (for example `perSystem.wrapperModules.<name>`) and the features files, theme and persist as modules. Default to `wrapperImplementation = "shell"` or `"binary"`, not `"nix"`.
- [ ] Port `git`, with a new check: `git config init.defaultBranch` returns `main`, and `GIT_CONFIG_GLOBAL` points at `~/.config/git/config`. `passthru.persist` still reaches the persist list.
- [ ] Questions, each answered in Findings:
  - niri: how do `niri` and `niri-session` get wrapped so that the session runs niri with `NIRI_CONFIG`? (The package's `niri.service` starts the plain binary and inherits the environment.)
  - `qmllint` on today's finished shell tree: does it resolve Quickshell's types, and with which import path?
  - The environment of user units on prometheus, read only: `systemctl --user show-environment`. Are `WAYLAND_DISPLAY` and a full `PATH` there?
  - `key` deduplication: can an aspect built from two files and declaring options be imported twice (by the host and by another aspect)? Test it with a small `nixosSystem` evaluation. flake-parts sets no `key` (`# TODO: set key?` in `extras/modules.nix`).
- [ ] Adjust S4 to S10 to fit the answers.

Checks: the new git check, `nix flake check --no-build`. Hardware: none (`git` is used on prometheus, so trying it after the deploy is enough).

## S4: Desktop as aspects (old engine, generated QML still)

- [ ] Every desktop file writes `flake.modules.nixos.desktop`, including today's quickshell and niri roles. Remove the `desktop-*` names, the import list of the quickshell role, the `imports = [ self.modules.nixos.desktop ]` lines and the `key` lines (whatever S3 found for deduplication). `session.nix` and `theme.nix` are part of `desktop`.
- [ ] `greeter` imports `desktop`. Rename `removable-media` to `drives`, which imports `desktop`.
- [ ] A new `fingerprint` aspect: fprintd plus the PAM services of the lock, greeter and polkit. The shell reads `config.services.fprintd.enable`, and `desktop.fingerprint` goes.
- [ ] Remove `desktop.idle.enable` (idle belongs to `desktop`), `desktop.batteryWarning.enable` (only the facter report counts) and `desktop.bar.items.<x>.enable` (Wi-Fi and Bluetooth come from the facter report via `optionalAttrs`).
- [ ] prometheus: `roles` contain `desktop`, `greeter`, `drives`, `fingerprint` instead of `quickshell`, `removable-media`, `greeter`, `niri`.
- [ ] `check.nix`: `hostWith` takes combinations of aspects: `desktop` alone, with `greeter`, with `drives`, with `fingerprint`, all together. `testNoReader` becomes `desktop` without `fingerprint`, and the widget tests change to match the facter conditions.

Checks: `desktop-roles`, `browser-extensions`, `niri-config`; prometheus's drvPath ideally identical (the values do not change), otherwise nix-diff and a note. Hardware: only if the drvPath differs.

## S5: Removing the compositor layer

- [ ] niri declares its settings as NixOS options in its file (for example `niri.binds`, `niri.outputs`), which it forwards to the wrapper. Features write them directly.
- [ ] `desktop.startup` becomes user units with `wantedBy`/`partOf = [ "graphical-session.target" ]`: quickshell, `awww-daemon`, `wallpaper-default`, `lock-before-sleep`, udiskie (drives), keepassxc (`roles/keepassxc.nix`, which then no longer imports `desktop`). niri's `startup` setting goes.
- [ ] `desktop.lock.command` and `desktop.launcherCommand` become fixed values (`self.lib.quickshellIpc`). The lock and launcher features write their binds into niri. The `lock == null` branch in power goes.
- [ ] `desktop.terminal` becomes `xdg.terminal-exec` in the alacritty role (read its module in nixpkgs first), and the launcher runs `xdg-terminal-exec`. Remove `ShellData.terminal`, and alacritty no longer imports `desktop`.
- [ ] `desktop.sessions` goes. The greeter starts `niri-session` from the niri wrapper directly, and the power menu's "Log out" is unconditional.
- [ ] `desktop.outputs` becomes `niri.outputs`. The greeter's `greeter-scale` reads it, and prometheus is updated to match.
- [ ] `check.nix`: user units exist, their executables exist and they are bound to `graphical-session.target` (replacing `test -x` on `desktop.startup`). The greeter starts the wrapped `niri-session`. keepassxc and bitwarden evaluate without `desktop`.
- [ ] CLAUDE.md: the `test -x` pitfall, and the log command if quickshell now runs as a unit (`journalctl --user -u quickshell` as an alternative).

Checks: `desktop-roles`, `browser-extensions`, `niri-config`. Hardware: a full login cycle; are quickshell, awww, udiskie, keepassxc and lock-before-sleep running; does the launcher open terminal programs; lock, suspend, log out.

## S6: niri on the new engine

- [ ] Port the niri wrapper (settings, KDL, `NIRI_CONFIG` on every binary as S3 found it, `xwayland-satellite` on PATH, `providedSessions`) and keep `checks.niri-config`.
- [ ] NixOS side: hand the `niri.*` options from S5 to the new wrapper. Use the install module only if S3 found it fits.

Checks: `niri-config`, `desktop-roles`, `browser-extensions`. Hardware: log in, binds, lock bind, outputs scale.

## S7: quickshell on the new engine and a static QML tree

Make WIP commits; the user tests the hardware after each of the three steps.

- [ ] **Static shell.** A hand-written `Bar.qml` (a Repeater over `ShellData.bar` with a `Loader`). `Theme.qml` reads from `ShellData`. Nix writes `ShellData.json` and copies the feature folders' QML into the tree. Remove `flake.lib.quickshell` (the generators).
- [ ] **The greeter in the same tree.** `Greeter.qml` is the second entry point. `GreeterData` becomes `ShellData`, `greeter.nix` stops being a tree builder of its own, and the `cmp` of `AuthView` and `AuthForm` goes.
- [ ] **qmllint** as a check over the tree, if S3 found it works. Otherwise write it down here and keep `qmlformat`.
- [ ] `check.nix`: the test that every `ShellData` key the QML reads is set works on the JSON. CLAUDE.md: the `desktop.data`/`ShellData`/`GreeterData` convention, and the line "qmlformat is the only thing that parses QML".

Checks: `desktop-roles`, qmllint if possible. Hardware: the shell (bar, launcher, power menu, wallpaper picker, notifications, lock screen, polkit prompt, drives, battery warning) and the greeter (log out, log in, fingerprint). The looks should not change; if they do, take screenshots.

## S8: Folders, tests, docs (_no-op_ for the moves)

- [ ] Lay out `modules/desktop/`: `shell/`, `launcher/` (with `Launcher.qml` from `wrappers/quickshell/`), `auth/`, `greeter/` (with `cage-tap.patch`), `power/`, `bar/`, `wallpaper/`, `notifications/`, `drives/` (from `roles/removable-media.nix` and `desktop/drives/`), `session/` (`session.nix` and the GTK/Qt `theme.nix`), `niri/` (from `wrappers/niri/`). The drvPath should stay identical; QML files keep their names, so their store paths stay too.
- [ ] Tests next to their features: a collected option `perSystem.desktopTests.<name>`, which `shell/check.nix` runs against the shared hosts. widgets go to `bar/`, idle, battery and hibernate to `power/`, fingerprint and no reader to `auth/`, keyring to keepassxc and bitwarden, wallpaper copy to `wallpaper/`, drives to `drives/`, outputs to `niri/`. Only the tests that cut across features stay central.
- [ ] Every header updated. CLAUDE.md: "Where things are" (Desktop), the checks.

Checks: `desktop-roles`, drvPaths identical. Hardware: none if identical.

## S9: The simpler wrappers on the new engine

- [ ] alacritty, prismlauncher, spotify-player (both variants), firefox and librewolf. For firefox, keep the shallow merge of the policies with `//` (as `wrapFirefox` merges them). The extra wrapper layer around `wrapFirefox` is harmless; check the `.desktop` file and `checks.browser-extensions`.

Checks: `browser-extensions`, plus a short self-check per wrapper where none exists. Hardware: start each program once.

## S10: neovim, remove infuse, wrap up

- [ ] Port neovim: `default.nix` and the feature files (`keyboard`, `which-key`, `gitsigns`, `backup`, `languages`). `settings.init` becomes `types.lines` with explicit order, and the plugin and server specs get types. All neovim checks stay green.
- [ ] Delete `modules/lib/wrappers.nix`, `modules/wrappers/base.nix`, `files.nix`, `persist.nix`, `theme.nix` in their old form, and the `infuse` input (then `nix run .#write-flake`). CLAUDE.md: the pointer to the header of `modules/lib/wrappers.nix`.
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

## Log

| Session     | Date       | Result                                                                                                                                     | Not done / risks                                                                          |
| ----------- | ---------- | ------------------------------------------------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------- |
| S0 plan     | 2026-12-19 | this file                                                                                                                                  | —                                                                                         |
| S1 cleanups | 2026-12-19 | 4 commits, flake check and browser-extensions green; drvPaths differ only by the flake source                                              | not deployed (nothing changes but `/run/current-flake`)                                   |
| S2 removals | 2026-12-19 | hyprland, sway, swaybg and `desktop.workspaces` gone; flake check, desktop-roles, browser-extensions, niri-config green; prometheus builds | deployed to prometheus; login, wallpaper picker and lock on lid close checked by the user |
