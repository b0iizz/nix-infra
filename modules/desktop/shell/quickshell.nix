# Quickshell, wrapped with nix-wrapper-modules' own quickshell module
# (`wlib.wrapperModules.quickshell`, modules/wrappers/modules.nix),
# started with `--path` on a static QML tree. Nix hands the QML only data:
#
#   components.<Name>   a file of the tree, `<Name>.qml` (QML text)
#   info.<name>         a JSON value, read in QML as `ShellData.<name>` after
#                       `import ShellData` (upstream's `info` module, renamed)
#
# The tree: Shell.qml (shell.qml), Bar.qml, Theme.qml, Menu.qml, Launcher.qml and the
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
  # `desktop`'s `qml` is text or a path; the tree gets text either way
  text = q: if builtins.isPath q then builtins.readFile q else q;
in
{
  flake.wrappers.quickshell =
    {
      config,
      wlib,
      pkgs,
      ...
    }:
    {
      imports = [
        wlib.wrapperModules.quickshell
        self.modules.wrapper.default
      ];

      # ponytail: keeps the NetworkManager backend when NM starts after the shell, as on a
      # switch (quickshell-nm-late.patch); drop when Quickshell does that itself
      package = pkgs.quickshell.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./quickshell-nm-late.patch ];
      });
      # ponytail: its QML2_IMPORT_PATH reaches what the launcher starts;
      # harmless unless a program imports a module named ShellData
      infoModuleName = "ShellData";
      configFile = text ./Shell.qml;
      components = lib.mapAttrs (_: text) {
        Bar = ./Bar.qml;
        Theme = ./Theme.qml;
        # the frame of the launcher and every menu
        Menu = ./Menu.qml;
        Launcher = ../launcher/Launcher.qml;
        # the greeter's entry point (modules/desktop/greeter)
        Greeter = ../greeter/Greeter.qml;
      };
      info = {
        inherit (config) theme;
        bar = [ ];
        overlays = [ ];
        launcherEntries = [ ];
      };
    };

  # The shell of the `desktop` aspect (modules/desktop/options.nix): takes what
  # the host's modules registered in `desktop.*` into `wrappers.quickshell`
  # (installed through `.install`) and runs it as the user unit `quickshell`.
  # The greeter starts the same tree at Greeter.qml (modules/desktop/greeter).
  # The launcher's bind is in modules/desktop/launcher.
  flake.modules.nixos.desktop =
    { config, ... }:
    let
      d = config.desktop;
      items = lib.sort (a: b: a.order < b.order || (a.order == b.order && a.name < b.name)) (
        lib.mapAttrsToList (name: i: i // { inherit name; }) d.bar.items
      );
      quickshell = config.wrappers.quickshell.wrapper;
      # the tree's own files would be merged with a part of the same name
      badNames = lib.filter (
        n:
        builtins.match "[A-Z][A-Za-z0-9]*" n == null
        || lib.elem n [
          "Bar"
          "Theme"
          "Menu"
          "Launcher"
          "Greeter"
        ]
      ) (lib.attrNames (d.bar.items // d.overlays // d.components));
    in
    {
      key = "modules/desktop/shell/quickshell.nix";

      imports = [ self.wrappers.quickshell.install ];

      config = {
        wrappers.quickshell = {
          enable = true;
          components = lib.mapAttrs (_: c: text c.qml) (d.bar.items // d.overlays // d.components);
          info = d.data // {
            bar = map (i: { inherit (i) name position; }) items;
            overlays = lib.attrNames d.overlays;
            launcherEntries = lib.attrValues d.launcher.entries;
          };
        };

        assertions = [
          {
            assertion = badNames == [ ];
            message = "quickshell: bar items, overlays and components are QML types and need a capitalised name other than Bar, Theme, Launcher and Greeter: ${toString badNames}";
          }
        ];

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
      };
    };
}
