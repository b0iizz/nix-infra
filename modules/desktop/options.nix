# The `desktop` aspect: a graphical session with niri, the quickshell shell
# and what every desktop needs. It is not one file: every file under
# modules/desktop/ that writes `flake.modules.nixos.desktop` adds to it, one
# folder per feature with its QML and its tests next to the module:
#
#   shell/          the quickshell wrapper, Shell.qml, Bar.qml, Theme.qml, and
#                   check.nix (`checks.desktop` and `desktop-tree`, the shared test hosts)
#   niri/           the compositor; installs its wrapper as `wrappers.niri`, whose
#                   `settings` the features write to directly
#   launcher/  bar/  power/  auth/  wallpaper/  notifications/
#   session/        what every session needs, GTK and Qt themes
#   greeter/  drives/   aspects of their own
#
#   roles = [ "desktop" "greeter" "drives" "fingerprint" ];
#
# `greeter` and `drives` import `desktop`; `fingerprint` (auth/fingerprint.nix)
# turns fprintd on; the screens follow fprintd. `desktop` may be imported more
# than once, so every part sets a `key`: without one, the module system takes
# a second import for another module, declares its options twice and doubles
# its lists.
#
# Wi-Fi, Bluetooth and battery parts follow the host's facter report
# (modules/lib/facter.nix). A feature tests its part with
# `perSystem.desktopTests` (shell/check.nix).
#
#   self.lib.quickshellIpc target function   argv of `quickshell ipc call`, for
#                             the shell's menus, the lock and the launcher
#   self.lib.sessionService exec   a systemd user unit started and stopped with
#                             the graphical session: whatever starts with the
#                             session is `systemd.user.services.<name> = ...`
#
#   desktop.bar.items.<Name>  a QML component for the bar: `position`, `order`
#                             and `qml` (source text or a path). <Name> is the
#                             QML type name, so it starts with a capital.
#   desktop.overlays.<Name>   a QML component that lives at the root of the
#                             shell (menus, notifications, ...): `qml`
#   desktop.components.<Name> a QML file other components use (AuthForm, ...),
#                             part of the tree but not instantiated
#   desktop.launcher.entries  { name, exec (argv), confirm }  launcher entries for
#                             what has no .desktop file; applications don't
#                             register, the launcher finds their entries
#   desktop.power.actions     { name, exec (argv), order, confirm }  shut down, log out, ...
#   desktop.data              values for the shell's QML (ShellData.<name>)
{
  lib,
  self,
  inputs,
  ...
}:
let
  inherit (lib) mkOption types;

  confirmOption = mkOption {
    type = types.bool;
    default = false;
    description = "Ask for a second Enter or click before running (for what loses unsaved work).";
  };

  qml = mkOption { type = types.either types.lines types.path; };
  qmlSet = types.attrsOf (types.submodule { options = { inherit qml; }; });

  # a name and an argv, and what else the kind of entry has
  entries =
    extra:
    mkOption {
      type = types.attrsOf (
        types.submodule {
          options = {
            name = mkOption { type = types.str; };
            exec = mkOption { type = types.listOf types.str; };
          }
          // extra;
        }
      );
      default = { };
    };
  order = mkOption {
    type = types.int;
    default = 100;
  };
in
{
  # `quickshell ipc call <target> <function>`, the argv of every shell menu
  flake.lib.quickshellIpc = target: function: [
    "quickshell"
    "ipc"
    "call"
    target
    function
  ];

  # niri-session binds graphical-session.target to niri.service, so these
  # start once niri is up (with WAYLAND_DISPLAY) and stop on log out.
  flake.lib.sessionService = exec: {
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    # NixOS's default PATH (nixos/lib/systemd-lib.nix) would replace the
    # session's, which the user manager has in full, and these start programs by name
    enableDefaultPath = false;
    serviceConfig = {
      ExecStart = exec;
      Restart = "on-failure";
    };
  };

  flake.modules.nixos.desktop = {
    key = "modules/desktop/options.nix";

    options.desktop = {
      bar.items = mkOption {
        type = types.attrsOf (
          types.submodule {
            options = {
              position = mkOption {
                type = types.enum [
                  "left"
                  "center"
                  "right"
                ];
              };
              inherit order qml;
            };
          }
        );
        default = { };
      };

      overlays = mkOption {
        type = qmlSet;
        default = { };
      };

      components = mkOption {
        type = qmlSet;
        default = { };
      };

      power.actions = entries {
        inherit order;
        confirm = confirmOption;
      };

      launcher.entries = entries { confirm = confirmOption; };

      data = mkOption {
        type = types.attrsOf types.raw;
        default = { };
        description = ''
          JSON-able values for the shell's QML, read there as `ShellData.<name>`.
          The way a module hands a setting to a QML file it contributes.
        '';
      };
    };
  };
}
