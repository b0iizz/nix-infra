# The polkit agent, part of the `desktop` aspect: the `PolkitAgent` overlay
# and a PAM service for polkit that asks for the password first and the
# fingerprint second (while fprintd is on, fingerprint.nix).
#
# Polkit's helper runs a single PAM conversation, and with the reader first
# (NixOS' default) the password prompt would only show up after the reader
# gave up. With the password first, an empty answer (Enter) falls through to
# the reader.
{ lib, ... }:
{
  flake.modules.nixos.desktop =
    { config, ... }:
    let
      rules = config.security.pam.services.polkit-1.rules.auth;
    in
    {
      key = "modules/desktop/auth/polkit.nix";

      security.polkit.enable = lib.mkDefault true;
      security.pam.services.polkit-1.rules.auth.fprintd.order = rules.unix.order + 10;

      desktop.overlays.PolkitAgent.qml = ./PolkitAgent.qml;
    };
}
