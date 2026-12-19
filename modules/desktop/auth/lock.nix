# Lock screen, part of the `desktop` aspect: the `LockScreen` overlay, its
# password PAM service, a "Lock" power action and the lock before every sleep.
# Idle locking and a key bind are not part of it. The reader's PAM service is
# in fingerprint.nix.
{ self, lib, ... }:
{
  flake.modules.nixos.desktop =
    { config, pkgs, ... }:
    let
      # Every sleep locks first, also the lid's, which logind starts without
      # asking the shell: swayidle holds it back until the command is done,
      # and the lock screen needs a moment to show up.
      lockBeforeSleep = pkgs.writeShellApplication {
        name = "lock-before-sleep";
        text = "exec ${lib.getExe pkgs.swayidle} -w before-sleep ${lib.escapeShellArg "${lib.escapeShellArgs config.desktop.lock.command}; sleep 1"}";
      };
    in
    {
      key = "modules/desktop/auth/lock.nix";

      # The screen runs two conversations at once (see LockScreen.qml): the
      # stock service with the unix password only, and one with the reader only.
      security.pam.services.quickshell-lock.fprintAuth = false;

      desktop.overlays.LockScreen.qml = ./LockScreen.qml;

      desktop.lock.command = lib.mkDefault (self.lib.quickshellIpc "lock" "lock");

      desktop.startup = [ (lib.getExe lockBeforeSleep) ];

      desktop.power.actions.lock = lib.mkDefault {
        name = "Lock";
        exec = config.desktop.lock.command;
        order = 5;
      };
    };
}
