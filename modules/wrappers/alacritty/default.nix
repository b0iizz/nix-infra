# Alacritty (the sixel fork, which spotify-player's cover art needs), wrapped
# with upstream's module (`wlib.wrapperModules.alacritty`, new engine:
# modules/wrappers/modules.nix): it renders `settings` to TOML and passes it
# with `--config-file`. The defaults come from `theme` (theme.nix), each leaf
# a default, so a `settings` entry replaces one value:
#
#   packages.alacritty.wrap { settings.window.opacity = 1.0; }
#
# `checks.alacritty` reads the generated file and the wrapper's flags.
{
  self,
  lib,
  config,
  ...
}:
let
  inherit (config) theme;
in
{
  perSystem =
    { config, pkgs, ... }:
    {
      wrapperModules.alacritty =
        { config, wlib, ... }:
        let
          t = config.theme;
          c = self.lib.theme.hash t.colors;
        in
        {
          imports = [ wlib.wrapperModules.alacritty ];
          package = pkgs.alacritty-graphics;
          settings = lib.mapAttrsRecursive (_: lib.mkDefault) {
            colors = {
              primary = {
                foreground = c.base05;
                background = c.base00;
                bright_foreground = c.base07;
              };
              selection = {
                text = c.base05;
                background = c.base02;
              };
              cursor = {
                text = c.base00;
                cursor = c.base05;
              };
              normal = {
                black = c.base00;
                red = c.base08;
                green = c.base0B;
                yellow = c.base0A;
                blue = c.base0D;
                magenta = c.base0E;
                cyan = c.base0C;
                white = c.base05;
              };
              bright = {
                black = c.base03;
                red = c.base08;
                green = c.base0B;
                yellow = c.base0A;
                blue = c.base0D;
                magenta = c.base0E;
                cyan = c.base0C;
                white = c.base07;
              };
            };
            font = {
              normal = {
                family = t.fonts.monospace;
                style = "Regular";
              };
              size = t.sizes.terminal;
            };
            window.opacity = t.opacity.terminal;
          };
        };

      checks.alacritty =
        let
          a = config.packages.alacritty.wrap { settings.window.opacity = 1.0; };
        in
        pkgs.runCommand "check-alacritty" { } ''
          f=${a.configuration.constructFiles.generatedConfig.outPath}
          cat $f
          grep -qx 'foreground = "#${theme.colors.base05}"' $f
          grep -qx 'opacity = 1.0' $f
          grep -q -- --config-file ${lib.getExe a}
          [ ${baseNameOf (lib.getExe a)} = alacritty ]
          touch $out
        '';
    };

  # Opt-in per host (`roles = [ "alacritty" ]`), not part of `base`. It is the
  # default terminal of `xdg-terminal-exec`, which the launcher runs the
  # applications that want a terminal with.
  flake.modules.nixos.alacritty =
    { pkgs, ... }:
    {
      environment.systemPackages = [ self.packages.${pkgs.stdenv.hostPlatform.system}.alacritty ];
      xdg.terminal-exec = {
        enable = true;
        # the package's desktop file; its `Exec=alacritty` finds the wrapper in PATH
        settings.default = lib.mkDefault [ "Alacritty.desktop" ];
      };
    };
}
