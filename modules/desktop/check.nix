# `checks.desktop-roles`: the `desktop` aspect alone and with `greeter`,
# `drives` and `fingerprint` evaluates, the parts take from each other only
# what they registered, and what they registered ends up in the tree of the
# shell and the greeter.
#
#   nix build .#checks.x86_64-linux.desktop-roles
#
# The contract it tests is in options.nix.
{
  lib,
  self,
  inputs,
  ...
}:
{
  perSystem =
    { pkgs, ... }:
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
              users.users.joni.isNormalUser = true;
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
      withReader = host [
        "desktop"
        "fingerprint"
      ];
      scaledGreeter = hostWith { niri.settings.outputs.eDP-1.scale = 1.5; } [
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
      quickshellPackage = c: c.desktop.shell;
      # what the host registered for the shell; the script below reads the tree
      quickshell = c: {
        barItems = c.desktop.bar.items;
        inherit (c.desktop) overlays data;
        launcherEntries = c.desktop.launcher.entries;
      };
      overlays = c: lib.attrNames (quickshell c).overlays;

      tests = {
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
        # what the facter helpers read from a report
        testWidgetHardware =
          let
            report.hardware = {
              bluetooth = [ { } ];
              network_interface = [
                {
                  unix_device_names = [ "lo" ];
                }
                {
                  unix_device_names = [ "wlp170s0" ];
                }
              ];
              system.form_factor = "desktop";
            };
            facter = self.lib.facter;
          in
          {
            expr = {
              wifi = facter.hasWifi report;
              bluetooth = facter.hasBluetooth report;
              battery = facter.hasBattery report;
              noWifi = facter.hasWifi { hardware.network_interface = [ { unix_device_names = null; } ]; };
              laptop = facter.hasBattery { hardware.system.form_factor = "laptop"; };
              noReport = [
                (facter.hasWifi null)
                (facter.hasBluetooth null)
                (facter.hasBattery null)
              ];
            };
            expected = {
              wifi = true;
              bluetooth = true;
              battery = false;
              noWifi = false;
              laptop = true;
              noReport = [
                false
                false
                false
              ];
            };
          };
        # wifi, bluetooth and battery widgets, their menus and launcher
        # entries follow the host's report
        testWidgetFacter = {
          expr = {
            items = lib.attrNames (quickshell laptop).barItems;
            menus = lib.filter (lib.hasSuffix "Menu") (overlays laptop);
            entries = lib.filter (lib.hasSuffix "-menu") (lib.attrNames (quickshell laptop).launcherEntries);
            bluetooth = laptop.hardware.bluetooth.enable;
            upower = laptop.services.upower.enable;
            noReport = lib.filter (
              n:
              lib.elem n [
                "Wifi"
                "Bluetooth"
                "Battery"
              ]
            ) (lib.attrNames (quickshell shell).barItems);
            noReportBluetooth = shell.hardware.bluetooth.enable;
          };
          expected = {
            items = [
              "Battery"
              "Bluetooth"
              "Brightness"
              "Clock"
              "Network"
              "NiriWorkspaces"
              "PowerButton"
              "Volume"
              "WallpaperButton"
              "Wifi"
            ];
            menus = [
              "BluetoothMenu"
              "NetworkMenu"
              "PowerMenu"
              "WifiMenu"
            ];
            entries = [
              "bluetooth-menu"
              "network-menu"
              "power-menu"
              "wifi-menu"
            ];
            bluetooth = true;
            upower = true;
            noReport = [ ];
            noReportBluetooth = false;
          };
        };
        # the idle daemon is always on, the battery warnings follow the report
        testIdleAndBattery =
          let
            libnotify =
              c: lib.length (lib.filter (p: p.pname or "" == "libnotify") c.environment.systemPackages);
          in
          {
            expr = {
              idle = lib.elem "Idle" (overlays shell);
              warnings = lib.elem "BatteryWarning" (overlays shell);
              warningsLaptop = lib.elem "BatteryWarning" (overlays laptop);
              data = (quickshell shell).data.idle;
              libnotify = libnotify shell;
              libnotifyLaptop = libnotify laptop;
            };
            expected = {
              idle = true;
              warnings = false;
              warningsLaptop = true;
              data = {
                dim = 240;
                lock = 300;
                suspend = 900;
                lockCommand = [
                  "quickshell"
                  "ipc"
                  "call"
                  "lock"
                  "lock"
                ];
                suspendCommand = [
                  "sh"
                  "-c"
                  "quickshell ipc call lock lock; sleep 1; systemctl suspend"
                ];
              };
              libnotify = 0;
              libnotifyLaptop = 1;
            };
          };
        # the launcher runs terminal applications with xdg-terminal-exec,
        # which the terminal's role points at itself
        testTerminal = {
          expr = {
            shell = shell.xdg.terminal-exec.enable;
            alacritty = full.xdg.terminal-exec.settings.default;
            data = (quickshell full).data ? terminal;
          };
          expected = {
            shell = true;
            alacritty = [ "Alacritty.desktop" ];
            data = false;
          };
        };
        # Hibernate is offered where there is a resume device, and locks first
        testHibernate =
          let
            withSwap = hostWith { boot.resumeDevice = "/dev/disk/by-label/swap"; } [ "desktop" ];
          in
          {
            expr = {
              noSwap = shell.desktop.power.actions ? hibernate;
              swap = withSwap.desktop.power.actions ? hibernate;
              exec = withSwap.desktop.power.actions.hibernate.exec;
              entry = (quickshell withSwap).launcherEntries ? power-hibernate;
              menu = map (a: a.name) (quickshell withSwap).data.powerActions;
            };
            expected = {
              noSwap = false;
              swap = true;
              exec = [
                "sh"
                "-c"
                "quickshell ipc call lock lock; sleep 1; systemctl hibernate"
              ];
              entry = true;
              menu = [
                "Lock"
                "Shut down"
                "Reboot"
                "Suspend"
                "Hibernate"
                "Log out"
              ];
            };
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
              "Mod+Shift+L"
            ];
            launcher = (niri shell).binds."Mod+Space";
            noStartup = (niri shell).spawn-at-startup ++ (niri shell).spawn-sh-at-startup;
          };
          expected = {
            bound = [ ];
            killMode = "process";
            keepassxcStays = true;
            binds = [ ];
            launcher.spawn = [
              "quickshell"
              "ipc"
              "call"
              "launcher"
              "toggle"
            ];
            noStartup = [ ];
          };
        };
        # keepassxc and bitwarden no longer bring the desktop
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
        testFingerprint = {
          expr = {
            daemon = full.services.fprintd.enable;
            shell = (quickshell full).data.fingerprint;
            polkit = passwordFirst full "polkit-1";
            greetd = passwordFirst full "quickshell-greeter-auth";
            greetdUsesIt =
              full.security.pam.services.greetd.rules.auth.login.modulePath == "quickshell-greeter-auth";
            # the lock screen's password service must not wait for the reader
            lockPasswordOnly = !(pam full "quickshell-lock").fprintAuth;
            lockReader = lib.hasInfix "pam_fprintd" (pam full "quickshell-lock-fingerprint").text;
            # without the greeter there is no greeter service
            noGreeter = withReader.security.pam.services ? quickshell-greeter-auth;
          };
          expected = {
            daemon = true;
            shell = true;
            polkit = true;
            greetd = true;
            greetdUsesIt = true;
            lockPasswordOnly = true;
            lockReader = true;
            noGreeter = false;
          };
        };
        testNoReader = {
          expr = {
            daemon = withGreeter.services.fprintd.enable;
            shell = (quickshell withGreeter).data.fingerprint;
            lockReaderService = withGreeter.security.pam.services ? quickshell-lock-fingerprint;
          };
          expected = {
            daemon = false;
            shell = false;
            lockReaderService = false;
          };
        };
        # fprintd turned on without the aspect, as nixpkgs' facter module does
        # for a known reader: the screens still get their PAM services
        testReaderWithoutAspect =
          let
            c = hostWith { services.fprintd.enable = true; } [
              "desktop"
              "greeter"
            ];
          in
          {
            expr = {
              lockReader = c.security.pam.services ? quickshell-lock-fingerprint;
              polkit = passwordFirst c "polkit-1";
              greetd = passwordFirst c "quickshell-greeter-auth";
            };
            expected = {
              lockReader = true;
              polkit = true;
              greetd = true;
            };
          };
        # bitwarden brings gnome-keyring, unlocked by the greeter's password;
        # keepassxc is the keyring itself, started with the session, and wins
        testKeyring =
          let
            bitwarden = host [
              "desktop"
              "greeter"
              "bitwarden"
            ];
            keepassxc = host [
              "desktop"
              "keepassxc"
            ];
          in
          {
            expr = {
              unlocks = lib.hasInfix "pam_gnome_keyring" (pam bitwarden "quickshell-greeter-auth").text;
              startsDaemon = lib.hasInfix "auto_start" (pam bitwarden "login").text;
              keepassxcKeyring = keepassxc.services.gnome.gnome-keyring.enable;
              keepassxcStarts = lib.hasInfix "keepassxc" (execStart keepassxc "keepassxc");
              # with both roles KeePassXC is the keyring
              both =
                (host [
                  "desktop"
                  "keepassxc"
                  "bitwarden"
                ]).services.gnome.gnome-keyring.enable;
            };
            expected = {
              unlocks = true;
              startsDaemon = true;
              keepassxcKeyring = false;
              both = false;
              keepassxcStarts = true;
            };
          };
        # external drives: the item, its menu and the launcher entry reach the
        # shell, and udiskie is started with the session
        testDrives = {
          expr = {
            item = (quickshell withDrives).barItems ? Drives;
            overlay = (quickshell withDrives).overlays ? DrivesMenu;
            entry = (quickshell withDrives).launcherEntries ? drives-menu;
            udiskie = lib.hasInfix "udiskie" (execStart withDrives "udiskie");
            udisks = withDrives.services.udisks2.enable;
          };
          expected = {
            item = true;
            overlay = true;
            entry = true;
            udiskie = true;
            udisks = true;
          };
        };
        # an output's scale reaches niri (and its config.kdl, in the script)
        testOutputs = {
          expr = (niri scaledGreeter).outputs;
          expected.eDP-1.scale = 1.5;
        };
        # the copy of the current wallpaper: the user may write it, the login screen read it
        testWallpaperCopy = {
          expr = lib.elem "f /var/lib/wallpaper/joni 0644 joni users -" full.systemd.tmpfiles.rules;
          expected = true;
        };
      };
      failed = lib.runTests tests;

      # what ShellData holds on the full host
      shellData = pkgs.writeText "shell-data.json" (
        builtins.toJSON (quickshellPackage full).configuration.info
      );
      # the tree and the ShellData module of a host's shell
      tree = c: (quickshellPackage c).passthru.generatedConfigDir;
      data = c: "${quickshellPackage c}/qml-path-dirs/ShellData/ShellData.qml";
    in
    {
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
            grep -q '"joni"' $gdata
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
