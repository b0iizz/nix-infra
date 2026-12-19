# Framework 13 laptop (13th gen Intel). Everything a desktop needs is in the
# roles; what is left here belongs to this machine or this person.
#
# Prometheus stole fire from the gods and gave it to people; this laptop was
# the first machine to give its owner NixOS.
{ lib, withInputs, ... }:
withInputs
  {
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  }
  (
    {
      config,
      inputs,
      self,
      ...
    }:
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
          "quickshell"
          "removable-media"
          "greeter"
          "niri"
          "hyprland"
          "sway"
          "librewolf"
          "alacritty"
          "office"
          "gaming"
          "bitwarden"
          "zotero"
          "uni-augsburg-share"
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

              uni-augsburg.share.user = "joni";

              hardware.fw-fanctrl.enable = true;
              services.hardware.bolt.enable = true;
              # the authorised Thunderbolt devices
              persist.directories = [ "/var/lib/boltd" ];
              # PlatformIO toolchains and platforms (large downloads)
              persist.home.directories = [ ".platformio" ];
              # Seeed XIAO nRF54LM20A: its onboard CMSIS-DAP probe (flashing)
              # and serial port go to dialout, which joni is in. PlatformIO's
              # own udev rules only know other Seeed boards. Not TAG+="uaccess":
              # extraRules land in 99-local.rules, after 73-seat-late applies it.
              # ModemManager would probe the serial port and garble the first lines.
              services.udev.extraRules = ''
                ATTRS{idVendor}=="2886", ATTRS{idProduct}=="0068", GROUP="dialout", MODE="0660", ENV{ID_MM_DEVICE_IGNORE}="1"
              '';

              programs.git.config.user = {
                name = "Jonathan Grebe";
                email = "joni.grebe@gmail.com";
              };

              environment.systemPackages = [ pkgs.wget ];
            }
          )
          (
            { pkgs, ... }:
            {
              # niri until the Hyprland setup is finished
              desktop.sessions.niri.order = 5;
              # 188/120, a logical 1440x960: Hyprland refuses scales that leave
              # 2256x1504 fractional (1.5 would) and warns at every start.
              # Unset, Hyprland and sway guess larger.
              desktop.outputs.eDP-1.scale = 1.566667;

              # the printer and the scanner at home (epkowa is unfree)
              services.printing.drivers = with pkgs; [
                epson-escpr2
                epson-escpr
              ];
              hardware.sane.extraBackends = [ pkgs.epkowa ];
              nixpkgs.config.allowUnfree = true;

              environment.systemPackages = [
                self.packages.${pkgs.stdenv.hostPlatform.system}.spotify-player
              ]
              ++ (with pkgs; [
                eduvpn-client
                gnome-network-displays
              ]);
            }
          )
          (
            { config, ... }:
            {
              # joni's key for copyparty's SFTP on atlas, which cannot check
              # FIDO2 keys: sftp -P 3922 -i ~/.ssh/id_ed25519_nas joni@10.10.0.55:/video
              # Made by `agenix generate`, which writes the public half next to
              # the secret; modules/hosts/atlas authorizes it.
              age.secrets.copyparty-sftp-joni = {
                path = "${config.users.users.joni.home}/.ssh/id_ed25519_nas";
                owner = "joni";
                mode = "0400";
                generator.script =
                  {
                    lib,
                    pkgs,
                    file,
                    name,
                    ...
                  }:
                  ''
                    dir=$(mktemp -d)
                    trap 'rm -rf "$dir"' EXIT
                    ${pkgs.openssh}/bin/ssh-keygen -q -t ed25519 -N "" -C ${lib.escapeShellArg name} -f "$dir/key"
                    cp "$dir/key.pub" ${lib.escapeShellArg "${lib.removeSuffix ".age" file}.pub"}
                    cat "$dir/key"
                  '';
              };
            }
          )
          (
            let
              hub = lib.head config.wireguard.resolved.hub.members.atlas.addresses;
            in
            {
              config,
              lib,
              pkgs,
              ...
            }:
            let
              # every volume atlas's copyparty gives joni to read, and joni's
              # home there, as ~/nas/<name> (/video -> ~/nas/video)
              atlas = self.nixosConfigurations.atlas.config.copyparty;
              family = lib.optionals (atlas.groups ? family) atlas.groups.family;
              reads =
                perm:
                lib.hasInfix "r" perm.name
                && (
                  perm.value == "*"
                  || lib.elem "joni" (lib.toList perm.value)
                  || (lib.elem "@family" (lib.toList perm.value) && lib.elem "joni" family)
                  || lib.elem "@acct" (lib.toList perm.value)
                );
              urls =
                lib.attrNames (
                  lib.filterAttrs (url: v: url != "/" && lib.any reads (lib.attrsToList v.access)) atlas.volumes
                )
                ++ lib.optional (atlas.homes != null) "/home/joni";
              nameOf = url: if url == "/home/joni" then "home" else lib.removePrefix "/" url;
              user = config.users.users.joni;
              dir = "${user.home}/nas";
              knownHosts = pkgs.writeText "atlas-sftp-known_hosts" "[${hub}]:3922 ${lib.fileContents ./atlas-sftp-host.pub}\n";
            in
            {
              # SFTP over the hub tunnel with joni's plain key (above), one mount
              # per volume: only admin may list `/`. Mounted at the first access;
              # off the tunnel the access fails after a few seconds.
              fileSystems = lib.listToAttrs (
                map (
                  url:
                  lib.nameValuePair "${dir}/${nameOf url}" {
                    device = "joni@${hub}:${url}";
                    fsType = "fuse.sshfs";
                    options = [
                      "noauto"
                      "x-systemd.automount"
                      "x-systemd.idle-timeout=600"
                      "x-systemd.mount-timeout=30"
                      "_netdev"
                      "allow_other"
                      "uid=${toString user.uid}"
                      "gid=${toString config.users.groups.${user.group}.gid}"
                      "port=3922"
                      "IdentityFile=${config.age.secrets.copyparty-sftp-joni.path}"
                      "reconnect"
                      "ServerAliveInterval=15"
                      # atlas's SFTP host key, copied from it through the hub
                      # (copyparty keeps it in /var/lib/copyparty, RSA only);
                      # check: ssh-keygen -lf the ssh_host_rsa_key there
                      "StrictHostKeyChecking=yes"
                      "UserKnownHostsFile=${knownHosts}"
                    ];
                  }
                ) urls
              );
              environment.systemPackages = [ pkgs.sshfs ];
              systemd.tmpfiles.rules = [ "d ${dir} 0755 joni ${user.group} -" ];
            }
          )
        ];
      };

      # the key to the other hosts lives on the machine it is used from
      registry.users.joni.keyHosts = [ "prometheus" ];
    }
  )
