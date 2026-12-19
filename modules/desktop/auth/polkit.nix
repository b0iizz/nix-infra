# The polkit agent, part of the `desktop` aspect: the `PolkitAgent` overlay.
# With the `fingerprint` aspect, polkit's PAM service asks for the password
# first and the fingerprint second (fingerprint.nix).
{ lib, ... }:
{
  flake.modules.nixos.desktop = {
    key = "modules/desktop/auth/polkit.nix";

    security.polkit.enable = lib.mkDefault true;

    desktop.overlays.PolkitAgent.qml = ./PolkitAgent.qml;
  };
}
