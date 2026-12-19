# Fingerprint login, opt-in per host (`roles = [ "fingerprint" ]`): fprintd,
# the enrolled fingerprints kept across the root wipe, and the PAM services
# of the lock screen, polkit and the greeter. The screens of the `desktop`
# aspect offer the reader when `services.fprintd.enable` is on.
#
# Note that `services.fprintd` makes NixOS try the reader first in every PAM
# service that doesn't opt out (sudo, login, ...), it is a system-wide switch.
#
# Polkit's helper and greetd run a single PAM conversation, and with the
# reader first (NixOS' default) the password prompt would only show up after
# the reader gave up. With the password first, an empty answer (Enter) falls
# through to the reader.
{ self, lib, ... }:
{
  flake.modules.nixos.fingerprint =
    { config, pkgs, ... }:
    let
      pam = config.security.pam.services;
    in
    {
      imports = [ self.modules.nixos.persist ];

      services.fprintd.enable = true;
      persist.directories = [ "/var/lib/fprint" ];

      security.pam.services = lib.mkMerge [
        {
          # the lock screen's second conversation, the reader only (LockScreen.qml)
          quickshell-lock-fingerprint.text = ''
            auth    required ${config.services.fprintd.package}/lib/security/pam_fprintd.so
            account required ${pkgs.linux-pam}/lib/security/pam_permit.so
          '';
          polkit-1.rules.auth.fprintd.order = pam.polkit-1.rules.auth.unix.order + 10;
        }
        # the greeter's own substack (modules/wrappers/quickshell/greeter.nix);
        # without the greeter it would be a stray service
        (lib.mkIf config.services.greetd.enable {
          quickshell-greeter-auth.rules.auth.fprintd.order =
            pam.quickshell-greeter-auth.rules.auth.unix.order + 10;
        })
      ];
    };
}
