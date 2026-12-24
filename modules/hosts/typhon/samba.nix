# The family share on typhon: \\Beastie\public, the RAID's
# /media/data/samba/public, as on Ubuntu before (where a samba container served
# it). Beastie, the old name, so clients find it where they did; wsdd makes it
# show up in Windows' network view.
#
# The admins log in (`registry.users.<name>.admin`): the files belong to uid
# 1000, the first admin. Samba keeps its own passwords: `samba-passwords` sets
# each admin's from the generated secret `samba-<id>` (`agenix generate`,
# `<id>` from `registry.secretIds`) at every boot, as the wiped root forgets
# them. Read one with `agenix edit` on secrets/generated/samba-<id>.age.
#
# Added to registry.hosts.typhon.modules.
{ config, lib, ... }:
let
  admins = lib.attrNames (lib.filterAttrs (_: u: u.admin) config.registry.users);
  secretOf = name: "samba-${config.registry.secretIds.${name} or name}";
in
{
  registry.hosts.typhon.modules = [
    (
      { config, ... }:
      {
        services.samba = {
          enable = true;
          openFirewall = true;
          settings = {
            global."netbios name" = "Beastie";
            public = {
              path = "/media/data/samba/public";
              comment = "Public";
              browseable = "yes";
              "read only" = "no";
              "guest ok" = "no";
              "valid users" = lib.concatStringsSep " " admins;
            };
          };
        };
        services.samba-wsdd = {
          enable = true;
          openFirewall = true;
          hostname = "Beastie";
        };

        age.secrets = lib.genAttrs (map secretOf admins) (_: {
          generator = {
            script = { pkgs, ... }: "${pkgs.pwgen}/bin/pwgen -sy 16 1";
            tags = [ "password" ];
          };
        });

        systemd.services.samba-passwords = {
          before = [ "samba-smbd.service" ];
          requiredBy = [ "samba-smbd.service" ];
          after = [ "systemd-tmpfiles-setup.service" ];
          # the ciphertexts' hashes, not their paths, which change with every commit
          restartTriggers = map (
            name:
            let
              file = config.age.secrets.${secretOf name}.rekeyFile;
            in
            if builtins.pathExists file then builtins.hashFile "sha256" file else ""
          ) admins;
          script = lib.concatMapStrings (name: ''
            pw=$(< ${config.age.secrets.${secretOf name}.path})
            printf '%s\n%s\n' "$pw" "$pw" | ${config.services.samba.package}/bin/smbpasswd -s -a ${name}
          '') admins;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
        };
      }
    )
  ];
}
