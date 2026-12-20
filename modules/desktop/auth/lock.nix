# Lock screen, part of the `desktop` aspect: the `LockScreen` overlay, its
# PAM services (the reader's while fprintd is on), a "Lock" power action, the
# Mod+Alt+L bind and the lock before every sleep (the user unit
# `lock-before-sleep`). Idle locking is power/idle.nix.
{ self, lib, ... }:
{
  flake.modules.nixos.desktop =
    { config, pkgs, ... }:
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

      # The screen runs two conversations at once (see LockScreen.qml): the
      # stock service with the unix password only, and one with the reader only.
      security.pam.services.quickshell-lock.fprintAuth = false;
      security.pam.services.quickshell-lock-fingerprint = lib.mkIf config.services.fprintd.enable {
        text = ''
          auth    required ${config.services.fprintd.package}/lib/security/pam_fprintd.so
          account required ${pkgs.linux-pam}/lib/security/pam_permit.so
        '';
      };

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
