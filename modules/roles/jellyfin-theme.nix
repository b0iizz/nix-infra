# Jellyfin's web UI in the desktop's colors, with the desktop's default
# wallpaper behind it.
#
#   roles = [ "jellyfin" "jellyfin-theme" ];
#
# The colors are `theme.colors` (modules/wrappers/theme.nix), the palette of the
# laptop's GTK, Qt and shell: the page is `base00`, cards and the header
# `base01`, text `base05`, the accent `base0D`, errors `base08`. Jellyfin's
# dark theme draws from `--jf-palette-*` variables, which the custom CSS
# (branding) overrides, so no selector of the web client is in here.
#
# The wallpaper is the desktop's default (`self.lib.wallpaper.default`, read
# from no host, so atlas evaluates without prometheus), shrunk to a JPEG
# of the screen's width. It is the login screen's image (the splashscreen) and
# also the page background, dimmed with `base00` so the text stays readable
# (`--jf-palette-background-defaultImage`).
#
# Jellyfin loads the branding CSS on the login screen and the user pages, not on
# the admin dashboard (checked in a browser: no stylesheet with the accent is
# there), so the dashboard keeps Jellyfin's own dark theme.
#
# The font stays Jellyfin's: the theme's monospace font would have to be
# embedded in the CSS and is hard to read in lists.
#
# Only the browser's web UI is styled. The native apps take nothing from CSS: the
# official Android TV app shows the splashscreen above as its login background
# and has its own colors, chosen on each TV under Settings > Customization >
# Theme. "Muted purple" (accent #627EC8) is the closest to base0D. Moonfin with
# its Moonbase server plugin could follow `theme.colors` exactly (it takes a
# theme JSON from the server), at the price of a second app and a third party
# plugin; not done.
{
  config,
  lib,
  self,
  ...
}:
let
  t = config.theme;
  hex = base: "#${t.colors.${base}}";
  channel =
    base:
    let
      c = t.colors.${base};
      part = i: toString (lib.fromHexString (builtins.substring i 2 c));
    in
    "${part 0} ${part 2} ${part 4}";
  rgb = base: alpha: "rgb(${channel base} / ${alpha})";
  # darker or lighter variants of an accent, for hover and error states
  mix =
    base: with': percent:
    "color-mix(in srgb, ${hex base} ${toString percent}%, ${with'})";

  # the cards' placeholder colors (a library without a picture), muted
  tone = base: mix base (hex "base01") 60;

  # `html[data-theme]` and not `:root`: the web client's own style tag sets the
  # same variables on `:root, [data-theme]`, so this wins whatever the order
  css = ''
    html[data-theme] {
      --jf-palette-background-default: ${hex "base00"};
      --jf-palette-background-paper: ${hex "base01"};
      --jf-palette-background-paperChannel: ${channel "base01"};
      --jf-palette-background-defaultImage: linear-gradient(${rgb "base00" ".78"}, ${rgb "base00" ".78"}), url("/Branding/Splashscreen");
      --jf-palette-AppBar-defaultBg: ${hex "base01"};
      --jf-palette-AppBar-transparentBg: ${rgb "base01" ".6"};
      --jf-palette-primary-main: ${hex "base0D"};
      --jf-palette-primary-mainChannel: ${channel "base0D"};
      --jf-palette-primary-dark: ${mix "base0D" "black" 70};
      --jf-palette-primary-contrastText: ${hex "base00"};
      --jf-palette-secondary-main: ${hex "base0D"};
      --jf-palette-secondary-mainChannel: ${channel "base0D"};
      --jf-palette-secondary-contrastText: ${hex "base00"};
      --jf-palette-text-primary: ${hex "base05"};
      --jf-palette-text-secondary: ${rgb "base05" ".7"};
      --jf-palette-divider: ${rgb "base05" ".12"};
      --jf-palette-action-hover: ${rgb "base05" ".08"};
      --jf-palette-action-focus: ${rgb "base05" ".12"};
      --jf-palette-error-main: ${hex "base08"};
      --jf-palette-error-light: ${mix "base08" "white" 70};
      --jf-palette-error-contrastText: ${hex "base00"};
      --jf-palette-Alert-infoFilledBg: ${hex "base0D"};
      --jf-palette-Alert-infoFilledColor: ${hex "base00"};
      --jf-palette-FilledInput-bg: ${rgb "base05" ".09"};
      --jf-palette-FilledInput-borderColor: ${rgb "base05" ".09"};
      --jf-palette-Button-inheritContainedBg: ${hex "base02"};
      --jf-palette-Button-inheritContainedHoverBg: ${hex "base03"};
      --jf-palette-SnackbarContent-bg: ${hex "base02"};
      --jf-palette-SnackbarContent-color: ${hex "base05"};
    }
    * {
      scrollbar-color: ${hex "base03"} ${hex "base01"};
    }
    html[data-theme] .defaultCardBackground1 { background-color: ${tone "base0D"}; }
    html[data-theme] .defaultCardBackground2 { background-color: ${tone "base0E"}; }
    html[data-theme] .defaultCardBackground3 { background-color: ${tone "base0B"}; }
    html[data-theme] .defaultCardBackground4 { background-color: ${tone "base0C"}; }
    html[data-theme] .defaultCardBackground5 { background-color: ${tone "base09"}; }
    html[data-theme] .MuiAvatar-colorDefault {
      background-color: ${hex "base0D"};
      color: ${hex "base00"};
    }
  '';
in
{
  flake.modules.nixos.jellyfin-theme =
    { pkgs, ... }:
    {
      jellyfin.splashscreen =
        pkgs.runCommand "jellyfin-wallpaper.jpg" { nativeBuildInputs = [ pkgs.imagemagick ]; }
          ''
            magick ${self.lib.wallpaper.default pkgs} \
              -resize 2560x -background '${hex "base00"}' -flatten -strip -quality 82 $out
          '';
      jellyfin.settings.branding = {
        SplashscreenEnabled = true;
        CustomCss = css;
      };
    };
}
