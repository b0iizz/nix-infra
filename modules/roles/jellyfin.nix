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
# survives the wiped root through `persist`. Libraries, the media folders and
# the public name are set by the host, and the first start needs the setup
# wizard in the browser.
#
# ponytail: no tone mapping through OpenCL (needs intel-compute-runtime), so
# HDR to SDR transcodes use the CPU; no low-power encoding (needs the i915 GuC
# and HuC firmware loaded). Add them if HDR files stutter.
{ self, ... }:
{
  flake.modules.nixos.jellyfin =
    { config, pkgs, ... }:
    let
      cfg = config.services.jellyfin;
    in
    {
      imports = [ self.modules.nixos.persist ];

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
    };
}
