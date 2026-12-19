# spotify-player, wrapped (modules/wrappers/modules.nix): its config
# folder rendered from these options and passed with `--config-folder`.
#
#   app                  app.toml; starts from the defaults in ./app.toml, each
#                        leaf a default, so one key can be set on its own
#   keymap               key sequence -> command, overlaid on the built-in
#                        keymap
#   keymapDefaults       false: unbind every built-in key not rebound above
#   themeToml            theme.toml verbatim. Left empty, the theme is
#                        generated from `theme` (theme.nix) and selected in
#                        app.toml.
#   forceSixelAlacritty  run as TERM=foot inside alacritty, which makes the
#                        cover art render via sixel
#
# Programs for the cover image viewer go in `runtimePkgs`, as for any wrapper.
#
# `spotify-player-default` is the program as is, `spotify-player` adds the
# personal layer; `.wrap { ... }` changes either. `checks.spotify-player`
# reads both variants' files and the personal wrapper.
{
  self,
  lib,
  config,
  ...
}:
let
  inherit (config) theme;

  defaultApp = fromTOML (builtins.readFile ./app.toml);

  # spotify-player merges the user keymap over its built-in one, which is what
  # keymap.toml lists. It is only needed to unbind keys.
  builtinKeymap = lib.listToAttrs (
    map (k: lib.nameValuePair k.key_sequence k.command) (
      (fromTOML (builtins.readFile ./keymap.toml)).keymaps
    )
  );

  program =
    {
      config,
      lib,
      wlib,
      pkgs,
      ...
    }:
    let
      c = config.theme.colors;
      # base16 -> ANSI slots, as in base16-shell
      generatedTheme = {
        themes = [
          {
            name = "wrapper";
            palette = lib.mapAttrs (_: v: "#${v}") {
              background = c.base00;
              foreground = c.base05;
              black = c.base00;
              red = c.base08;
              green = c.base0B;
              yellow = c.base0A;
              blue = c.base0D;
              magenta = c.base0E;
              cyan = c.base0C;
              white = c.base05;
              bright_black = c.base03;
              bright_red = c.base08;
              bright_green = c.base0B;
              bright_yellow = c.base0A;
              bright_blue = c.base0D;
              bright_magenta = c.base0E;
              bright_cyan = c.base0C;
              bright_white = c.base07;
            };
          }
        ];
      };
      generated = config.themeToml == { };
      app = if generated then config.app // { theme = "wrapper"; } else config.app;
      keymap =
        lib.optionalAttrs (!config.keymapDefaults) (lib.mapAttrs (_: _: "None") builtinKeymap)
        // config.keymap;
      file = name: value: {
        relPath = "spotify-player/${name}.toml";
        format = "toml";
        inherit value;
      };
    in
    {
      imports = [
        wlib.modules.default
        self.modules.wrapper.default
      ];

      options = {
        app = lib.mkOption { type = wlib.types.tomlValue; };
        keymap = lib.mkOption {
          type = lib.types.attrsOf lib.types.anything;
          default = { };
        };
        keymapDefaults = lib.mkOption {
          type = lib.types.bool;
          default = true;
        };
        themeToml = lib.mkOption {
          type = wlib.types.tomlValue;
          default = { };
        };
        forceSixelAlacritty = lib.mkOption {
          type = lib.types.bool;
          default = false;
        };
      };

      config = {
        package = lib.mkDefault pkgs.spotify-player;
        app = lib.mapAttrsRecursive (_: lib.mkDefault) defaultApp;
        # the folder holds only the files that differ from spotify-player's defaults
        constructFiles = {
          theme = file "theme" (if generated then generatedTheme else config.themeToml);
          app = lib.mkIf (app != defaultApp) (file "app" app);
          keymap = lib.mkIf (keymap != { }) (
            file "keymap" {
              keymaps = lib.mapAttrsToList (key_sequence: command: { inherit key_sequence command; }) keymap;
            }
          );
        };
        flags."--config-folder" = dirOf config.constructFiles.theme.path;
        runShell = lib.optional config.forceSixelAlacritty ''if [ "$TERM" = alacritty ]; then export TERM=foot; fi'';
      };
    };

  personal = {
    imports = [ self.wrapperModules.spotify-player-default ];
    # the login credentials are cached here
    persist.directories = [ ".cache/spotify-player" ];
    forceSixelAlacritty = true;
    keymapDefaults = false;
    app = {
      cover_img_length = 10;
      cover_img_width = 5;
      cover_img_scale = 1.8;
    };
    keymap = {
      "+".VolumeChange.offset = 5;
      "ü".VolumeChange.offset = -5;
      "*".VolumeChange.offset = 1;
      "Ü".VolumeChange.offset = -1;

      "home" = "PreviousTrack";
      "end" = "NextTrack";
      "space" = "ResumePause";
      "m" = "Mute";

      "R" = "Repeat";
      "S" = "Shuffle";
      "s s" = "SeekStart";
      "s f".SeekForward = { };
      "s b".SeekBackward = { };
      "." = "ShowActionsOnCurrentTrack";
      "_ _" = "PlayRandom";

      "backspace" = "PreviousPage";
      ": b" = "PreviousPage";
      "esc" = "ClosePopup";
      ": q" = "Quit";
      "?" = "OpenCommandHelp";
      ": h" = "OpenCommandHelp";

      ": r" = "RefreshPlayback";
      ": R" = "RestartIntegratedClient";

      "h" = "FocusPreviousWindow";
      "j" = "SelectNextOrScrollDown";
      "k" = "SelectPreviousOrScrollUp";
      "l" = "FocusNextWindow";
      "J" = "PageSelectNextOrScrollDown";
      "K" = "PageSelectPreviousOrScrollUp";
      "C-j" = "SelectLastOrScrollToBottom";
      "C-k" = "SelectFirstOrScrollToTop";

      "H" = "PreviousPage";
      "L" = "ChooseSelected";

      "left" = "FocusPreviousWindow";
      "C-left" = "FocusPreviousWindow";
      "down" = "SelectNextOrScrollDown";
      "up" = "SelectPreviousOrScrollUp";
      "right" = "FocusNextWindow";
      "C-right" = "FocusNextWindow";
      "page_down" = "PageSelectNextOrScrollDown";
      "page_up" = "PageSelectPreviousOrScrollUp";
      "C-page_down" = "SelectLastOrScrollToBottom";
      "C-page_up" = "SelectFirstOrScrollToTop";

      "enter" = "ChooseSelected";
      "tab" = "ShowActionsOnSelectedItem";
      "backtab" = "ShowActionsOnCurrentContext";
      "e" = "AddSelectedItemToQueue";

      ": s t" = "SwitchTheme";
      ": s d" = "SwitchDevice";
      "/" = "Search";
      ": u p" = "BrowseUserPlaylists";
      ": u i" = "BrowseUserFollowedArtists";
      ": u a" = "BrowseUserSavedAlbums";

      "g c" = "CurrentlyPlayingContextPage";
      "g t" = "TopTrackPage";
      "g r" = "RecentlyPlayedTrackPage";
      "g l" = "LikedTrackPage";
      "g L" = "LyricsPage";
      "g u l" = "LibraryPage";
      "g s" = "SearchPage";
      "g b" = "BrowsePage";
      "g e" = "Queue";
      ": o" = "OpenSpotifyLinkFromClipboard";
      "g g" = "JumpToCurrentTrackInContext";
      "g h" = "JumpToHighlightTrackInContext";

      "s t" = "SortTrackByTitle";
      "s i" = "SortTrackByArtists";
      "s a" = "SortTrackByAlbum";
      "s D" = "SortTrackByAddedDate";
      "s d" = "SortTrackByDuration";
      "s u l a" = "SortLibraryAlphabetically";
      "s u l r" = "SortLibraryByRecent";
      "s r" = "ReverseTrackOrder";
    };
  };
in
{
  flake.wrappers.spotify-player-default = program;
  flake.wrappers.spotify-player = personal;

  perSystem =
    { config, pkgs, ... }:
    {
      checks.spotify-player =
        let
          files = p: p.configuration.constructFiles;
          mine = files config.packages.spotify-player;
          plain = files config.packages.spotify-player-default;
        in
        # the default variant keeps the built-in keymap, so it writes no keymap.toml
        assert
          lib.attrNames plain == [
            "app"
            "theme"
          ];
        pkgs.runCommand "check-spotify-player" { } ''
          grep -qx 'theme = "wrapper"' ${mine.app.outPath}
          grep -qx 'cover_img_scale = 1.8' ${mine.app.outPath}
          # "N" is built in and not rebound by personal, so it is unbound
          grep -qx 'key_sequence = "N"' ${mine.keymap.outPath}
          grep -qx 'command = "None"' ${mine.keymap.outPath}
          grep -q '"#${theme.colors.base05}"' ${plain.theme.outPath}
          grep -q 'TERM=foot' ${lib.getExe config.packages.spotify-player}
          ! grep -q 'TERM=foot' ${lib.getExe config.packages.spotify-player-default}
          grep -q -- --config-folder ${lib.getExe config.packages.spotify-player-default}
          touch $out
        '';
    };
}
