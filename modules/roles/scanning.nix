# SANE with Simple Scan. Imported by `office` (office.nix), or alone with
# `roles = [ "scanning" ]`. The backend of a particular scanner belongs to
# the host:
#
#   hardware.sane.extraBackends = [ pkgs.epkowa ];
{
  flake.modules.nixos.scanning =
    { pkgs, ... }:
    {
      hardware.sane.enable = true;
      environment.systemPackages = [ pkgs.simple-scan ];
    };
}
