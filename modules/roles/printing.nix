# CUPS, with Avahi to find network printers. Imported by `office`
# (office.nix), or alone with `roles = [ "printing" ]`. The drivers of a
# particular printer belong to the host:
#
#   services.printing.drivers = [ pkgs.epson-escpr2 ];
#
# On a host with `disko-root-impermanence` it keeps the printer setup.
{ self, ... }:
{
  flake.modules.nixos.printing = {
    imports = [ self.modules.nixos.persist ];

    services.printing.enable = true;
    # finds network printers
    services.avahi = {
      enable = true;
      nssmdns4 = true;
      openFirewall = true;
    };

    persist.directories = [ "/var/lib/cups" ];
  };
}
