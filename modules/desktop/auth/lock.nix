# Lock screen, part of the `desktop` aspect: the `LockScreen` overlay, a
# "Lock" power action, the Mod+Alt+L bind and the lock before every sleep (the
# user unit `lock-before-sleep`). Its PAM services are fingerprint.nix, idle
# locking is power/idle.nix.
{ self, lib, ... }:
{
  flake.modules.nixos.desktop =
    { pkgs, ... }:
    let
      lock = self.lib.quickshellIpc "lock" "lock";
      # Every sleep locks first, also the lid's, which logind starts without
      # asking the shell: swayidle holds it back until the command is done,
      # and the lock screen needs a moment to show up. After the sleep the
      # lock screen starts the fingerprint reader afresh (LockScreen.qml).
      lockBeforeSleep = pkgs.writeShellApplication {
        name = "lock-before-sleep";
        text = lib.concatStringsSep " " [
          "exec ${lib.getExe pkgs.swayidle} -w"
          "before-sleep ${lib.escapeShellArg "${lib.escapeShellArgs lock}; sleep 1"}"
          "after-resume ${lib.escapeShellArg (lib.escapeShellArgs (self.lib.quickshellIpc "lock" "resume"))}"
        ];
      };
    in
    {
      key = "modules/desktop/auth/lock.nix";

      desktop.overlays.LockScreen.qml = ./LockScreen.qml;

      wrappers.niri.settings.binds."Mod+Alt+L" = self.lib.niriSpawn "Lock" lock;

      systemd.user.services.lock-before-sleep = self.lib.sessionService (lib.getExe lockBeforeSleep);

      desktop.power.actions.lock = lib.mkDefault {
        name = "Lock";
        exec = lock;
        order = 5;
      };
    };
}
