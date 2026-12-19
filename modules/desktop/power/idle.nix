# Idle daemon, part of the `desktop` aspect: the `Idle` overlay dims the
# screen, locks it and suspends the machine after the screen has been idle
# for the given seconds. Programs that inhibit idling (a video player) hold
# all of it back. Every step is on by default; `null` leaves it out.
#
#   desktop.idle.dim       seconds until the screen is dimmed (brightness comes
#                          back on the first input)
#   desktop.idle.lock      seconds until the lock screen
#   desktop.idle.suspend   seconds until suspend, only while on battery (locked
#                          first, as in the "Suspend" power action)
{ self, lib, ... }:
{
  flake.modules.nixos.desktop =
    { config, ... }:
    let
      cfg = config.desktop.idle;
      seconds =
        default:
        lib.mkOption {
          type = lib.types.nullOr lib.types.ints.positive;
          inherit default;
        };
    in
    {
      key = "modules/desktop/power/idle.nix";

      options.desktop.idle = {
        dim = seconds 240;
        lock = seconds 300;
        suspend = seconds 900;
      };

      config = {
        desktop.overlays.Idle.qml = ./Idle.qml;
        desktop.data.idle = {
          inherit (cfg) dim lock suspend;
          lockCommand = self.lib.quickshellIpc "lock" "lock";
          suspendCommand = config.desktop.power.actions.suspend.exec or null;
        };

        # tells the daemon whether the machine is on battery
        services.upower.enable = lib.mkIf (cfg.suspend != null) (lib.mkDefault true);
      };
    };

  # the idle daemon is always on
  perSystem.desktopTests.testIdle = h: {
    expr = {
      overlay = lib.elem "Idle" (h.overlays h.shell);
      data = (h.quickshell h.shell).data.idle;
    };
    expected = {
      overlay = true;
      data = {
        dim = 240;
        lock = 300;
        suspend = 900;
        lockCommand = [
          "quickshell"
          "ipc"
          "call"
          "lock"
          "lock"
        ];
        suspendCommand = [
          "sh"
          "-c"
          "quickshell ipc call lock lock; sleep 1; systemctl suspend"
        ];
      };
    };
  };
}
