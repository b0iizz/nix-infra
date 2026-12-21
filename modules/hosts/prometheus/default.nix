# Framework 13 laptop (13th gen Intel). Everything a desktop needs is in the
# roles; what is left here belongs to this machine or this person.
#
# Prometheus stole fire from the gods and gave it to people; this laptop was
# the first machine to give its owner NixOS.
#
# atlas's NAS mounted under ~/nas is modules/nas-sftp. The person's own
# settings (account, git identity, university) are in nix-private
# (modules/private.nix).
{ withInputs, ... }:
withInputs
  {
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  }
  (
    { inputs, self, ... }:
    {
      registry.hosts.prometheus = {
        path = ./.;
        stateVersion = "26.11";

        # installed from itself, booted from the installer stick
        provision.method = "local";

        roles = [
          "disko-root-impermanence"
          "workstation"
          "laptop"
          "programming"
          "desktop"
          "greeter"
          "drives"
          "fingerprint"
          "librewolf"
          "alacritty"
          "office"
          "gaming"
          "bitwarden"
          "zotero"
        ];

        modules = [
          (
            { config, pkgs, ... }:
            {
              imports = [ inputs.nixos-hardware.nixosModules.framework-13th-gen-intel ];

              # nixpkgs signs modules with kmodigest now and the module
              # aggregator needs each module's .ko.cer, but the kmod package
              # installs only the .ko. Same as nixos-hardware's kmod.nix, plus the .cer.
              # ponytail: drop this once nixpkgs' framework-laptop-kmod installs the .cer.
              hardware.framework.enableKmod = false;
              boot.extraModulePackages = [
                (config.boot.kernelPackages.framework-laptop-kmod.overrideAttrs {
                  installPhase = null;
                  installTargets = [ "modules_install" ];
                  installFlags = [
                    "INSTALL_MOD_PATH=${placeholder "out"}"
                    "DEPMOD=true"
                  ];
                })
              ];
              boot.kernelModules = [
                "cros_ec"
                "cros_ec_lpcs"
              ];

              # hibernation image as big as the RAM, plus 32 GiB of ordinary swap
              disko-layouts.swap.hibernation = true;
              disko-layouts.swap.size = "32GiB";
              # a laptop gets lost: the disk is encrypted, swap and the
              # hibernation image with it
              disko-layouts.luks.enable = true;
              # opened with the FIDO2 token (enrolled by `provision commit
              # --local`); the recovery keys it prints are the way in without it
              disko-layouts.luks.fido2 = true;

              hardware.fw-fanctrl.enable = true;
              services.hardware.bolt.enable = true;
              # the authorised Thunderbolt devices
              persist.directories = [ "/var/lib/boltd" ];
              # PlatformIO toolchains and platforms (large downloads)
              persist.home.directories = [ ".platformio" ];
              # Seeed XIAO nRF54LM20A: its onboard CMSIS-DAP probe (flashing)
              # and serial port go to dialout, which the accounts are in. PlatformIO's
              # own udev rules only know other Seeed boards. Not TAG+="uaccess":
              # extraRules land in 99-local.rules, after 73-seat-late applies it.
              # ModemManager would probe the serial port and garble the first lines.
              services.udev.extraRules = ''
                ATTRS{idVendor}=="2886", ATTRS{idProduct}=="0068", GROUP="dialout", MODE="0660", ENV{ID_MM_DEVICE_IGNORE}="1"
              '';

              environment.systemPackages = [ pkgs.wget ];
            }
          )
          (
            { pkgs, ... }:
            {
              imports = [ self.wrappers.spotify-player.install ];

              # 188/120, a logical 1440x960: 2256x1504 divides into it
              # exactly, which 1.5 would not
              wrappers.niri.settings.outputs.eDP-1.scale = 1.566667;

              # the printer and the scanner at home (epkowa is unfree)
              services.printing.drivers = with pkgs; [
                epson-escpr2
                epson-escpr
              ];
              hardware.sane.extraBackends = [ pkgs.epkowa ];
              nixpkgs.config.allowUnfree = true;

              wrappers.spotify-player.enable = true;

              environment.systemPackages = with pkgs; [
                eduvpn-client
                gnome-network-displays
                orca-slicer
              ];
              # OrcaSlicer's printer, filament and process profiles
              persist.home.directories = [ ".config/OrcaSlicer" ];
              # Bambu Lab printers announce themselves to OrcaSlicer by SSDP
              # broadcasts, which the firewall drops as unsolicited
              networking.firewall.allowedUDPPorts = [
                1990
                2021
              ];
            }
          )
        ];
      };
    }
  )
