# External drives, opt-in per host (`roles = [ "drives" ]`), brings the
# `desktop` aspect: udisks2 for the mounting and udiskie, started with the
# session, to mount them the moment they are plugged in (under
# /run/media/<user>/<label>) and say so in a notification.
#
# The shell gets a `Drives` bar item, which shows up while an external drive
# is connected, and a menu (a click on the item, or "Drives" in the launcher)
# to mount, unmount and eject them. Their QML is beside this file.
#
# External means what the kernel reports as hotplug (USB sticks and disks, SD
# card readers). Encrypted drives are not offered by the menu; udiskie unlocks
# them only with a password prompt of its own, which is not set up here.
{ self, lib, ... }:
{
  flake.modules.nixos.drives =
    { pkgs, ... }:
    {
      imports = [ self.modules.nixos.desktop ];

      services.udisks2.enable = true;

      systemd.user.services.udiskie = self.lib.sessionService "${lib.getExe pkgs.udiskie} --automount --notify --no-tray";

      desktop.bar.items.Drives = {
        position = "right";
        order = 350;
        qml = ./Drives.qml;
      };
      desktop.overlays.DrivesMenu.qml = ./DrivesMenu.qml;
      desktop.components.DriveList.qml = ./DriveList.qml;

      desktop.launcher.entries.drives-menu = {
        name = "Drives";
        exec = self.lib.quickshellIpc "drivesmenu" "toggle";
      };
    };

  # the item, its menu and the launcher entry reach the shell, and udiskie is
  # started with the session (the tree: modules/desktop/shell/check.nix)
  perSystem.desktopTests.testDrives = h: {
    expr = {
      item = (h.quickshell h.withDrives).barItems ? Drives;
      overlay = (h.quickshell h.withDrives).overlays ? DrivesMenu;
      entry = (h.quickshell h.withDrives).launcherEntries ? drives-menu;
      udiskie = lib.hasInfix "udiskie" (h.execStart h.withDrives "udiskie");
      udisks = h.withDrives.services.udisks2.enable;
    };
    expected = {
      item = true;
      overlay = true;
      entry = true;
      udiskie = true;
      udisks = true;
    };
  };
}
