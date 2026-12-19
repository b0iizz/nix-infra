# Quickshell, wrapped with nix-wrapper-modules' own quickshell module
# (`wlib.wrapperModules.quickshell`, new engine: modules/wrappers/modules.nix),
# started with `--path` on a static QML tree. Nix hands the QML only data:
#
#   components.<Name>   a file of the tree, `<Name>.qml` (QML text)
#   info.<name>         a JSON value, read in QML as `ShellData.<name>` after
#                       `import ShellData` (upstream's `info` module, renamed)
#
# The tree: Shell.qml (shell.qml), Bar.qml, Theme.qml, Launcher.qml and the
# parts' files, and no qmldir: Quickshell writes one listing every file, with
# the `pragma Singleton` ones as singletons, only for a directory without one
# (its src/core/scan.cpp). It serves the files under its own URLs, so QML's
# fallback to `<Type>.qml` beside the file does not apply. ShellData holds:
#
#   theme            the wrapper's theme (modules/wrappers/theme.nix), which
#                    Theme.qml turns into `Theme.base0D`, `Theme.fontMonospace`, ...
#   bar              [ { name, position } ] by order: Bar.qml loads `<name>.qml`
#   overlays         [ name ]: Shell.qml loads `<name>.qml`
#   launcherEntries  [ { name, exec, confirm } ], besides the desktop entries
#                    the launcher finds itself (Quickshell's DesktopEntries)
#
# On a host the `desktop` aspect fills these from `desktop.*`
# (modules/desktop/options.nix), and every `desktop.data.<name>` becomes
# `ShellData.<name>`; the bare wrapper has an empty bar. Files are copied as
# text, not linked, so the tree is plain files in one directory.
{ self, lib, ... }:
let
  cap = s: lib.toUpper (builtins.substring 0 1 s) + builtins.substring 1 (-1) s;

  # ponytail: the greeter's generated tree (greeter.nix) until it joins this
  # one (REFACTOR.md S7, second step)
  qml = {
    singleton = body: ''
      pragma Singleton
      import QtQuick
      import Quickshell

      Singleton {
      ${body}
      }
    '';

    property =
      type: name: value:
      "    readonly property ${type} ${name}: ${value}";

    # Theme.qml from `passthru.theme`
    theme =
      t:
      qml.singleton (
        lib.concatStringsSep "\n" (
          lib.mapAttrsToList (n: v: qml.property "color" n (builtins.toJSON "#${v}")) t.colors
          ++ lib.mapAttrsToList (n: v: qml.property "string" "font${cap n}" (builtins.toJSON v)) t.fonts
          ++ lib.mapAttrsToList (n: v: qml.property "int" "size${cap n}" (toString v)) t.sizes
          ++ lib.mapAttrsToList (n: v: qml.property "real" "opacity${cap n}" (builtins.toJSON v)) t.opacity
          ++ [ (qml.property "bool" "dark" (lib.boolToString (t.polarity == "dark"))) ]
        )
      );

    # qmldir listing `types`; those in `singletons` as singletons
    qmldir =
      singletons: types:
      lib.concatMapStringsSep "\n" (
        t: "${lib.optionalString (builtins.elem t singletons) "singleton "}${t} 1.0 ${t}.qml"
      ) types
      + "\n";
  };

  # `desktop`'s `qml` is text or a path; the tree gets text either way
  text = q: if builtins.isPath q then builtins.readFile q else q;
in
{
  flake.lib.quickshell = qml;

  perSystem =
    { pkgs, ... }:
    {
      wrapperModules.quickshell =
        { config, wlib, ... }:
        {
          imports = [ wlib.wrapperModules.quickshell ];

          package = pkgs.quickshell;
          # ponytail: its QML2_IMPORT_PATH reaches what the launcher starts;
          # harmless unless a program imports a module named ShellData
          infoModuleName = "ShellData";
          configFile = text ./Shell.qml;
          components = lib.mapAttrs (_: text) {
            Bar = ./Bar.qml;
            Theme = ./Theme.qml;
            Launcher = ./Launcher.qml;
          };
          info = {
            inherit (config) theme;
            bar = [ ];
            overlays = [ ];
            launcherEntries = [ ];
          };
        };
    };

  # The shell of the `desktop` aspect (modules/desktop/options.nix): takes what
  # the host's modules registered in `desktop.*`, runs as the user unit
  # `quickshell` and binds the launcher to Mod+Space.
  flake.modules.nixos.desktop =
    { config, pkgs, ... }:
    let
      d = config.desktop;
      items = lib.sort (a: b: a.order < b.order || (a.order == b.order && a.name < b.name)) (
        lib.mapAttrsToList (name: i: i // { inherit name; }) d.bar.items
      );
      quickshell = self.packages.${pkgs.stdenv.hostPlatform.system}.quickshell.wrap {
        components = lib.mapAttrs (_: c: text c.qml) (d.bar.items // d.overlays // d.components);
        info = d.data // {
          bar = map (i: { inherit (i) name position; }) items;
          overlays = lib.attrNames d.overlays;
          launcherEntries = lib.attrValues d.launcher.entries;
        };
      };
      # the tree's own files would be merged with a part of the same name
      badNames = lib.filter (
        n:
        builtins.match "[A-Z][A-Za-z0-9]*" n == null
        || lib.elem n [
          "Bar"
          "Theme"
          "Launcher"
        ]
      ) (lib.attrNames (d.bar.items // d.overlays // d.components));
    in
    {
      key = "modules/wrappers/quickshell/default.nix";

      assertions = [
        {
          assertion = badNames == [ ];
          message = "quickshell: bar items, overlays and components are QML types and need a capitalised name other than Bar, Theme and Launcher: ${toString badNames}";
        }
      ];

      environment.systemPackages = [ quickshell ];

      systemd.user.services.quickshell = lib.mkMerge [
        (self.lib.sessionService (lib.getExe quickshell))
        {
          # What the launcher starts stays in this unit's cgroup, and a deploy
          # restarts a changed unit: stop only the shell, not the programs.
          # It also keeps the "Log out" action running past the target's stop.
          # ponytail: the programs share the shell's cgroup; start them in
          # scopes of their own (systemd-run --user --scope) if that matters
          serviceConfig.KillMode = "process";
        }
      ];

      niri.settings.binds."Mod+Space".spawn = self.lib.quickshellIpc "launcher" "toggle";

      # the launcher runs the applications that want a terminal with
      # `xdg-terminal-exec`; the terminal's role picks the terminal
      xdg.terminal-exec.enable = true;
    };
}
