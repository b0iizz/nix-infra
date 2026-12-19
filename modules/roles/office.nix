# Documents and PDFs: LibreOffice, Evince as the PDF viewer, ocrmypdf. It
# imports `printing` (printing.nix) and `scanning` (scanning.nix), which also
# work alone on a machine that only needs the hardware.
#
#   roles = [ "office" ];
{ self, ... }:
{
  flake.modules.nixos.office =
    { pkgs, ... }:
    {
      imports = with self.modules.nixos; [
        printing
        scanning
      ];

      environment.systemPackages = with pkgs; [
        libreoffice-stable
        evince
        ocrmypdf
      ];

      xdg.mime.defaultApplications."application/pdf" = "org.gnome.Evince.desktop";
    };
}
