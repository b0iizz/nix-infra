# Fingerprint login, per host (`roles = [ "fingerprint" ]`): turns fprintd on
# for a reader the facter report does not know. nixpkgs' facter module
# already turns it on for a supported USB reader, so the desktop's screens
# follow `services.fprintd.enable`, whoever set it: the lock screen gets its
# reader service (lock.nix), and polkit and the greeter ask for the password
# before the reader (polkit.nix, modules/desktop/greeter). The enrolled fingerprints
# survive the root wipe through `workstation` (roles/workstation.nix).
#
# Note that `services.fprintd` makes NixOS try the reader first in every PAM
# service that doesn't opt out (sudo, login, ...), it is a system-wide switch.
{ lib, ... }:
{
  flake.modules.nixos.fingerprint = {
    services.fprintd.enable = lib.mkDefault true;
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
          greetdUsesIt =
            h.full.security.pam.services.greetd.rules.auth.login.modulePath == "quickshell-greeter-auth";
          # the lock screen's password service must not wait for the reader
          lockPasswordOnly = !(h.pam h.full "quickshell-lock").fprintAuth;
          lockReader = lib.hasInfix "pam_fprintd" (h.pam h.full "quickshell-lock-fingerprint").text;
          # without the greeter there is no greeter service
          noGreeter = withReader.security.pam.services ? quickshell-greeter-auth;
        };
        expected = {
          daemon = true;
          shell = true;
          polkit = true;
          greetd = true;
          greetdUsesIt = true;
          lockPasswordOnly = true;
          lockReader = true;
          noGreeter = false;
        };
      };
    testNoReader = h: {
      expr = {
        daemon = h.withGreeter.services.fprintd.enable;
        shell = (h.quickshell h.withGreeter).data.fingerprint;
        lockReaderService = h.withGreeter.security.pam.services ? quickshell-lock-fingerprint;
      };
      expected = {
        daemon = false;
        shell = false;
        lockReaderService = false;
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
