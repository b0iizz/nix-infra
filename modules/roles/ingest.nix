# Lets one machine outside the fleet (thebeast) push media into /data/share:
# the user `ingest` takes a single key (`modules/hosts/atlas/ingest.pub`, the
# public half of a key made on thebeast) that can run nothing but `rrsync` in
# write-only mode on /data/share: no deleting, no overwriting a file that
# exists. It is reached through the user `ingest-jump` on phoebe, which can
# only forward to atlas's hub address, port 22 (see `modules/hosts/phoebe`).
#
#   roles = [ "ingest" ];   # atlas, with the jellyfin and copyparty roles
#
# Files arrive owned by `ingest` with read ACLs for copyparty (it serves
# them) and Jellyfin (from its own role). ponytail: the web UI cannot rename or
# delete them; chown -R copyparty the folder as root if that is ever wanted
# (chmod from the sender would break on the folders copyparty owns).
{
  flake.modules.nixos.ingest =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      pub = ./../hosts/atlas/ingest.pub;
      share = "/data/share";
    in
    {
      users.groups.ingest = { };
      users.users.ingest = {
        isSystemUser = true;
        group = "ingest";
        # sshd runs the forced command through the login shell
        shell = pkgs.bashInteractive;
        openssh.authorizedKeys.keys = lib.optional (builtins.pathExists pub) (
          ''restrict,command="${lib.getExe pkgs.rrsync} -wo -no-del -no-overwrite ${share}" ''
          + lib.fileContents pub
        );
      };

      # A+ adds to the ACLs the jellyfin role sets on the same folders; the mask is
      # set by hand, else it stays r-x and cuts `ingest` down to read-only
      systemd.tmpfiles.rules =
        map
          (
            d:
            let
              acl = "u:ingest:rwX,u:${config.services.copyparty.user}:rX";
              dacl = "d:u:ingest:rwX,d:u:${config.services.copyparty.user}:rX";
            in
            "A+ ${share}/${d} - - - - ${acl},m::rwx,${dacl},d:m::rwx"
          )
          [
            "video"
            "music"
          ];
    };
}
