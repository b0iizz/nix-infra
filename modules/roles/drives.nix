# External drives, opt-in per host (`roles = [ "drives" ]`), brings the
# `desktop` aspect: udisks2 for the mounting and udiskie, started with the
# session, to mount them the moment they are plugged in (under
# /run/media/<user>/<label>) and say so in a notification.
#
# The shell gets a `Drives` bar item, which shows up while an external drive
# is connected, and a menu (a click on the item, or "Drives" in the launcher)
# to mount, unmount and eject them. Their QML is in modules/desktop/drives/.
#
# External means what the kernel reports as hotplug (USB sticks and disks, SD
# card readers). Encrypted drives are not offered by the menu; udiskie unlocks
# them only with a password prompt of its own, which is not set up here.
{ self, ... }:
{
  flake.modules.nixos.drives =
    { lib, pkgs, ... }:
    {
      imports = [ self.modules.nixos.desktop ];

      services.udisks2.enable = true;

      # the compositors start `desktop.startup` with the session
      desktop.startup = [ "${lib.getExe pkgs.udiskie} --automount --notify --no-tray" ];

      desktop.bar.items.Drives = {
        position = "right";
        order = 350;
        qml = ../desktop/drives/Drives.qml;
      };
      desktop.overlays.DrivesMenu.qml = ../desktop/drives/DrivesMenu.qml;
      desktop.components.DriveList.qml = ../desktop/drives/DriveList.qml;

      desktop.launcher.entries.drives-menu = {
        name = "Drives";
        exec = self.lib.quickshellIpc "drivesmenu" "toggle";
      };
    };
}
