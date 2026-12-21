# The fingerprint reader: the `fingerprint` role and every PAM change the
# screens need for it, with their tests.
#
# The role (`roles = [ "fingerprint" ]`) turns fprintd on for a reader the
# facter report does not know; nixpkgs' facter module already turns it on for a
# supported USB reader. Everything else here, part of the `desktop` aspect,
# follows `services.fprintd.enable`, whoever set it. The enrolled fingerprints
# survive the root wipe through `workstation` (roles/workstation.nix).
#
# `services.fprintd` makes NixOS try the reader first in every PAM service that
# doesn't opt out (sudo, login, ...): it is a system-wide switch. The screens
# opt out, since a reader first hides the password prompt until it gives up:
#
#   lock screen    two conversations at once (LockScreen.qml): the stock
#                  service with the password only, and one with the reader only
#   login screen   greetd runs one conversation: password first, an empty
#                  answer falls through to the reader in short scans, and the
#                  greeter gives that answer itself while nothing is typed
#                  (Greeter.qml)
#   polkit         one conversation, password first; Enter moves on to the
#                  reader, since the agent cannot restart a conversation
{ lib, ... }:
{
  flake.modules.nixos.fingerprint = {
    services.fprintd.enable = lib.mkDefault true;
  };

  flake.modules.nixos.desktop =
    { config, pkgs, ... }:
    let
      pam = config.security.pam.services;
      # the reader after the password, in a service with the default rules
      readerAfterPassword = name: { rules.auth.fprintd.order = pam.${name}.rules.auth.unix.order + 10; };
    in
    {
      key = "modules/desktop/auth/fingerprint.nix";

      security.pam.services = lib.mkMerge [
        {
          quickshell-lock.fprintAuth = false;
          quickshell-lock-fingerprint = lib.mkIf config.services.fprintd.enable {
            text = ''
              auth    required ${config.services.fprintd.package}/lib/security/pam_fprintd.so
              account required ${pkgs.linux-pam}/lib/security/pam_permit.so
            '';
          };
          polkit-1 = readerAfterPassword "polkit-1";
        }
        # greetd's stack is `auth substack login`, with the reader first: swap
        # the substack for one of our own. `login`, the console's, stays as it is.
        (lib.mkIf config.services.greetd.enable {
          quickshell-greeter-auth = lib.mkMerge [
            (readerAfterPassword "quickshell-greeter-auth")
            {
              # greetd reads nothing while the reader waits, so a password typed
              # meanwhile waits for the scan to end: keep scans short (Greeter.qml)
              rules.auth.fprintd.args = [ "timeout=5" ];
              # unlock the keyring with the login password, as `login` does
              # ponytail: a fingerprint login gives no password, so the keyring stays locked until it asks
              enableGnomeKeyring = config.services.gnome.gnome-keyring.enable;
            }
          ];
          greetd.rules.auth.login.modulePath = lib.mkForce "quickshell-greeter-auth";
        })
      ];

      # ponytail: fprintd stays stuck (every scan fails at once) when a sleep cuts
      # into a scan, and the lock screen runs one whenever the machine sleeps.
      # Stopped after every sleep, D-Bus starts it afresh on the next scan. Drop
      # once fprintd recovers by itself.
      powerManagement.resumeCommands = lib.mkIf config.services.fprintd.enable "${config.systemd.package}/bin/systemctl --no-block stop fprintd.service";
    };

  perSystem.desktopTests = {
    testFingerprint =
      h:
      let
        withReader = h.host [
          "desktop"
          "fingerprint"
        ];
      in
      {
        expr = {
          daemon = h.full.services.fprintd.enable;
          shell = (h.quickshell h.full).data.fingerprint;
          polkit = h.passwordFirst h.full "polkit-1";
          greetd = h.passwordFirst h.full "quickshell-greeter-auth";
          greetdShortScans = lib.hasInfix "pam_fprintd.so timeout=5" (h.pam h.full "quickshell-greeter-auth")
          .text;
          greetdUsesIt =
            h.full.security.pam.services.greetd.rules.auth.login.modulePath == "quickshell-greeter-auth";
          # the lock screen's password service must not wait for the reader
          lockPasswordOnly = !(h.pam h.full "quickshell-lock").fprintAuth;
          lockReader = lib.hasInfix "pam_fprintd" (h.pam h.full "quickshell-lock-fingerprint").text;
          # without the greeter there is no greeter service
          noGreeter = withReader.security.pam.services ? quickshell-greeter-auth;
          freshAfterSleep = lib.hasInfix "stop fprintd" h.full.powerManagement.resumeCommands;
        };
        expected = {
          daemon = true;
          shell = true;
          polkit = true;
          greetd = true;
          greetdShortScans = true;
          greetdUsesIt = true;
          lockPasswordOnly = true;
          lockReader = true;
          noGreeter = false;
          freshAfterSleep = true;
        };
      };
    testNoReader = h: {
      expr = {
        daemon = h.withGreeter.services.fprintd.enable;
        shell = (h.quickshell h.withGreeter).data.fingerprint;
        lockReaderService = h.withGreeter.security.pam.services ? quickshell-lock-fingerprint;
        freshAfterSleep = lib.hasInfix "fprintd" h.withGreeter.powerManagement.resumeCommands;
      };
      expected = {
        daemon = false;
        shell = false;
        lockReaderService = false;
        freshAfterSleep = false;
      };
    };
    # fprintd turned on without the aspect, as nixpkgs' facter module does
    # for a known reader: the screens still get their PAM services
    testReaderWithoutAspect =
      h:
      let
        c = h.hostWith { services.fprintd.enable = true; } [
          "desktop"
          "greeter"
        ];
      in
      {
        expr = {
          lockReader = c.security.pam.services ? quickshell-lock-fingerprint;
          polkit = h.passwordFirst c "polkit-1";
          greetd = h.passwordFirst c "quickshell-greeter-auth";
        };
        expected = {
          lockReader = true;
          polkit = true;
          greetd = true;
        };
      };
  };
}
