# Status widgets for the bar, part of the `desktop` aspect: clock, volume,
# brightness and network are always there, wifi, bluetooth and battery only on
# hosts whose facter report (modules/lib/facter.nix) has that hardware. The
# others are not even compiled into the shell. Each is a
# `desktop.bar.items.<Name>`.
{ self, lib, ... }:
{
  flake.modules.nixos.desktop =
    { config, ... }:
    let
      # absent on the hosts of the desktop-roles check, which have no registry
      report = (config.host-context or { }).facter.report or null;
      facter = self.lib.facter;
      items = config.desktop.bar.items;
      # the widgets with a click menu
      menus = [
        "Network"
        "Wifi"
        "Bluetooth"
      ];
    in
    {
      key = "modules/desktop/bar/widgets.nix";

      desktop.bar.items = {
        Clock = {
          position = "center";
          qml = ./Clock.qml;
        };
        Brightness = {
          position = "right";
          order = 100;
          qml = ./Brightness.qml;
        };
        Volume = {
          position = "right";
          order = 200;
          qml = ./Volume.qml;
        };
        Network = {
          position = "right";
          order = 500;
          qml = ./Network.qml;
        };
      }
      // lib.optionalAttrs (facter.hasBluetooth report) {
        Bluetooth = {
          position = "right";
          order = 300;
          qml = ./Bluetooth.qml;
        };
      }
      // lib.optionalAttrs (facter.hasWifi report) {
        Wifi = {
          position = "right";
          order = 400;
          qml = ./Wifi.qml;
        };
      }
      // lib.optionalAttrs (facter.hasBattery report) {
        Battery = {
          position = "right";
          order = 600;
          qml = ./Battery.qml;
        };
      };

      # the click menus; a widget that is not there leaves its menu out as
      # well. Their frame is also the power menu's and the wallpaper picker's.
      desktop.components = {
        Menu.qml = ./Menu.qml;
        MenuRow.qml = ./MenuRow.qml;
        # the scrolling of Brightness and Volume
        WheelArea.qml = ./WheelArea.qml;
      };
      desktop.overlays = lib.mkMerge (
        map (n: lib.mkIf (items ? ${n}) { "${n}Menu".qml = ./${n}Menu.qml; }) menus
      );

      # and the same menus from the launcher, for what has no bar widget to click
      desktop.launcher.entries = lib.mkMerge (
        map (
          n:
          lib.mkIf (items ? ${n}) {
            "${lib.toLower n}-menu" = {
              name = n;
              exec = self.lib.quickshellIpc "${lib.toLower n}menu" "toggle";
            };
          }
        ) menus
      );

      # what the widgets read from
      hardware.bluetooth.enable = lib.mkIf (items ? Bluetooth) (lib.mkDefault true);
      services.upower.enable = lib.mkIf (items ? Battery) (lib.mkDefault true);
    };
}
