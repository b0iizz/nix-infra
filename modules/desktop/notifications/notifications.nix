# The notification daemon, part of the `desktop` aspect: the `Notifications`
# overlay owns org.freedesktop.Notifications and shows popups top right.
{
  flake.modules.nixos.desktop = {
    key = "modules/desktop/notifications/notifications.nix";

    desktop.overlays.Notifications.qml = ./Notifications.qml;
  };
}
