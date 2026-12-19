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
      full = host [
        "desktop"
        "greeter"
        "drives"
        "fingerprint"
        "alacritty"
        "librewolf"
      ];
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
      scaledGreeter = hostWith { desktop.outputs.eDP-1.scale = 1.5; } [
        "desktop"
        "greeter"
      ];
      # wifi, bluetooth and a battery
      laptop = hostWith (withReport {
        hardware = {
          bluetooth = [ { } ];
          network_interface = [ { unix_device_names = [ "wlp170s0" ]; } ];
          system.form_factor = "laptop";
        };
      }) [ "desktop" ];
      pam = c: name: c.security.pam.services.${name};
      # the reader is asked after the password (greetd and polkit)
      passwordFirst =
        c: name:
        let
          text = (pam c name).text;
          at = pattern: lib.stringLength (lib.head (lib.splitString pattern text));
        in
        lib.hasInfix "pam_fprintd" text && at "pam_unix" < at "pam_fprintd";
      niri = c: c.programs.niri.package.passthru.settings;
      quickshellPackage =
        c:
        lib.findFirst (
          p: (p.passthru.wrapperName or null) == "quickshell"
        ) null c.environment.systemPackages;
      quickshell = c: (quickshellPackage c).passthru.settings;
      overlays = c: lib.attrNames (quickshell c).overlays;

      tests = {
        # the log out action comes with niri's session, the workspaces with
        # niri, the rest from the shell's own parts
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
        # `desktop` is imported by the host, `greeter`, `drives` and
        # `alacritty`: every part has a `key`, or its lists would double
        testImportedTwice = {
          expr = lib.all (l: l == lib.unique l) [
            full.desktop.startup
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
        # the launcher runs terminal applications in the terminal's role, and hides them without one
        testTerminal = {
          expr = {
            alacritty = map (a: baseNameOf a) (quickshell full).data.terminal;
            none = (quickshell shell).data.terminal;
          };
          expected = {
            alacritty = [
              "alacritty"
              "-e"
            ];
            none = null;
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
        testNiriStartup = {
          expr = {
            launcher = (niri shell).launcher != null;
            startup = lib.length (niri shell).startup;
          };
          expected = {
            launcher = true;
            # the shell, the wallpaper daemon, the default wallpaper and the
            # lock before sleep
            startup = 4;
          };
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
              keepassxcStarts = lib.any (lib.hasInfix "keepassxc") keepassxc.desktop.startup;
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
            udiskie = lib.any (lib.hasInfix "udiskie") withDrives.desktop.startup;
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
        # an output's scale reaches niri
        testOutputs = {
          expr =
            lib.hasInfix ''output "eDP-1" { scale 1.5; }''
              (niri (hostWith { desktop.outputs.eDP-1.scale = 1.5; } [ "desktop" ])).extraConfig;
          expected = true;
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
        builtins.toJSON (
          (quickshell full).data
          // {
            launcherEntries = lib.attrValues (quickshell full).launcherEntries;
          }
        )
      );
    in
    {
      checks.desktop-roles = pkgs.runCommand "check-desktop-roles" { nativeBuildInputs = [ pkgs.jq ]; } (
        if failed == [ ] then
          # what the parts registered ends up in the tree of the wrapper
          ''
            tree=${(quickshellPackage full).passthru.config.dir}
            test -e $tree/NiriWorkspaces.qml
            test -e $tree/PowerButton.qml
            grep -q '"Log out"' $tree/ShellData.qml
            grep -q 'PowerMenu {}' $tree/shell.qml
            grep -q 'LockScreen {}' $tree/shell.qml
            grep -q 'PolkitAgent {}' $tree/shell.qml
            grep -q 'Notifications {}' $tree/shell.qml
            grep -q 'WallpaperPicker {}' $tree/shell.qml
            test -e $tree/WallpaperButton.qml
            grep -q 'bin/wallpaper-set"' $tree/ShellData.qml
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
            grep -q "before-sleep 'quickshell ipc call lock lock; sleep 1'" ${
              lib.findFirst (lib.hasInfix "lock-before-sleep") "" full.desktop.startup
            }

            # the drives widget and its menu are in the tree
            dtree=${(quickshellPackage withDrives).passthru.config.dir}
            grep -q 'DrivesMenu {}' $dtree/shell.qml
            grep -q 'Drives {}' $dtree/Bar.qml
            test -e $dtree/DriveList.qml
            grep -q 'DriveList' $dtree/qmldir

            # everything the desktop starts with the session exists
            # ponytail: udiskie's entry has arguments, so it is left out; S5 makes them units
            ${lib.concatMapStringsSep "\n" (c: "test -x ${c}") shell.desktop.startup}

            # the picker offers the fetched collection, and the default is in it
            grep -qF '${full.desktop.wallpaper.directory}' $tree/ShellData.qml
            test -e '${full.desktop.wallpaper.default}'
            grep -q 'AuthView' $tree/qmldir
            grep -q 'WheelArea' $tree/qmldir
            grep -q 'AuthView {' $tree/LockScreen.qml
            grep -q 'AuthForm {' $tree/PolkitAgent.qml
            grep -q 'fingerprint' $tree/ShellData.qml

            # the greeter gets the users and the compositor's start command
            greeter=${lib.last (lib.splitString " " withGreeter.services.greetd.settings.default_session.command)}
            gtree=$(grep -o "path /nix/store/[^ ']*" $greeter | head -1 | cut -d' ' -f2)
            grep -q '"joni"' $gtree/GreeterData.qml
            grep -q 'bin/niri-session' $gtree/GreeterData.qml
            grep -q '"saved":"/var/lib/wallpaper"' $gtree/GreeterData.qml
            # the session of the niri wrapper finds its config
            grep -q 'NIRI_CONFIG' ${lib.getExe' full.programs.niri.package "niri-session"}

            # the login screen has the session's scale, then starts the greeter
            set -- ${scaledGreeter.services.greetd.settings.default_session.command}
            grep -qx 'wlr-randr --output eDP-1 --scale 1.5 || true' $5
            grep -qx 'exec "$@"' $5
            test -x "$6"

            # the lock screen and the login screen are the same files
            cmp $tree/AuthView.qml $gtree/AuthView.qml
            cmp $tree/AuthForm.qml $gtree/AuthForm.qml
            grep -q 'AuthView {' $gtree/Greeter.qml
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
