# Shutdown menu and shutdown launcher entries, part of the `desktop` aspect.
#
# The actions are `desktop.power.actions` (modules/desktop/options.nix): shut down,
# reboot and suspend are set here, hibernate once there is a resume device
# (`boot.resumeDevice`, which the disko layouts set for hibernation swap), and
# log out.
# Every action is a launcher entry, and the same list is the menu that
# `quickshell ipc call powermenu toggle` opens and the bar button and
# Ctrl+Alt+Delete toggle.
{ self, lib, ... }:
{
  flake.modules.nixos.desktop =
    { config, ... }:
    let
      # locked first, or the machine wakes up open
      sleepAfterLock = verb: [
        "sh"
        "-c"
        "${lib.escapeShellArgs (self.lib.quickshellIpc "lock" "lock")}; sleep 1; systemctl ${verb}"
      ];
      actions = lib.sort (a: b: a.order < b.order || (a.order == b.order && a.name < b.name)) (
        lib.attrValues config.desktop.power.actions
      );
    in
    {
      key = "modules/desktop/power/power.nix";

      desktop.power.actions = {
        poweroff = lib.mkDefault {
          name = "Shut down";
          exec = [
            "systemctl"
            "poweroff"
          ];
          order = 10;
          confirm = true;
        };
        reboot = lib.mkDefault {
          name = "Reboot";
          exec = [
            "systemctl"
            "reboot"
          ];
          order = 20;
          confirm = true;
        };
        suspend = lib.mkDefault {
          name = "Suspend";
          exec = sleepAfterLock "suspend";
          order = 30;
        };
      };

      # only where the kernel has an image to resume from, or it would not come back
      desktop.power.actions.hibernate = lib.mkIf (config.boot.resumeDevice != "") (
        lib.mkDefault {
          name = "Hibernate";
          exec = sleepAfterLock "hibernate";
          order = 35;
        }
      );

      # logind ends the session, but niri runs as a user unit outside it: stop it
      # first through the target it binds to, or the next niri login finds it
      # still running. That stops the shell's unit too, but not this command
      # (KillMode, modules/desktop/shell); niri-session ends the session
      # anyway. XDG_SESSION_ID is in the user manager's environment (niri-session).
      desktop.power.actions.logout = lib.mkDefault {
        name = "Log out";
        exec = [
          "sh"
          "-c"
          ''systemctl --user stop graphical-session.target; loginctl terminate-session "$XDG_SESSION_ID"''
        ];
        order = 40;
        confirm = true;
      };

      desktop.launcher.entries =
        lib.mapAttrs' (
          id: a: lib.nameValuePair "power-${id}" { inherit (a) name exec confirm; }
        ) config.desktop.power.actions
        # the menu itself, next to the actions it lists
        // {
          power-menu = {
            name = "Power menu";
            exec = self.lib.quickshellIpc "powermenu" "toggle";
          };
        };

      desktop.overlays.PowerMenu.qml = ./PowerMenu.qml;
      wrappers.niri.settings.binds."Ctrl+Alt+Delete" = self.lib.niriSpawn "Power menu" (
        self.lib.quickshellIpc "powermenu" "toggle"
      );
      desktop.data.powerActions = map (a: { inherit (a) name exec confirm; }) actions;

      desktop.bar.items.PowerButton = {
        position = "right";
        order = 1000;
        qml = ./PowerButton.qml;
      };
    };

  # Hibernate is offered where there is a resume device, and locks first
  perSystem.desktopTests.testHibernate =
    h:
    let
      withSwap = h.hostWith { boot.resumeDevice = "/dev/disk/by-label/swap"; } [ "desktop" ];
    in
    {
      expr = {
        noSwap = h.shell.desktop.power.actions ? hibernate;
        swap = withSwap.desktop.power.actions ? hibernate;
        exec = withSwap.desktop.power.actions.hibernate.exec;
        entry = (h.quickshell withSwap).launcherEntries ? power-hibernate;
        menu = map (a: a.name) (h.quickshell withSwap).data.powerActions;
      };
      expected = {
        noSwap = false;
        swap = true;
        exec = [
          "sh"
          "-c"
          "quickshell ipc call lock lock; sleep 1; systemctl hibernate"
        ];
        entry = true;
        menu = [
          "Lock"
          "Shut down"
          "Reboot"
          "Suspend"
          "Hibernate"
          "Log out"
        ];
      };
    };
}
