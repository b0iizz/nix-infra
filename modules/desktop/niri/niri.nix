# niri, wrapped with nix-wrapper-modules' own niri module
# (`wlib.wrapperModules.niri`, modules/wrappers/modules.nix). This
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
# Binds a host adds (`wrappers.niri.settings.binds`, below) join the wrapper's
# own: a key bound in both places gets two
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
  flake.wrappers.niri =
    {
      config,
      wlib,
      pkgs,
      ...
    }:
    let
      c = self.lib.theme.hash config.theme.colors;
      g = config.theme.geometry;
      noArgs = _: { };
      locked = cmd: _: {
        props.allow-when-locked = true;
        content.spawn-sh = cmd;
      };
      # actions without arguments, by key
      plain = lib.mapAttrs (_: action: { ${action} = noArgs; });
      # one modifier per verb: Mod focuses, +Ctrl moves, +Shift is the monitor
      direction =
        dir: keys: focus: move:
        lib.mergeAttrsList (
          map (
            k:
            plain {
              "Mod+${k}" = focus;
              "Mod+Ctrl+${k}" = move;
              "Mod+Shift+${k}" = "focus-monitor-${dir}";
              "Mod+Shift+Ctrl+${k}" = "move-column-to-monitor-${dir}";
            }
          ) keys
        );
      workspace = n: {
        "Mod+${toString n}".focus-workspace = n;
        "Mod+Ctrl+${toString n}".move-column-to-workspace = n;
      };
      # a mouse wheel turns many notches at once
      wheel = action: _: {
        props.cooldown-ms = 150;
        content.${action} = noArgs;
      };
    in
    {
      imports = [
        wlib.wrapperModules.niri
        self.modules.wrapper.default
      ];

      package = pkgs.niri;
      # niri starts it itself when it finds it in PATH
      runtimePkgs = [ pkgs.xwayland-satellite ];

      settings = {
        prefer-no-csd = noArgs;

        input = {
          keyboard = {
            xkb.layout = "de";
            numlock = noArgs;
          };
          touchpad.tap = noArgs;
        };

        cursor.hide-after-inactive-ms = 2500;

        # the help pop-up at every login; Mod+Shift+# still shows it
        hotkey-overlay.skip-at-startup = noArgs;

        # all windows round, cut to their rounded shape
        window-rules = [
          {
            geometry-corner-radius = g.radius;
            clip-to-geometry = true;
          }
        ];

        layer-rules = [
          # the shell's floating bar (modules/desktop/shell/Bar.qml): a shadow
          # that follows its rounded box
          {
            matches = [ { namespace = "^quickshell-bar$"; } ];
            geometry-corner-radius = g.radius;
            shadow.on = noArgs;
          }
          # the wallpaper stays behind the zoomed-out workspaces of the overview
          {
            matches = [ { namespace = "^awww-daemon$"; } ];
            place-within-backdrop = true;
          }
        ];

        overview.backdrop-color = c.base01;

        layout = {
          gaps = g.gap;
          # the wallpaper sits in the backdrop (layer-rules), behind the workspaces
          background-color = "transparent";
          shadow = {
            on = noArgs;
            softness = 30;
            spread = 4;
            offset = _: {
              props = {
                x = 0;
                y = 6;
              };
            };
            color = "#00000070";
          };
          insert-hint.color = c.base0D + "80";
          tab-indicator = {
            active-color = c.base0D;
            inactive-color = c.base03;
            corner-radius = g.radius / 2;
            gap = 4;
            width = 4;
          };
          preset-column-widths = [
            { proportion = 0.33333; }
            { proportion = 0.5; }
            { proportion = 0.66667; }
            { fixed = 1000; }
          ];
          default-column-width.proportion = 0.5;
          focus-ring.off = noArgs;
          border = {
            width = 2;
            active-color = c.base0D;
            inactive-color = c.base03;
            urgent-color = c.base08;
          };
        };

        # niri's default scheme (its resources/default-config.kdl), which its
        # hotkey overlay lists; keys of US punctuation are where they sit on the
        # German layout. Mod+Space (launcher), Mod+Alt+L (lock) and
        # Ctrl+Alt+Delete (power menu) are bound by those features.
        binds =
          direction "left" [ "Left" "H" ] "focus-column-left" "move-column-left"
          // direction "right" [ "Right" "L" ] "focus-column-right" "move-column-right"
          // direction "down" [
            "Down"
            "J"
          ] "focus-window-or-workspace-down" "move-window-down-or-to-workspace-down"
          // direction "up" [ "Up" "K" ] "focus-window-or-workspace-up" "move-window-up-or-to-workspace-up"
          // lib.mergeAttrsList (map workspace (lib.range 1 9))
          // plain {
            "Mod+Shift+Numbersign" = "show-hotkey-overlay";
            "Mod+O" = "toggle-overview";
            "Mod+Q" = "close-window";
            "Mod+Shift+E" = "quit";
            "Mod+Shift+P" = "power-off-monitors";

            "Mod+Home" = "focus-column-first";
            "Mod+End" = "focus-column-last";
            "Mod+Ctrl+Home" = "move-column-to-first";
            "Mod+Ctrl+End" = "move-column-to-last";

            # workspaces: +Ctrl takes the column along, +Shift the workspace itself
            "Mod+U" = "focus-workspace-down";
            "Mod+I" = "focus-workspace-up";
            "Mod+Page_Down" = "focus-workspace-down";
            "Mod+Page_Up" = "focus-workspace-up";
            "Mod+Ctrl+U" = "move-column-to-workspace-down";
            "Mod+Ctrl+I" = "move-column-to-workspace-up";
            "Mod+Ctrl+Page_Down" = "move-column-to-workspace-down";
            "Mod+Ctrl+Page_Up" = "move-column-to-workspace-up";
            "Mod+Shift+U" = "move-workspace-down";
            "Mod+Shift+I" = "move-workspace-up";
            "Mod+Shift+Page_Down" = "move-workspace-down";
            "Mod+Shift+Page_Up" = "move-workspace-up";
            "Mod+Tab" = "focus-workspace-previous";

            # windows in columns: ü and + are US [ and ]
            "Mod+Udiaeresis" = "consume-or-expel-window-left";
            "Mod+Plus" = "consume-or-expel-window-right";
            "Mod+Comma" = "consume-window-into-column";
            "Mod+Period" = "expel-window-from-column";
            "Mod+W" = "toggle-column-tabbed-display";

            # sizes: R steps through presets, F fills
            "Mod+R" = "switch-preset-column-width";
            "Mod+Shift+R" = "switch-preset-column-width-back";
            "Mod+Ctrl+Shift+R" = "switch-preset-window-height";
            "Mod+Ctrl+R" = "reset-window-height";
            "Mod+F" = "maximize-column";
            "Mod+Shift+F" = "fullscreen-window";
            "Mod+Ctrl+F" = "expand-column-to-available-width";
            "Mod+M" = "maximize-window-to-edges";
            "Mod+C" = "center-column";
            "Mod+Ctrl+C" = "center-visible-columns";

            "Mod+V" = "toggle-window-floating";
            "Mod+Shift+V" = "switch-focus-between-floating-and-tiling";

            "Print" = "screenshot";
            "Ctrl+Print" = "screenshot-screen";
            "Alt+Print" = "screenshot-window";
          }
          // {
            "Mod+T" = self.lib.niriSpawn "Terminal" [
              (lib.getExe (self.wrappers.alacritty.wrap { inherit pkgs; }))
            ];
            # by name: the librewolf role installs the host's build, with its extensions
            "Mod+D" = self.lib.niriSpawn "Browser" [ "librewolf" ];

            # ß and ´ are US - and =
            "Mod+Ssharp".set-column-width = "-10%";
            "Mod+Dead_Acute".set-column-width = "+10%";
            "Mod+Shift+Ssharp".set-window-height = "-10%";
            "Mod+Shift+Dead_Acute".set-window-height = "+10%";

            # hands every key to a VM or remote desktop; this bind itself always works
            "Mod+Escape" = _: {
              props.allow-inhibiting = false;
              content.toggle-keyboard-shortcuts-inhibit = noArgs;
            };

            "Mod+WheelScrollDown" = wheel "focus-workspace-down";
            "Mod+WheelScrollUp" = wheel "focus-workspace-up";
            "Mod+Ctrl+WheelScrollDown" = wheel "move-column-to-workspace-down";
            "Mod+Ctrl+WheelScrollUp" = wheel "move-column-to-workspace-up";
            "Mod+Shift+WheelScrollDown".focus-column-right = noArgs;
            "Mod+Shift+WheelScrollUp".focus-column-left = noArgs;
            "Mod+Ctrl+Shift+WheelScrollDown".move-column-right = noArgs;
            "Mod+Ctrl+Shift+WheelScrollUp".move-column-left = noArgs;

            "XF86AudioRaiseVolume" = locked "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+";
            "XF86AudioLowerVolume" = locked "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-";
            "XF86AudioMute" = locked "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
            "XF86AudioMicMute" = locked "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle";
            # `brightness`: modules/desktop/session/session.nix
            "XF86MonBrightnessUp" = locked "brightness set 5%+";
            "XF86MonBrightnessDown" = locked "brightness set 5%-";
            "XF86AudioPlay" = locked "playerctl play-pause";
            "XF86AudioStop" = locked "playerctl stop";
            "XF86AudioNext" = locked "playerctl next";
            "XF86AudioPrev" = locked "playerctl previous";
          };
      };
    };

  # a bind that spawns argv, shown in niri's hotkey overlay under `title`
  # instead of argv's first word (a store path, or just "quickshell")
  flake.lib.niriSpawn = title: argv: _: {
    props.hotkey-overlay-title = title;
    content.spawn = argv;
  };

  perSystem =
    { config, ... }:
    {
      # building it runs `niri validate` on the config (upstream's installPhase)
      checks.niri-config = config.packages.niri;

      # an output's scale reaches niri (its config.kdl and the greeter's
      # scale: modules/desktop/shell/check.nix)
      desktopTests.testOutputs = h: {
        expr = (h.niri h.fullLaptop).outputs;
        expected.eDP-1.scale = 1.5;
      };
    };

  # The compositor of the `desktop` aspect (modules/desktop/options.nix). The
  # wrapper is installed through `.install`, so `wrappers.niri` is the wrapper
  # module itself, and features add to its settings directly:
  #
  #   wrappers.niri.settings.binds."Mod+Space" = self.lib.niriSpawn "Launcher" [ "quickshell" ... ];
  #   wrappers.niri.settings.outputs.eDP-1.scale = 1.5;   # the greeter takes the scale too
  #
  # `programs.niri` installs it (so `wrappers.niri.enable` stays off), the
  # greeter starts its `niri-session`, and nixpkgs' niri module installs its
  # (patched) `niri.service`.
  flake.modules.nixos.desktop =
    { config, ... }:
    {
      key = "modules/desktop/niri/niri.nix";

      imports = [ self.wrappers.niri.install ];

      config.programs.niri = {
        enable = true;
        package = config.wrappers.niri.wrapper;
      };

      config.desktop.bar.items.NiriWorkspaces = {
        position = "left";
        order = 10;
        qml = ./Workspaces.qml;
      };
    };
}
