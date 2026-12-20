# `checks.desktop-roles`: the `desktop` aspect alone and with `greeter`,
# `drives` and `fingerprint` evaluates, the parts take from each other only
# what they registered, and what they registered ends up in the tree of the
# shell and the greeter.
#
#   nix build .#checks.x86_64-linux.desktop-roles
#
# The contract it tests is in modules/desktop/options.nix. Each feature keeps
# its own tests next to its code, as `lib.runTests` entries that take the
# shared test hosts `h` (below) and are run here:
#
#   perSystem.desktopTests.testDrives = h: {
#     expr = (h.quickshell h.withDrives).barItems ? Drives;
#     expected = true;
#   };
#
# A name defined twice fails to evaluate. Here stay the tests that cut across
# features, and the script that reads the built trees, the greeter and niri's
# unit, and runs qmllint.
{
  lib,
  self,
  inputs,
  flake-parts-lib,
  ...
}:
{
  options.perSystem = flake-parts-lib.mkPerSystemOption {
    options.desktopTests = lib.mkOption {
      type = lib.types.lazyAttrsOf lib.types.raw;
      default = { };
      description = "lib.runTests entries of the desktop features, each a function of the shared test hosts.";
    };
  };

  config.perSystem =
    { config, pkgs, ... }:
    let
      hostWith =
        extra: roles:
        (inputs.nixpkgs.lib.nixosSystem {
          modules = [
            extra
            {
              nixpkgs.hostPlatform = pkgs.stdenv.hostPlatform.system;
              fileSystems."/" = {
                device = "none";
                fsType = "tmpfs";
              };
              boot.loader.grub.enable = false;
              system.stateVersion = "26.05";
              users.users.alice.isNormalUser = true;
            }
          ]
          ++ map (r: self.modules.nixos.${r}) roles;
        }).config;
      host = hostWith { };
      # a facter report, as modules/nixos-configurations.nix hands it to a host
      withReport = report: {
        options.host-context = lib.mkOption { type = lib.types.raw; };
        config.host-context.facter.report = report;
      };

      shell = host [ "desktop" ];
      fullRoles = [
        "desktop"
        "greeter"
        "drives"
        "fingerprint"
        "alacritty"
        "librewolf"
      ];
      full = host fullRoles;
      withGreeter = host [
        "desktop"
        "greeter"
      ];
      withDrives = host [
        "desktop"
        "drives"
      ];
      scaledGreeter = hostWith { wrappers.niri.settings.outputs.eDP-1.scale = 1.5; } [
        "desktop"
        "greeter"
      ];
      # wifi, bluetooth and a battery
      laptopReport = withReport {
        hardware = {
          bluetooth = [ { } ];
          network_interface = [ { unix_device_names = [ "wlp170s0" ]; } ];
          system.form_factor = "laptop";
        };
      };
      laptop = hostWith laptopReport [ "desktop" ];
      # every part of the shell and the greeter: what qmllint reads
      fullLaptop = hostWith laptopReport fullRoles;
      pam = c: name: c.security.pam.services.${name};
      # the reader is asked after the password (greetd and polkit)
      passwordFirst =
        c: name:
        let
          text = (pam c name).text;
          at = pattern: lib.stringLength (lib.head (lib.splitString pattern text));
        in
        lib.hasInfix "pam_fprintd" text && at "pam_unix" < at "pam_fprintd";
      niri = c: c.programs.niri.package.configuration.settings;
      # what `full` starts with the session, as user units
      sessionUnits = [
        "awww-daemon"
        "lock-before-sleep"
        "quickshell"
        "udiskie"
        "wallpaper-default"
      ];
      unit = c: name: c.systemd.user.services.${name};
      execStart = c: name: (unit c name).serviceConfig.ExecStart;
      quickshellPackage = c: c.wrappers.quickshell.wrapper;
      # what the host registered for the shell; the script below reads the tree
      quickshell = c: {
        barItems = c.desktop.bar.items;
        inherit (c.desktop) overlays data;
        launcherEntries = c.desktop.launcher.entries;
      };
      overlays = c: lib.attrNames (quickshell c).overlays;

      # what the features' tests get
      h = {
        inherit
          hostWith
          host
          withReport
          shell
          full
          laptop
          withGreeter
          withDrives
          scaledGreeter
          pam
          passwordFirst
          niri
          unit
          execStart
          quickshell
          overlays
          ;
      };
      failed = lib.runTests (lib.mapAttrs (_: t: t h) config.desktopTests);

      # what ShellData holds on the full host
      shellData = pkgs.writeText "shell-data.json" (
        builtins.toJSON (quickshellPackage full).configuration.info
      );
      # the tree and the ShellData module of a host's shell
      tree = c: (quickshellPackage c).passthru.generatedConfigDir;
      data = c: "${quickshellPackage c}/qml-path-dirs/ShellData/ShellData.qml";
    in
    {
      # the tests that cut across features; they read the hosts above directly
      desktopTests = lib.mapAttrs (_: lib.const) {
        # the workspaces come with niri, the rest from the shell's own parts
        testShellAlone = {
          expr = {
            entries = lib.attrNames (quickshell shell).launcherEntries;
            items = lib.attrNames (quickshell shell).barItems;
          };
          expected = {
            entries = [
              "network-menu"
              "power-lock"
              "power-logout"
              "power-menu"
              "power-poweroff"
              "power-reboot"
              "power-suspend"
              "wallpaper"
            ];
            items = [
              "Brightness"
              "Clock"
              "Network"
              "NiriWorkspaces"
              "PowerButton"
              "Volume"
              "WallpaperButton"
            ];
          };
        };
        # the other aspects' registrations reach the shell
        testShellGetsTheRegistrations = {
          expr = {
            entries = lib.attrNames (quickshell full).launcherEntries;
            items = lib.attrNames (quickshell full).barItems;
            overlays = overlays full;
          };
          expected = {
            entries = [
              "drives-menu"
              "network-menu"
              "power-lock"
              "power-logout"
              "power-menu"
              "power-poweroff"
              "power-reboot"
              "power-suspend"
              "wallpaper"
            ];
            items = [
              "Brightness"
              "Clock"
              "Drives"
              "Network"
              "NiriWorkspaces"
              "PowerButton"
              "Volume"
              "WallpaperButton"
            ];
            overlays = [
              "DrivesMenu"
              "Idle"
              "LockScreen"
              "NetworkMenu"
              "Notifications"
              "PolkitAgent"
              "PowerMenu"
              "WallpaperPicker"
            ];
          };
        };
        # `desktop` is imported by the host, `greeter` and `drives`: every
        # part has a `key`, or its lists would double
        testImportedTwice = {
          expr = lib.all (l: l == lib.unique l) [
            (unit full "quickshell").wantedBy
            full.systemd.user.tmpfiles.rules
            full.persist.home.directories
          ];
          expected = true;
        };
        # what starts with the session is a user unit bound to the graphical
        # session that keeps its PATH; niri starts nothing itself
        testSessionUnits = {
          expr = {
            bound = lib.filter (
              n:
              let
                u = unit full n;
              in
              !(
                lib.elem "graphical-session.target" u.wantedBy
                && lib.elem "graphical-session.target" u.partOf
                && !u.enableDefaultPath
              )
            ) sessionUnits;
            # programs the launcher started survive a restart of the shell
            killMode = (unit full "quickshell").serviceConfig.KillMode;
            keepassxcStays = !(unit (host [ "keepassxc" ]) "keepassxc").restartIfChanged;
            binds = lib.filter (b: !((niri shell).binds ? ${b})) [
              "Mod+Space"
              "Mod+Alt+L"
              "Ctrl+Alt+Delete"
            ];
            noStartup = (niri shell).spawn-at-startup ++ (niri shell).spawn-sh-at-startup;
          };
          expected = {
            bound = [ ];
            killMode = "process";
            keepassxcStays = true;
            binds = [ ];
            noStartup = [ ];
          };
        };
        # keepassxc, bitwarden and alacritty don't bring the desktop
        testNoDesktop = {
          expr = map (r: (host [ r ]).programs.niri.enable) [
            "keepassxc"
            "bitwarden"
            "alacritty"
          ];
          expected = [
            false
            false
            false
          ];
        };
      };

      checks.desktop-roles = pkgs.runCommand "check-desktop-roles" { nativeBuildInputs = [ pkgs.jq ]; } (
        if failed == [ ] then
          # what the parts registered ends up in the tree of the wrapper
          ''
            tree=${tree full}
            data=${data full}
            test -e $tree/NiriWorkspaces.qml
            test -e $tree/PowerButton.qml
            grep -q '"name":"NiriWorkspaces","position":"left"' $data
            grep -q '"Log out"' $data
            for o in PowerMenu LockScreen PolkitAgent Notifications WallpaperPicker; do
              grep -q "\"$o\"" $data
              test -e $tree/$o.qml
            done
            test -e $tree/WallpaperButton.qml
            grep -q 'bin/wallpaper-set"' $data
            # plain files in one directory, as QML and qmllint need them
            test -z "$(find $tree -type l)"
            # Quickshell writes the qmldir only where there is none; one of ours hides every unlisted file
            test ! -e $tree/qmldir
            # ShellData is a module of its own: a file that reads it imports it
            missing=$(grep -L '^import ShellData$' $(grep -l 'ShellData\.' $tree/*.qml) || true)
            if [ -n "$missing" ]; then echo "read ShellData without importing it: $missing" >&2; exit 1; fi
            grep -q -- '--transition-type grow' ${full.desktop.data.wallpaper.set}

            # every ShellData.<name>.<key> the QML reads is set by some module
            grep -oh 'ShellData\.[A-Za-z]*\.[A-Za-z]*' $tree/*.qml | sort -u |
              while IFS=. read -r _ name key; do
                jq -e --arg n "$name" --arg k "$key" 'has($n) and (.[$n] | type != "object" or has($k))' \
                  ${shellData} >/dev/null || { echo "QML reads ShellData.$name.$key, nothing sets it" >&2; exit 1; }
              done

            # the setter keeps the copy the lock and login screens show
            grep -q 'cp -- "$1" "/var/lib/wallpaper/' ${full.desktop.data.wallpaper.set}

            # every sleep locks first, the lid's too
            grep -q "before-sleep 'quickshell ipc call lock lock; sleep 1'" ${execStart full "lock-before-sleep"}
            # and after it the lock screen restarts the reader
            grep -q "after-resume 'quickshell ipc call lock resume'" ${execStart full "lock-before-sleep"}
            grep -q 'function resume(): void' $tree/LockScreen.qml

            # the drives widget and its menu are in the tree
            dtree=${tree withDrives}
            grep -q '"DrivesMenu"' ${data withDrives}
            grep -q '"name":"Drives"' ${data withDrives}
            test -e $dtree/Drives.qml
            test -e $dtree/DriveList.qml

            # every program started with the session exists
            ${lib.concatMapStringsSep "\n" (
              n: "test -x ${lib.head (lib.splitString " " (execStart full n))}"
            ) sessionUnits}

            # the picker offers the fetched collection, and the default is in it
            grep -qF '${full.desktop.wallpaper.directory}' $data
            test -e '${full.desktop.wallpaper.default}'
            test -e $tree/AuthView.qml
            test -e $tree/WheelArea.qml
            grep -q 'AuthView {' $tree/LockScreen.qml
            grep -q 'AuthForm {' $tree/PolkitAgent.qml
            grep -q 'fingerprint' $data

            # the greeter is the shell's tree started at Greeter.qml, and gets
            # the users and the compositor's start command
            greeter=${lib.last (lib.splitString " " withGreeter.services.greetd.settings.default_session.command)}
            gtree=$(grep -o "'/nix/store/[^']*/Greeter.qml'" $greeter | tr -d "'" | xargs dirname)
            gdata=$(dirname "$gtree")/qml-path-dirs/ShellData/ShellData.qml
            grep -q '"alice"' $gdata
            grep -qF '["${lib.getExe' withGreeter.programs.niri.package "niri-session"}"]' $gdata
            grep -q '"saved":"/var/lib/wallpaper"' $gdata
            grep -q 'property var fingerprint:' $gdata
            test -e $gtree/AuthView.qml
            # niri-session starts niri.service, whose unit runs the wrapper and
            # reloads its config on a deploy; only the wrapper sets NIRI_CONFIG
            niri=${full.programs.niri.package}
            unit=$niri/share/systemd/user/niri.service
            grep -qxF "ExecStart=$niri/bin/niri --session" $unit
            grep -qx 'X-ReloadIfChanged=true' $unit
            grep -q 'NIRI_CONFIG' $niri/bin/niri
            if grep -q 'NIRI_CONFIG' $niri/bin/niri-session; then echo "niri-session is wrapped" >&2; exit 1; fi

            # the login screen has the session's scale, then starts the greeter
            set -- ${scaledGreeter.services.greetd.settings.default_session.command}
            grep -qx 'wlr-randr --output eDP-1 --scale 1.5 || true' $5
            grep -qx 'exec "$@"' $5
            test -x "$6"
            # and niri gets the same
            grep -A1 -F '"output" "eDP-1"' ${scaledGreeter.programs.niri.package.configuration.constructFiles.generatedConfig.outPath} \
              | grep -qF '"scale" 1.5'

            grep -q 'AuthView {' $gtree/Greeter.qml

            # qmllint over the greeter tree of a laptop with every role: every
            # file of the shell (the battery, Wi-Fi and Bluetooth parts too),
            # and ShellData with every key, the greeter's too. Its qmldir is
            # written as Quickshell writes it at run time.
            greeter=${lib.last (lib.splitString " " fullLaptop.services.greetd.settings.default_session.command)}
            ftree=$(grep -o "'/nix/store/[^']*/Greeter.qml'" $greeter | tr -d "'" | xargs dirname)
            cp -r $ftree lint
            chmod -R u+w lint
            for f in Battery BatteryWarning Wifi WifiMenu Bluetooth BluetoothMenu Drives Greeter; do test -e lint/$f.qml; done
            for f in lint/[A-Z]*.qml; do
              n=$(basename $f .qml)
              if grep -q '^pragma Singleton' $f; then echo "singleton $n 1.0 $n.qml"; else echo "$n 1.0 $n.qml"; fi
            done > lint/qmldir
            # ponytail: `unqualified` off: ~80 delegates read their parent's ids;
            # `pragma ComponentBehavior: Bound` and required properties would fix
            # them, at the price of a hardware pass over every screen.
            # `uncreatable-type`: Quickshell's typeinfo marks PanelWindow so.
            # Theme.qml itself is left out: qmllint calls it "not declared as
            # singleton in qmldir" even when it is; the files using it resolve it.
            ${pkgs.qt6.qtdeclarative}/bin/qmllint --max-warnings 0 \
              --unqualified disable --uncreatable-type disable \
              -I ${pkgs.quickshell}/lib/qt-6/qml -I ${pkgs.qt6.qtdeclarative}/lib/qt-6/qml \
              -I $(dirname $ftree)/qml-path-dirs -I lint $(ls lint/*.qml | grep -v '/Theme\.qml$')

            touch $out
          ''
        else
          ''
            echo ${lib.escapeShellArg (lib.generators.toPretty { } failed)} >&2
            exit 1
          ''
      );
    };
}
