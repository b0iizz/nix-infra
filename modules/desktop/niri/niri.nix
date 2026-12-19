# niri, wrapped with nix-wrapper-modules' own niri module
# (`wlib.wrapperModules.niri`, new engine: modules/wrappers/modules.nix). This
# file only holds our settings; upstream's module does the rest:
#
#   - renders `settings` to KDL (`wlib.generators.toKdl`) and runs
#     `niri validate` on it at build time
#   - wraps only `bin/niri` with `NIRI_CONFIG`, and points the package's
#     `niri.service` at the wrapper; `niri-session` (which starts that unit)
#     stays the package's own
#   - adds `ExecReload` and `X-ReloadIfChanged` to the unit, so a deploy loads
#     a changed config into the running niri instead of skipping it
#
# A bind is an action node, its arguments as values:
#
#   "Mod+Q".close-window = _: { };          # no arguments
#   "Mod+1".focus-workspace = 1;
#   "Mod+T".spawn = [ "alacritty" "-e" "htop" ];
#   "XF86AudioMute" = _: { props.allow-when-locked = true; content.spawn-sh = "..."; };
#
# Binds from NixOS add to the wrapper's: a key bound in both places gets two
# actions, which `niri validate` rejects, so a key the wrapper binds cannot be
# rebound. Write outputs as sets (`eDP-1.scale = 1.5`): the greeter reads them.
#
# The KDL from outside: `pkg.configuration.constructFiles.generatedConfig.outPath`.
# Nothing is started here: the session's programs are systemd user units
# (`self.lib.sessionService`, modules/desktop/options.nix).
#
# The KDL is niri's own, see https://yalter.github.io/niri/Configuration%3A-Introduction.html.
{ self, lib, ... }:
{
  perSystem =
    { config, pkgs, ... }:
    let
      packages = config.packages;
    in
    {
      wrapperModules.niri =
        { config, wlib, ... }:
        let
          c = self.lib.theme.hash config.theme.colors;
          noArgs = _: { };
          locked = cmd: _: {
            props.allow-when-locked = true;
            content.spawn-sh = cmd;
          };
          focusMove = key: dir: {
            "Mod+${key}"."focus-column-${dir}" = noArgs;
            "Mod+Ctrl+${key}"."move-column-${dir}" = noArgs;
          };
          workspace = n: {
            "Mod+${toString n}".focus-workspace = n;
            "Mod+Ctrl+${toString n}".move-column-to-workspace = n;
          };
          # actions without arguments, by key
          plain = lib.mapAttrs (_: action: { ${action} = noArgs; });
        in
        {
          imports = [ wlib.wrapperModules.niri ];

          package = pkgs.niri;
          # niri starts it itself when it finds it in PATH
          runtimePkgs = [ pkgs.xwayland-satellite ];

          settings = {
            prefer-no-csd = noArgs;

            input = {
              keyboard = {
                xkb = {
                  layout = "de,us";
                  variant = ",dvorak";
                  options = "grp:caps_toggle";
                };
                numlock = noArgs;
              };
              touchpad.tap = noArgs;
            };

            cursor.hide-after-inactive-ms = 2500;

            layout = {
              gaps = 16;
              preset-column-widths = [
                { proportion = 0.33333; }
                { proportion = 0.5; }
                { proportion = 0.66667; }
                { fixed = 1000; }
              ];
              default-column-width.proportion = 0.5;
              focus-ring.off = noArgs;
              border = {
                width = 4;
                active-color = c.base0D;
                inactive-color = c.base03;
                urgent-color = c.base08;
              };
            };

            binds =
              plain {
                "Mod+Q" = "close-window";
                "Mod+Shift+E" = "quit";
                "Ctrl+Alt+Delete" = "quit";
                "Mod+Shift+P" = "power-off-monitors";

                "Mod+O" = "toggle-overview";
                "Mod+Shift+Numbersign" = "show-hotkey-overlay";

                "Mod+Down" = "focus-window-or-workspace-down";
                "Mod+J" = "focus-window-or-workspace-down";
                "Mod+Up" = "focus-window-or-workspace-up";
                "Mod+K" = "focus-window-or-workspace-up";
                "Mod+Ctrl+Down" = "move-window-down-or-to-workspace-down";
                "Mod+Ctrl+J" = "move-window-down-or-to-workspace-down";
                "Mod+Ctrl+Up" = "move-window-up-or-to-workspace-up";
                "Mod+Ctrl+K" = "move-window-up-or-to-workspace-up";

                "Mod+Home" = "focus-column-first";
                "Mod+End" = "focus-column-last";

                # Mod+Shift+L is the lock's, Mod+Space the launcher's (their own modules)
                "Mod+Shift+Left" = "focus-monitor-left";
                "Mod+Shift+H" = "focus-monitor-left";
                "Mod+Shift+Right" = "focus-monitor-right";
                "Mod+Shift+Down" = "focus-monitor-down";
                "Mod+Shift+J" = "focus-monitor-down";
                "Mod+Shift+Up" = "focus-monitor-up";
                "Mod+Shift+K" = "focus-monitor-up";
                "Mod+Ctrl+Shift+Left" = "move-column-to-monitor-left";
                "Mod+Ctrl+Shift+H" = "move-column-to-monitor-left";
                "Mod+Ctrl+Shift+Right" = "move-column-to-monitor-right";
                "Mod+Ctrl+Shift+L" = "move-column-to-monitor-right";

                "Mod+U" = "focus-workspace-down";
                "Mod+I" = "focus-workspace-up";
                "Mod+Page_Down" = "focus-workspace-down";
                "Mod+Page_Up" = "focus-workspace-up";
                "Mod+Ctrl+U" = "move-column-to-workspace-down";
                "Mod+Ctrl+I" = "move-column-to-workspace-up";

                "Mod+Comma" = "consume-window-into-column";
                "Mod+Period" = "expel-window-from-column";
                "Mod+W" = "toggle-column-tabbed-display";

                "Mod+R" = "switch-preset-column-width";
                "Mod+Shift+R" = "switch-preset-window-height";
                "Mod+F" = "maximize-column";
                "Mod+Shift+F" = "fullscreen-window";
                "Mod+C" = "center-column";

                "Print" = "screenshot";
                "Ctrl+Print" = "screenshot-screen";
                "Alt+Print" = "screenshot-window";
              }
              // {
                "Mod+T".spawn = lib.getExe packages.alacritty;
                # by name: the librewolf role installs the host's build, with its extensions
                "Mod+D".spawn = "librewolf";
                "Mod+Ssharp".set-column-width = "-10%";
                "Mod+Dead_Acute".set-column-width = "+10%";

                "XF86AudioRaiseVolume" = locked "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+";
                "XF86AudioLowerVolume" = locked "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-";
                "XF86AudioMute" = locked "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
                "XF86AudioMicMute" = locked "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle";
                "XF86MonBrightnessUp" = locked "brightnessctl -e4 -n2 set 5%+";
                "XF86MonBrightnessDown" = locked "brightnessctl -e4 -n2 set 5%-";
                "XF86AudioPlay" = locked "playerctl play-pause";
                "XF86AudioStop" = locked "playerctl stop";
                "XF86AudioNext" = locked "playerctl next";
                "XF86AudioPrev" = locked "playerctl previous";
              }
              // focusMove "H" "left"
              // focusMove "Left" "left"
              // focusMove "L" "right"
              // focusMove "Right" "right"
              // lib.foldl' lib.mergeAttrs { } (map workspace (lib.range 1 9));
          };
        };

      # building it runs `niri validate` on the config (upstream's installPhase)
      checks.niri-config = config.packages.niri;

      # an output's scale reaches niri (its config.kdl and the greeter's
      # scale: modules/desktop/shell/check.nix)
      desktopTests.testOutputs = h: {
        expr = (h.niri h.scaledGreeter).outputs;
        expected.eDP-1.scale = 1.5;
      };
    };

  # The compositor of the `desktop` aspect (modules/desktop/options.nix).
  # `niri.settings` is merged into the wrapper's settings (above); features
  # write it directly:
  #
  #   niri.settings.binds."Mod+Space".spawn = [ "quickshell" ... ];
  #   niri.settings.outputs.eDP-1.scale = 1.5;   # the greeter takes the scale too
  #
  # The greeter starts `niri-session` of `programs.niri.package`, and
  # nixpkgs' niri module installs the package's (patched) `niri.service`.
  flake.modules.nixos.desktop =
    { config, pkgs, ... }:
    {
      key = "modules/desktop/niri/niri.nix";

      options.niri.settings = lib.mkOption {
        # merges as upstream's settings do (lists concatenated), which check it again
        type = self.lib.wlib.types.lazyAttrsRecursive;
        default = { };
        example.outputs.eDP-1.scale = 1.5;
        description = "niri settings in the form of nix-wrapper-modules' niri module, added to the wrapper's own.";
      };

      config.programs.niri = {
        enable = true;
        package = self.packages.${pkgs.stdenv.hostPlatform.system}.niri.wrap {
          inherit (config.niri) settings;
        };
      };

      config.desktop.bar.items.NiriWorkspaces = {
        position = "left";
        order = 10;
        qml = ./Workspaces.qml;
      };
    };
}
