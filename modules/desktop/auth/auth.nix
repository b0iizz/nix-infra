# What the places that ask for a password share, part of the `desktop` aspect:
# the QML they are built from (AuthForm, AuthView, Retry), used by the lock screen
# (lock.nix), the greeter (the same tree, modules/desktop/greeter) and the
# polkit agent, which is here: the `PolkitAgent` overlay. The fingerprint
# reader and every PAM service of these screens are fingerprint.nix.
{ lib, ... }:
{
  flake.modules.nixos.desktop =
    { config, ... }:
    {
      key = "modules/desktop/auth/auth.nix";

      desktop.components.AuthForm.qml = ./AuthForm.qml;
      desktop.components.AuthView.qml = ./AuthView.qml;
      desktop.components.Retry.qml = ./Retry.qml;
      desktop.data.fingerprint = config.services.fprintd.enable;

      security.polkit.enable = lib.mkDefault true;
      desktop.overlays.PolkitAgent.qml = ./PolkitAgent.qml;
    };
}
