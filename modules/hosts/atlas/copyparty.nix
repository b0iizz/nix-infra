# atlas's copyparty: the accounts, the volumes on the RAID under /data, SFTP
# through the hub tunnel and nas.grebes.net through phoebe. The role itself
# is modules/roles/copyparty.nix.
#
# Added to registry.hosts.atlas.modules; `config` below is the flake's (the
# hub addresses, the secrets directory), not atlas's.
{ config, lib, ... }:
{
  registry.hosts.atlas.modules = [
    {
      # /data/share at https://nas.grebes.net, login with name and
      # password: admin may do anything everywhere, the top is admin's
      # only, `public` is read by everyone and edited by the family,
      # `video`, `music`, `audiobooks` and `images` are the family's (guests
      # see nothing), `upload` is read and written by every account,
      # `guest` included, and by nobody who is not logged in
      copyparty.accounts = [
        "admin"
        "joni"
        "anni"
        "guest"
      ];
      copyparty.groups.family = [
        "joni"
        "anni"
      ];
      copyparty.usernames = true;
      # SFTP only through the encrypted hub tunnel (modules/hosts/phoebe),
      # with SSH keys: sftp -P 3922 joni@10.10.0.55:/video (start in a
      # folder: only admin may list `/` over SFTP)
      copyparty.sftp.addresses = config.wireguard.resolved.hub.members.atlas.addresses;
      # a plain key per person (FIDO2 keys do not work); joni's is made by
      # `agenix generate` for prometheus (modules/hosts/prometheus)
      copyparty.sftp.keys.joni =
        let
          pub = config.registry.secretsDir + "/generated/copyparty-sftp-joni.pub";
        in
        lib.optional (builtins.pathExists pub) (lib.fileContents pub);
      networking.firewall.interfaces.${config.wireguard.resolved.hub.interface}.allowedTCPPorts = [
        3922
      ];
      # simple on purpose: 8 pronounceable lowercase letters
      age.secrets.copyparty-atlas-guest.generator.script =
        { pkgs, ... }: lib.mkForce "${pkgs.pwgen}/bin/pwgen -A0 8 1";
      # /home/<account> for its owner only, outside the volumes of /data/share
      copyparty.homes = "/data/homes";
      copyparty.volumes = {
        "/upload" = {
          path = "/data/share/upload";
          access.rwmd = [
            "admin"
            "joni"
            "anni"
            "guest"
          ];
        };
        "/" = {
          path = "/data/share";
          access.rwmd = [ "admin" ];
        };
        "/public" = {
          path = "/data/share/public";
          access = {
            r = "*";
            rwmd = [
              "admin"
              "@family"
            ];
          };
        };
      }
      // lib.genAttrs [ "/video" "/music" "/audiobooks" "/images" ] (url: {
        path = "/data/share${url}";
        access.rwmd = [
          "admin"
          "@family"
        ];
      });

      # through the gateway phoebe
      publicProxy.expose.copyparty = {
        subdomain = "nas";
        zone = "grebes.net";
        # per request; bounds what a stolen login can fill in one go
        maxBodySize = "50G";
      };
      # in the page titles instead of the host name
      services.copyparty.settings = {
        bname = "nas.grebes.net";
        doctitle = "nas.grebes.net";
      };
    }
  ];
}
