# What every desktop session needs, whichever compositor and shell it has.
# Part of the `desktop` aspect. Everything is `mkDefault`, hosts override.
# How GTK and Qt programs look is theme.nix.
{ self, lib, ... }:
{
  flake.modules.nixos.desktop =
    { pkgs, ... }:
    {
      key = "modules/desktop/session/session.nix";

      imports = [ self.modules.nixos.persist ];

      # volumes and default devices, or they reset on every boot
      persist.home.directories = [ ".local/state/wireplumber" ];

      # the compositor's key binds call wpctl, brightnessctl and playerctl
      environment.systemPackages = with pkgs; [
        brightnessctl
        playerctl
        wireplumber
        # icons, and the cursors of `xdg.icons.fallbackCursorThemes` (the greeter's too)
        adwaita-icon-theme
      ];

      services.udev.packages = [ pkgs.brightnessctl ];
      xdg.icons.fallbackCursorThemes = lib.mkDefault [ "Adwaita" ];

      security.polkit.enable = lib.mkDefault true;
      security.rtkit.enable = lib.mkDefault true;
      services.pipewire = {
        enable = lib.mkDefault true;
        alsa.enable = lib.mkDefault true;
        pulse.enable = lib.mkDefault true;
      };

      # the families of the default theme (modules/wrappers/theme.nix)
      fonts.packages = with pkgs; [
        nerd-fonts.dejavu-sans-mono
        noto-fonts-color-emoji
      ];
    };
}
