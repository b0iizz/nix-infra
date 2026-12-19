# What the places that ask for a password share, part of the `desktop` aspect:
# the QML they are built from (AuthForm, AuthView), used by the lock screen,
# the polkit agent and the greeter (the same tree, Greeter.qml). The fingerprint
# reader is the `fingerprint` aspect (fingerprint.nix); the screens offer it
# when fprintd is on.
{
  flake.modules.nixos.desktop =
    { config, ... }:
    {
      key = "modules/desktop/auth/auth.nix";

      desktop.components.AuthForm.qml = ./AuthForm.qml;
      desktop.components.AuthView.qml = ./AuthView.qml;
      desktop.data.fingerprint = config.services.fprintd.enable;
    };
}
