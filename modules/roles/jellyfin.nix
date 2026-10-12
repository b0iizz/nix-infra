# Jellyfin media server with Intel Quick Sync transcoding, on nixpkgs'
# `services.jellyfin`.
#
#   roles = [ "jellyfin" ];
#
# Written for an Intel iGPU of the N100 generation (atlas): the iHD VA-API
# driver and oneVPL runtime, `qsv` on /dev/dri/renderD128, hardware decoding of
# every codec the N100 supports, hardware encoding of H.264 and HEVC.
# `forceEncodingConfig` makes these options the source of truth: transcoding
# settings changed in the dashboard are reset when the service restarts.
#
# State (users, libraries, metadata, plugins) is in /var/lib/jellyfin and
# survives the wiped root through `persist`. Libraries and the public name are
# set by the host, and the first start needs the setup wizard in the browser.
#
# `jellyfin.mediaPaths` are folders another service owns (copyparty's uploads):
# Jellyfin gets read-only ACLs on them and their contents, and a default ACL so
# that new files and folders keep it. Every parent folder must already be
# traversable by everyone (the usual 755). The default ACL also pins group and
# others to nothing, since a default ACL makes the creator's umask void.
#
# ponytail: the ACLs are applied by tmpfiles on each boot and deploy. A file
# moved in from outside the folder, or chmod 600 by its owner, is unreadable
# for Jellyfin until then; run `systemd-tmpfiles --create --prefix=<folder>`.
# Upgrade to a timer if that happens often.
#
# ponytail: no tone mapping through OpenCL (needs intel-compute-runtime), so
# HDR to SDR transcodes use the CPU; no low-power encoding (needs the i915 GuC
# and HuC firmware loaded). Add them if HDR files stutter.
{ self, ... }:
{
  flake.modules.nixos.jellyfin =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.jellyfin;
    in
    {
      imports = [ self.modules.nixos.persist ];

      options.jellyfin.mediaPaths = lib.mkOption {
        type = lib.types.listOf lib.types.path;
        default = [ ];
        example = [ "/data/share/video" ];
        description = "Folders of other services that Jellyfin may read, but not change.";
      };

      config = {
        services.jellyfin = {
          enable = true;
          forceEncodingConfig = true;
          hardwareAcceleration = {
            enable = true;
            type = "qsv";
            device = "/dev/dri/renderD128";
          };
          transcoding = {
            enableHardwareEncoding = true;
            hardwareEncodingCodecs.hevc = true;
            hardwareDecodingCodecs = {
              h264 = true;
              hevc = true;
              hevc10bit = true;
              mpeg2 = true;
              vc1 = true;
              vp8 = true;
              vp9 = true;
              av1 = true;
            };
            # a transcode that is far ahead of the player waits
            throttleTranscoding = true;
            # 8 GiB of RAM shared with Minecraft
            maxConcurrentStreams = 2;
          };
        };

        hardware.graphics = {
          enable = true;
          extraPackages = with pkgs; [
            intel-media-driver
            vpl-gpu-rt
          ];
        };
        # /dev/dri/renderD128 belongs to `render`
        users.users.${cfg.user}.extraGroups = [ "render" ];

        persist.directories = [
          {
            directory = cfg.dataDir;
            inherit (cfg) user group;
            mode = "0700";
          }
          {
            directory = cfg.cacheDir;
            inherit (cfg) user group;
            mode = "0700";
          }
        ];

        # A+ is recursive and adds to the ACL instead of replacing it; X sets
        # execute on folders only
        systemd.tmpfiles.rules = map (
          p: "A+ ${p} - - - - u:${cfg.user}:rX,d:u:${cfg.user}:rX,d:g::---,d:o::---"
        ) config.jellyfin.mediaPaths;
      };
    };
}
