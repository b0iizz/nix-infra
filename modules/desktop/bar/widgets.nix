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

  perSystem.desktopTests = {
    # what the facter helpers read from a report
    testWidgetHardware =
      _:
      let
        report.hardware = {
          bluetooth = [ { } ];
          network_interface = [
            { unix_device_names = [ "lo" ]; }
            { unix_device_names = [ "wlp170s0" ]; }
          ];
          system.form_factor = "desktop";
        };
        facter = self.lib.facter;
      in
      {
        expr = {
          wifi = facter.hasWifi report;
          bluetooth = facter.hasBluetooth report;
          battery = facter.hasBattery report;
          noWifi = facter.hasWifi { hardware.network_interface = [ { unix_device_names = null; } ]; };
          laptop = facter.hasBattery { hardware.system.form_factor = "laptop"; };
          noReport = [
            (facter.hasWifi null)
            (facter.hasBluetooth null)
            (facter.hasBattery null)
          ];
        };
        expected = {
          wifi = true;
          bluetooth = true;
          battery = false;
          noWifi = false;
          laptop = true;
          noReport = [
            false
            false
            false
          ];
        };
      };
    # wifi, bluetooth and battery widgets, their menus and launcher entries
    # follow the host's report
    testWidgetFacter = h: {
      expr = {
        items = lib.attrNames (h.quickshell h.laptop).barItems;
        menus = lib.filter (lib.hasSuffix "Menu") (h.overlays h.laptop);
        entries = lib.filter (lib.hasSuffix "-menu") (
          lib.attrNames (h.quickshell h.laptop).launcherEntries
        );
        bluetooth = h.laptop.hardware.bluetooth.enable;
        upower = h.laptop.services.upower.enable;
        noReport = lib.filter (
          n:
          lib.elem n [
            "Wifi"
            "Bluetooth"
            "Battery"
          ]
        ) (lib.attrNames (h.quickshell h.shell).barItems);
        noReportBluetooth = h.shell.hardware.bluetooth.enable;
      };
      expected = {
        items = [
          "Battery"
          "Bluetooth"
          "Brightness"
          "Clock"
          "Network"
          "NiriWorkspaces"
          "PowerButton"
          "Volume"
          "WallpaperButton"
          "Wifi"
        ];
        menus = [
          "BluetoothMenu"
          "NetworkMenu"
          "PowerMenu"
          "WifiMenu"
        ];
        entries = [
          "bluetooth-menu"
          "network-menu"
          "power-menu"
          "wifi-menu"
        ];
        bluetooth = true;
        upower = true;
        noReport = [ ];
        noReportBluetooth = false;
      };
    };
  };
}
