# Jellyfin's setup, declared (modules/roles/jellyfin.nix). The script has
# an account of its own, `admin`: hidden from the login screen, with a long
# generated password nobody types. The people are copyparty's `family`
# (set in nix-private); the admins of `registry.users` among them may use the
# dashboard. Every other user, also one made in the
# dashboard, is deleted when the setup runs (at boot, and on a deploy that
# changes it or a password). The libraries are films in video/movies,
# series in video/series, music in music and audiobooks in audiobooks, under /data/share. The
# passwords are generated secrets (secrets/generated); the gateways are
# believed on X-Forwarded-For. The server settings below are the answers to
# the questions of the settings review: English, trickplay on, remote
# streams capped at 15 Mbit/s.
#
# Also the gateway entries, the open port and the memory limit. Added to
# registry.hosts.atlas.modules.
{ config, ... }:
let
  inherit (config) registry;
in
{
  registry.hosts.atlas.modules = [
    (
      { config, lib, ... }:
      let
        people = config.copyparty.groups.family;
        secrets = [ "admin" ] ++ people;
        secretOf = name: "jellyfin-${config.host-context.hostName}-${registry.secretIds.${name} or name}";
      in
      {
        # Jellyfin through the gateway phoebe, at fin.greb.es (the default
        # zone) and video.grebes.net
        publicProxy.expose.jellyfin = {
          subdomain = "fin";
          domains = [ "video.grebes.net" ];
          port = 8096;
          # images and subtitles that users upload
          maxBodySize = "20M";
          # the login screen's list of users is for the LAN: from the internet
          # it would hand out the names to anyone, who types theirs instead
          nginx.serverConfig = ''
            location = /Users/Public {
              default_type application/json;
              return 200 '[]';
            }
          '';
          nginx.locationConfig = ''
            # video goes through as it comes, and a transcode may need a while
            # to start
            proxy_buffering off;
            proxy_read_timeout 300s;
            # the web UI asks for a grid of posters at once: more than the
            # gateway's burst of 100, at the same rate of 30 per second
            limit_req zone=public_facing burst=400 nodelay;
          '';
        };

        # Jellyfin reads the family's video, music and audiobooks read-only (ACLs, see
        # modules/roles/jellyfin.nix); port 8096 is open on every interface:
        # the LAN, for the setup wizard and for playing at home without the
        # detour over phoebe, and the WireGuard tunnels (hub, edge)
        jellyfin.mediaPaths = [
          "/data/share/video"
          "/data/share/music"
          "/data/share/audiobooks"
        ];
        networking.firewall.allowedTCPPorts = [ 8096 ];
        # ffmpeg runs in the service's cgroup: a transcode may not starve
        # Minecraft, which has 4 GiB of the 8 for itself
        systemd.services.jellyfin.serviceConfig = {
          MemoryHigh = "2G";
          MemoryMax = "3G";
        };

        jellyfin = {
          admin.passwordFile = config.age.secrets.${secretOf "admin"}.path;
          users = lib.genAttrs people (name: {
            admin = registry.users.${name}.admin or false;
            passwordFile = config.age.secrets.${secretOf name}.path;
            # no Live TV; nothing is converted for download or shared by link
            policy = {
              EnableLiveTvAccess = false;
              EnableMediaConversion = false;
              EnableSyncTranscoding = false;
              EnablePublicSharing = false;
            };
          });
          pruneUsers = true;
          # Jellyfin's own repository, each at the newest version for 12.4;
          # they load after the restart the script does. Intro Skipper (audio
          # analysis of episodes, below-normal priority) has a repository of
          # its own, for the 12.0 line
          plugins = {
            "Chapter Segments Provider" = "5.0.0.0";
            "TMDb Box Sets" = "15.0.0.0";
            Fanart = "15.0.0.0";
            "LrcLib Lyrics" = "5.0.0.0";
            "Cover Art Archive" = "10.0.0.0";
            "Intro Skipper" = "12.0.8.0";
          };
          pluginRepositories."Intro Skipper" =
            "https://raw.githubusercontent.com/intro-skipper/manifest/main/12.0/manifest.json";
          # Intro Skipper's other settings stay at the plugin's defaults (two
          # analyses at a time, below-normal priority); only the kinds of
          # segments it looks for are pinned, all five as chosen
          pluginSettings."Intro Skipper" = {
            ScanIntroduction = true;
            ScanCredits = true;
            ScanRecap = true;
            ScanPreview = true;
            ScanCommercial = true;
          };
          libraries =
            let
              # posters and descriptions from the internet, files picked up
              # as copyparty writes them; nothing is written next to the
              # media (Jellyfin may only read there)
              common = {
                EnableInternetProviders = true;
                EnableRealtimeMonitor = true;
                SaveLocalMetadata = false;
                SaveSubtitlesWithMedia = false;
                PreferredMetadataLanguage = "en";
                MetadataCountryCode = "US";
              };
              # seek-bar previews, made by the nightly task
              video = common // {
                EnableTrickplayImageExtraction = true;
              };
            in
            {
              Movies = {
                type = "movies";
                paths = [ "/data/share/video/movies" ];
                options = video;
              };
              Shows = {
                type = "tvshows";
                paths = [ "/data/share/video/series" ];
                options = video;
              };
              Music = {
                type = "music";
                paths = [ "/data/share/music" ];
                options = common;
              };
              # the music type, so that every music app plays them: a book
              # is an album (folder = title)
              Audiobooks = {
                type = "music";
                paths = [ "/data/share/audiobooks" ];
                options = common;
              };
            };
          settings = {
            system = {
              ServerName = "atlas";
              UICulture = "en-US";
              PreferredMetadataLanguage = "en";
              MetadataCountryCode = "US";
              # sign in on the TV with a code
              QuickConnectAvailable = true;
              EnableMetrics = false;
              AllowClientLogUpload = false;
              LogFileRetentionDays = 7;
              # 8 GiB are shared with Minecraft
              LibraryScanFanoutConcurrency = 2;
              LibraryMetadataRefreshConcurrency = 2;
              ParallelImageEncodingLimit = 2;
              EnableGroupingMoviesIntoCollections = true;
              EnableExternalContentInSuggestions = false;
              # per remote stream, in bit/s: of the 50 Mbit/s upload two
              # streams take 30, the rest is for the household and copyparty
              RemoteClientBitrateLimit = 15000000;
              TrickplayOptions = {
                EnableHwAcceleration = true;
                EnableHwEncoding = true;
              };
            };
            network = {
              # phoebe: believed on X-Forwarded-For
              KnownProxies = config.publicProxy.trustedProxies;
              # the firewall keeps the discovery port shut; clients take the URL
              AutoDiscovery = false;
              # only the LAN is local: the bitrate cap holds for everything else,
              # also for a laptop that reaches atlas through the WireGuard hub
              LocalNetworkSubnets = [ "192.168.178.0/24" ];
            };
            encoding = {
              # a transcode of 2 hours would leave 9 GB in the cache otherwise
              EnableSegmentDeletion = true;
              # HDR to SDR on the GPU, without OpenCL
              EnableVppTonemapping = true;
              EnableDecodingColorDepth10Vp9 = true;
            };
          };
        };
        # a regenerated secret changes its ciphertext, which reruns the setup;
        # its hash, not its path, which is in the flake source and so changes
        # with every commit. Not generated yet: nothing to set.
        systemd.services.jellyfin-setup.restartTriggers = map (
          name:
          let
            file = config.age.secrets.${secretOf name}.rekeyFile;
          in
          if builtins.pathExists file then builtins.hashFile "sha256" file else ""
        ) secrets;
        age.secrets = lib.listToAttrs (
          map (
            name:
            lib.nameValuePair (secretOf name) {
              generator = {
                script = { pkgs, ... }: "${pkgs.pwgen}/bin/pwgen -s ${if name == "admin" then "64" else "24"} 1";
                tags = [ "password" ];
              };
            }
          ) secrets
        );
      }
    )
  ];
}
