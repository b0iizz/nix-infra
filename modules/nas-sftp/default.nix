# atlas's copyparty volumes mounted on prometheus as ~/nas/<name>, over
# copyparty's SFTP through the hub tunnel (modules/hosts/phoebe), with a plain
# key of `nas-sftp.user`'s (copyparty cannot check FIDO2 keys). That person is
# a user on prometheus and an account of atlas's copyparty, both of the same
# name, set in nix-private:
#
#   sftp -P 3922 -i ~/.ssh/id_ed25519_nas <user>@10.10.0.55:/video
#
# Both ends are here: atlas listens on its hub address only and authorizes the
# key; prometheus holds the key, made by `agenix generate` (it writes the
# public half to secrets/generated/copyparty-sftp-<id>.pub, `<id>` from
# `registry.secretIds`), and pins atlas's SFTP host key (atlas-sftp-host.pub).
{
  config,
  lib,
  self,
  ...
}:
let
  hubNet = config.wireguard.resolved.hub;
  hub = lib.head hubNet.members.atlas.addresses;
  account = config.nas-sftp.user;
  keyName = "copyparty-sftp-${config.registry.secretIds.${account} or account}";
in
{
  options.nas-sftp.user = lib.mkOption {
    type = lib.types.str;
    description = "The person whose NAS is mounted: a user on prometheus and a copyparty account on atlas.";
  };

  config.registry.hosts.atlas.modules = [
    {
      # start in a folder: only admin may list `/` over SFTP
      copyparty.sftp.addresses = hubNet.members.atlas.addresses;
      # a plain key per person
      copyparty.sftp.keys.${account} =
        let
          pub = config.registry.secretsDir + "/generated/${keyName}.pub";
        in
        lib.optional (builtins.pathExists pub) (lib.fileContents pub);
      networking.firewall.interfaces.${hubNet.interface}.allowedTCPPorts = [
        3922
      ];
    }
  ];

  config.registry.hosts.prometheus.modules = [
    (
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        # every volume atlas's copyparty gives the account to read, and its
        # home there, as ~/nas/<name> (/video -> ~/nas/video)
        atlas = self.nixosConfigurations.atlas.config.copyparty;
        family = lib.optionals (atlas.groups ? family) atlas.groups.family;
        reads =
          perm:
          lib.hasInfix "r" perm.name
          && (
            perm.value == "*"
            || lib.elem account (lib.toList perm.value)
            || (lib.elem "@family" (lib.toList perm.value) && lib.elem account family)
            || lib.elem "@acct" (lib.toList perm.value)
          );
        urls =
          lib.attrNames (
            lib.filterAttrs (url: v: url != "/" && lib.any reads (lib.attrsToList v.access)) atlas.volumes
          )
          ++ lib.optional (atlas.homes != null) "/home/${account}";
        nameOf = url: if url == "/home/${account}" then "home" else lib.removePrefix "/" url;
        user = config.users.users.${account};
        dir = "${user.home}/nas";
        knownHosts = pkgs.writeText "atlas-sftp-known_hosts" "[${hub}]:3922 ${lib.fileContents ./atlas-sftp-host.pub}\n";
      in
      {
        age.secrets.${keyName} = {
          path = "${user.home}/.ssh/id_ed25519_nas";
          owner = account;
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

        # One mount per volume: only admin may list `/`. Mounted at the first
        # access; off the tunnel the access fails after a few seconds.
        fileSystems = lib.listToAttrs (
          map (
            url:
            lib.nameValuePair "${dir}/${nameOf url}" {
              device = "${account}@${hub}:${url}";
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
                "IdentityFile=${config.age.secrets.${keyName}.path}"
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
        systemd.tmpfiles.rules = [ "d ${dir} 0755 ${account} ${user.group} -" ];
      }
    )
  ];
}
