# atlas's copyparty: the accounts, the volumes on the RAID under /data and
# nas.grebes.net through phoebe. The role itself is modules/roles/copyparty.nix;
# SFTP for prometheus is modules/nas-sftp. Added to registry.hosts.atlas.modules.
{ lib, ... }:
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
