# Low battery warnings, part of the `desktop` aspect on hosts whose facter
# report says they have a battery: the `BatteryWarning` overlay sends a
# notification when the charge falls to `low` percent and an urgent one at
# `critical`, once each per discharge.
#
#   desktop.batteryWarning.low        percent
#   desktop.batteryWarning.critical   percent
{ self, lib, ... }:
{
  flake.modules.nixos.desktop =
    { config, pkgs, ... }:
    let
      cfg = config.desktop.batteryWarning;
      # absent on the hosts of the desktop-roles check, which have no registry
      report = (config.host-context or { }).facter.report or null;
      percent =
        default:
        lib.mkOption {
          type = lib.types.ints.between 1 100;
          inherit default;
        };
    in
    {
      key = "modules/desktop/power/battery.nix";

      options.desktop.batteryWarning = {
        low = percent 20;
        critical = percent 10;
      };

      config = lib.mkIf (self.lib.facter.hasBattery report) {
        desktop.overlays.BatteryWarning.qml = ./BatteryWarning.qml;
        desktop.data.batteryWarning = { inherit (cfg) low critical; };

        # the warnings are notifications, and the charge comes from upower
        environment.systemPackages = [ pkgs.libnotify ];
        services.upower.enable = lib.mkDefault true;
      };
    };

  # the warnings follow the facter report
  perSystem.desktopTests.testBatteryWarning =
    h:
    let
      libnotify =
        c: lib.length (lib.filter (p: p.pname or "" == "libnotify") c.environment.systemPackages);
    in
    {
      expr = {
        shell = lib.elem "BatteryWarning" (h.overlays h.shell);
        laptop = lib.elem "BatteryWarning" (h.overlays h.laptop);
        libnotify = libnotify h.shell;
        libnotifyLaptop = libnotify h.laptop;
      };
      expected = {
        shell = false;
        laptop = true;
        libnotify = 0;
        libnotifyLaptop = 1;
      };
    };
}
