# Fingerprint login, per host (`roles = [ "fingerprint" ]`): turns fprintd on
# for a reader the facter report does not know. nixpkgs' facter module
# already turns it on for a supported USB reader, so the desktop's screens
# follow `services.fprintd.enable`, whoever set it: the lock screen gets its
# reader service (lock.nix), and polkit and the greeter ask for the password
# before the reader (polkit.nix, greeter.nix). The enrolled fingerprints
# survive the root wipe through `workstation` (roles/workstation.nix).
#
# Note that `services.fprintd` makes NixOS try the reader first in every PAM
# service that doesn't opt out (sudo, login, ...), it is a system-wide switch.
{ lib, ... }:
{
  flake.modules.nixos.fingerprint = {
    services.fprintd.enable = lib.mkDefault true;
  };
}
