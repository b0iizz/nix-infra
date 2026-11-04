# Zotero, and its Connector in the host's LibreWolf and Firefox (see
# `browser-extensions` in modules/wrappers/firefox/default.nix). The Connector
# saves pages to the running Zotero over localhost:23119, so it needs no native
# messaging host.
#
# BibTeX: Zotero imports and exports .bib files itself (File > Import,
# right-click > Export Items). For keys that stay stable and a .bib file that
# follows the library, install Better BibTeX once from Tools > Plugins >
# Install Plugin From File, with the .xpi from
# https://github.com/retorquere/zotero-better-bibtex/releases; it then lives
# in the kept profile and updates itself. nixpkgs does not package it, and
# Zotero has no declarative plugin directory.
#
# Zotero ships its own Firefox engine, which nixpkgs marks insecure (end-of-life);
# the role permits that one package, see the ponytail note below.
#
# The library (~/Zotero, with the attachments) and the profile (~/.zotero,
# with the plugins and settings) are kept across reboots.
#
#   roles = [ "workstation" "librewolf" "zotero" ];
{ self, ... }:
{
  flake.modules.nixos.zotero =
    { pkgs, ... }:
    {
      imports = with self.modules.nixos; [
        persist
        browser-extensions
      ];

      # in the browsers of the host (`librewolf`, `firefox` roles)
      # not on addons.mozilla.org: Zotero hosts the signed xpi, this redirects to the latest
      browser.extensions."zotero@chnm.gmu.edu" =
        "https://www.zotero.org/download/connector/dl?browser=firefox";

      # ponytail: Zotero 10.0.4 embeds Firefox ESR 140, end-of-life since 2026-10-13, so it
      # renders snapshots with an unpatched engine. Drop this once nixpkgs ships a Zotero on ESR 153.
      nixpkgs.config.permittedInsecurePackages = [ "firefox-esr-140-bin-unwrapped-140.17.0esr" ];

      environment.systemPackages = [ pkgs.zotero ];

      persist.home.directories = [
        "Zotero"
        ".zotero"
      ];
    };
}
