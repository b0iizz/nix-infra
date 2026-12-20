# Wallpaper daemon (awww, the successor of swww, for its transitions) and the
# widget to change it. Part of the `desktop` aspect.
#
#   desktop.wallpaper.directory   where the picker looks for images, by default
#                                 a collection fetched from GitHub (below)
#   desktop.wallpaper.default     shown when there is nothing to restore
#   desktop.wallpaper.transition  what awww animates between two wallpapers
#
# The daemon is the user unit `awww-daemon`, started with the session. awww
# keeps the last image in its own cache and shows it again when it starts;
# only when it has nothing to show (first start, or the remembered file is
# gone) the unit `wallpaper-default` sets the default. The widget is the `WallpaperPicker` overlay: a grid of
# thumbnails, a click sets the wallpaper. Open it with
# `quickshell ipc call wallpaper toggle`, from the "Wallpaper" launcher
# entry or the bar button.
#
# Setting one also copies it to /var/lib/wallpaper/<user>, readable by all:
# the lock screen shows it, and so does the login screen, which runs as
# another user and cannot look into the homes. Both screens show the default
# for a user who has not chosen one yet.
{
  self,
  lib,
  ...
}:
{
  # The collection and its default, for hosts without a desktop too
  # (modules/roles/jellyfin-theme.nix). Not a flake input: those are fetched
  # again by every `nix flake update`. To take newer images, change the rev
  # and the hash.
  flake.lib.wallpaper = rec {
    source =
      pkgs:
      pkgs.fetchFromGitHub {
        owner = "b0iizz";
        repo = "wallpapers";
        rev = "4f8ae72e22c8fd160660f9cde6097acc8477731d";
        hash = "sha256-D4btmZ3E3eNdQZ9vqn3jHDGknkVjH4cC9aL5zezHTdc=";
      };
    default = pkgs: "${source pkgs}/22.png";
  };

  flake.modules.nixos.desktop =
    { config, pkgs, ... }:
    let
      cfg = config.desktop.wallpaper;
      awww = lib.getExe pkgs.awww;

      # each user's current wallpaper, `<saved>/<user>` (see the top)
      saved = "/var/lib/wallpaper";
      current = "${saved}/$(id -un)";

      # The picker runs `wallpaper-set <image>`. The copy comes last: if it
      # fails, the wallpaper is changed all the same.
      setAwww = pkgs.writeShellApplication {
        name = "wallpaper-set";
        runtimeInputs = [ pkgs.coreutils ];
        text = ''
          ${awww} img "$1" \
            --transition-type ${cfg.transition.type} \
            --transition-duration ${toString cfg.transition.duration} \
            --transition-fps ${toString cfg.transition.fps}
          cp -- "$1" "${current}"
        '';
      };

      # awww shows a plain color until it is given an image. The daemon
      # restores the last one by running `awww img` itself, a moment after it
      # answers; only when no image has come after a few seconds, set the default.
      setDefault = pkgs.writeShellApplication {
        name = "wallpaper-default";
        runtimeInputs = [
          pkgs.awww
          pkgs.coreutils
          pkgs.gnugrep
        ];
        text = ''
          # the outputs without an image, from lines like ": eDP-1: 1504x1003, ... displaying: color: 000000"
          bare() { { awww query 2>/dev/null || true; } | grep 'displaying: color' | cut -d: -f2 | tr -d ' ' | paste -sd, - || true; }
          # an empty answer: the daemon is up but has no outputs yet
          for _ in $(seq 25); do
            if [ -n "$(awww query 2>/dev/null || true)" ] && [ -z "$(bare)" ]; then exit 0; fi
            sleep 0.2
          done
          # the copy of the user's own choice first: setting the default here
          # would make awww remember it instead
          file="${current}"
          [ -s "$file" ] || file=${lib.escapeShellArg cfg.default}
          outputs=$(bare)
          if [ -n "$outputs" ]; then
            awww img --outputs "$outputs" "$file" --transition-type none
          fi
        '';
      };
    in
    {
      key = "modules/desktop/wallpaper/wallpaper.nix";

      imports = [ self.modules.nixos.persist ];

      options.desktop.wallpaper = {
        directory = lib.mkOption {
          type = lib.types.str;
          default = "${self.lib.wallpaper.source pkgs}";
          defaultText = "github:b0iizz/wallpapers, pinned in the module";
          description = "Directory with the images; a leading `~` is the home directory.";
        };

        default = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = self.lib.wallpaper.default pkgs;
          defaultText = "22.png of the pinned collection";
          description = "Image to show when there is nothing to restore; null for none.";
        };

        transition = {
          type = lib.mkOption {
            type = lib.types.enum [
              "none"
              "simple"
              "fade"
              "left"
              "right"
              "top"
              "bottom"
              "wipe"
              "wave"
              "grow"
              "center"
              "any"
              "outer"
              "random"
            ];
            default = "grow";
          };
          duration = lib.mkOption {
            type = lib.types.numbers.positive;
            default = 1.5;
            description = "Seconds; not used by `simple`.";
          };
          fps = lib.mkOption {
            type = lib.types.ints.positive;
            default = 60;
            description = "At least what the monitors do.";
          };
        };
      };

      config = {
        # awww's memory of the last image
        persist.home.directories = [ ".cache/awww" ];
        persist.directories = [ saved ];
        # the daemon restores the last image by running `awww` from PATH
        environment.systemPackages = [ pkgs.awww ];

        # one file per user, which only that user may write
        systemd.tmpfiles.rules = [
          "d ${saved} 0755 root root -"
        ]
        ++ lib.mapAttrsToList (name: u: "f ${saved}/${name} 0644 ${name} ${u.group} -") (
          lib.filterAttrs (_: u: u.isNormalUser) config.users.users
        );

        systemd.user.services.awww-daemon = self.lib.sessionService (lib.getExe' pkgs.awww "awww-daemon");
        systemd.user.services.wallpaper-default = lib.mkIf (cfg.default != null) (
          lib.mkMerge [
            (self.lib.sessionService (lib.getExe setDefault))
            # it waits for the daemon itself; a failure would repeat every 5 s
            {
              serviceConfig = {
                Type = "oneshot";
                Restart = lib.mkForce "no";
              };
            }
          ]
        );

        desktop.overlays.WallpaperPicker.qml = ./WallpaperPicker.qml;
        desktop.data.wallpaper = {
          inherit (cfg) directory default;
          inherit saved;
          set = lib.getExe setAwww;
        };

        desktop.bar.items.WallpaperButton = {
          position = "right";
          order = 900;
          qml = ./WallpaperButton.qml;
        };

        desktop.launcher.entries.wallpaper = {
          name = "Wallpaper";
          exec = self.lib.quickshellIpc "wallpaper" "toggle";
        };
      };
    };

  # the copy of the current wallpaper: the user may write it, the login screen read it
  perSystem.desktopTests.testWallpaperCopy = h: {
    expr = lib.elem "f /var/lib/wallpaper/alice 0644 alice users -" h.full.systemd.tmpfiles.rules;
    expected = true;
  };
}
