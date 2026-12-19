# The `desktop` aspect: a graphical session with niri, the quickshell shell
# and what every desktop needs. It is not one file: every file under
# modules/desktop/ that writes `flake.modules.nixos.desktop` adds to it, one
# folder per feature with its QML next to the module that registers it (bar/,
# power/, auth/, wallpaper/, plus session.nix, theme.nix and
# notifications.nix), and so do the role parts of modules/wrappers/quickshell
# and modules/wrappers/niri. This file declares what the parts agree on.
#
#   roles = [ "desktop" "greeter" "drives" "fingerprint" ];
#
# `greeter` (modules/wrappers/quickshell/greeter.nix) and `drives`
# (modules/roles/drives.nix, its QML in drives/) import `desktop`;
# `fingerprint` (auth/fingerprint.nix) turns fprintd on; the screens follow fprintd.
# `desktop` may be imported more than once, so every part sets a `key`:
# without one, the module system takes a second import for another module,
# declares its options twice and doubles its lists.
#
# Wi-Fi, Bluetooth and battery parts follow the host's facter report
# (modules/lib/facter.nix). The tests of this contract are in check.nix.
# `self.lib.quickshellIpc target function` is the argv of a shell menu's
# `quickshell ipc call`.
#
#   desktop.outputs.<name>    { scale }  per connector (`eDP-1`), for niri and
#                             the greeter; niri guesses the others' scale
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
#   desktop.lock.command      argv that locks the screen, if there is a lock screen
#   desktop.sessions          { name, exec (argv), order }  sessions a greeter offers
#   desktop.startup         commands the compositor starts with the session
#   desktop.launcherCommand   command that toggles the launcher, if there is one
#   desktop.terminal          argv that runs a command in a terminal (alacritty role)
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

  flake.modules.nixos.desktop = {
    key = "modules/desktop/options.nix";

    options.desktop = {
      outputs = mkOption {
        type = types.attrsOf (
          types.submodule {
            options.scale = mkOption { type = types.numbers.positive; };
          }
        );
        default = { };
        example.eDP-1.scale = 1.5;
      };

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

      lock.command = mkOption {
        type = types.nullOr (types.listOf types.str);
        default = null;
        description = "Command that locks the screen, set by the lock screen.";
      };

      startup = mkOption {
        type = types.listOf types.str;
        default = [ ];
      };

      # graphical sessions to log in to (niri's part fills it); the first by
      # order is the greeter's default
      sessions = entries { inherit order; };

      launcherCommand = mkOption {
        type = types.nullOr types.str;
        default = null;
      };

      terminal = mkOption {
        type = types.nullOr (types.listOf types.str);
        default = null;
        description = ''
          argv that runs the rest of the command line in a terminal, e.g.
          `[ "alacritty" "-e" ]`; set by the terminal's role. Without it the
          launcher leaves out the applications that want a terminal.
        '';
      };
    };
  };
}
