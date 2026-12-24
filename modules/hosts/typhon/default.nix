# Game server and family share (i5-6500, 16 GB), once Ubuntu's "thebeast":
# AMP in a container (amp.nix) and the samba share (samba.nix), each adding its
# own module to `registry.hosts.typhon.modules`. This file keeps the facts.
#
# Typhon is the monster Zeus fought for the throne after the Titans, father of
# all monsters: the beast of the family.
#
# Disks: the NVMe is the root with the wiped-every-boot root, no LUKS (it has
# to boot without anyone there). The three 4 TB disks are an older RAID 5 made
# on Ubuntu, with no backup: disko must never know them. It is only assembled
# and mounted at /media/data, its old path, which AMP's instance paths name.
# Static address 192.168.178.11 on its own site's LAN, a separate network from
# atlas's that uses the same range, so from atlas's site deploy falls back to
# the hub. A spoke of the `hub` network (modules/hosts/phoebe) and an origin
# of the public proxy (amp.nix).
{ config, lib, ... }:
let
  raidUuid = "b26e94da:64e4d9d8:4c7a51ec:444e7108";
  raidFsUuid = "30d0204e-c9e4-4c96-8b8d-a3e0b8518fae";
  lan = "192.168.178.11";
in
{
  registry.hosts.typhon = {
    path = ./.;
    stateVersion = "26.11";
    roles = [ "disko-root-impermanence" ];
    # the LAN when home, else through the hub (modules/hosts/phoebe)
    deploy.targetHosts = [
      lan
      (lib.head config.wireguard.resolved.hub.members.typhon.addresses)
    ];
    provision.targetUser = "root";
    provision.targetHost = lan;

    modules = [
      (
        { config, ... }:
        {
          boot.loader.systemd-boot.enable = true;
          boot.loader.efi.canTouchEfiVariables = true;

          # matched by the MAC so the interface name does not matter
          networking.useDHCP = false;
          networking.useNetworkd = true;
          networking.nameservers = [ "192.168.178.1" ];
          systemd.network.enable = true;
          systemd.network.networks."10-lan" = {
            matchConfig.MACAddress = "30:5a:3a:0c:12:1e";
            address = [ "${lan}/24" ];
            gateway = [ "192.168.178.1" ];
          };

          # the NVMe by serial, never one of the RAID's disks
          disk-select.want.root.filter = d: d.serial == "87GS10ZSTNST";
          disko-layouts.swap.size = "16GiB";
          zramSwap.enable = true;

          # A provision commit wipes every disk disko knows: only the root.
          assertions = [
            {
              assertion =
                lib.attrNames config.disko.devices.disk == [ "root" ] && config.disko.devices.mdadm == { };
              message = "typhon: disko may only know the root disk; the RAID 5 has no backup";
            }
          ];

          # assembled by its UUID, mounted by the ext4's; nofail keeps ssh up
          # when the array does not come
          boot.swraid = {
            enable = true;
            mdadmConf = ''
              MAILADDR root
              ARRAY /dev/md0 metadata=1.2 UUID=${raidUuid}
            '';
          };
          fileSystems."/media/data" = {
            device = "/dev/disk/by-uuid/${raidFsUuid}";
            fsType = "ext4";
            options = [ "nofail" ];
          };
        }
      )
    ];
  };
}
