# Home server (ASUS PRIME N100I-D D4, Intel N100): NAS, web pages, Minecraft
# servers, Jellyfin and the like. Running: copyparty, a Fabric 26.3
# Minecraft server with performance mods at mc.greb.es (role `minecraft-server`)
# and Jellyfin with Quick Sync (role `jellyfin`, not published yet), and
# Firefly III at flyiii.greb.es with its Data Importer (hub tunnel only).
#
# Atlas is the Titan who carries the sky on his shoulders, Prometheus's
# brother: this machine carries the weight of everything else.
#
# Disks: root on the SSD with the wiped-every-boot root, no LUKS (it has to
# boot without anyone there), 24 GiB swap; the two 4 TB IronWolfs as a
# RAID 1 at /data, served by copyparty at nas.grebes.net through the gateway
# phoebe. Static address 192.168.178.10.
{ config, lib, ... }:
{
  registry.hosts.atlas = {
    path = ./.;
    stateVersion = "26.11";
    roles = [
      "disko-root-impermanence"
      "disko-raid"
      "copyparty"
      "minecraft-server"
      "jellyfin"
      "jellyfin-theme"
      "ingest"
    ];
    # the LAN when home, else through the hub (modules/hosts/phoebe)
    deploy.targetHosts = [
      "192.168.178.10"
      (lib.head config.wireguard.resolved.hub.members.atlas.addresses)
    ];
    provision.targetUser = "root";
    provision.targetHost = "192.168.178.10";

    modules = [
      {
        boot.loader.systemd-boot.enable = true;
        boot.loader.efi.canTouchEfiVariables = true;

        # /data/share at https://nas.grebes.net, login with name and
        # password: admin may do anything everywhere, the top is admin's
        # only, `public` is read by everyone and edited by the family,
        # `video`, `music`, `audiobooks` and `images` are the family's (guests
        # see nothing)
        copyparty.accounts = [
          "admin"
          "joni"
          "anni"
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
        copyparty.volumes = {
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

        # The Data Importer through the gateway phoebe. The redirect URL it
        # gives the bank is built from the name the browser used, so the whole
        # flow has to run on this name (https://flyiii-import.greb.es/eb-callback
        # in the Enable Banking application). Phoebe answers 404 for all but
        # that path unless the client comes through the hub tunnel:
        # prometheus resolves the name to phoebe's hub address
        # (modules/hosts/prometheus), so its browser gets the whole app, the
        # bank's redirect lands on the same page, and the internet sees nothing
        # else. ponytail: the /24 of the hub is assumed.
        publicProxy.expose.firefly-importer = {
          subdomain = "flyiii-import";
          port = 8081;
          nginx.locationConfig =
            let
              hub = lib.concatStringsSep "\\." (
                lib.take 3 (lib.splitString "." (lib.head (lib.splitString "/" config.wireguard.networks.hub.ipv4)))
              );
            in
            ''
              set $importer_ok 0;
              if ($uri = /eb-callback) { set $importer_ok 1; }
              if ($remote_addr ~ "^${hub}\.") { set $importer_ok 1; }
              if ($importer_ok = 0) { return 404; }
            '';
        };
        # in the page titles instead of the host name
        services.copyparty.settings = {
          bname = "nas.grebes.net";
          doctitle = "nas.grebes.net";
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

        # 8 GiB of RAM for Minecraft and Jellyfin: a 24 GiB swap partition
        # for what does not fit, zram in front of it for speed
        disko-layouts.swap.size = "24GiB";
        zramSwap.enable = true;

        # 192.168.178.10, below the Fritz!Box DHCP range (from .20); matched by
        # the MAC so the interface name does not matter
        networking.useDHCP = false;
        networking.useNetworkd = true;
        networking.nameservers = [ "192.168.178.1" ];
        systemd.network.enable = true;
        systemd.network.networks."10-lan" = {
          matchConfig.MACAddress = "a0:ad:9f:14:18:b7";
          address = [ "192.168.178.10/24" ];
          gateway = [ "192.168.178.1" ];
        };
      }

      # Jellyfin's setup, declared (modules/roles/jellyfin.nix). The script has
      # an account of its own, `admin`: hidden from the login screen, with a long
      # generated password nobody types. The people are the logins of copyparty;
      # `joni` may use the dashboard. Every other user, also one made in the
      # dashboard, is deleted when the setup runs (at boot, and on a deploy that
      # changes it or a password). The libraries are films in video/movies,
      # series in video/series, music in music and audiobooks in audiobooks, under /data/share. The
      # passwords are generated secrets (secrets/generated); the gateways are
      # believed on X-Forwarded-For. The server settings below are the answers to
      # the questions of the settings review: English, trickplay on, remote
      # streams capped at 15 Mbit/s.
      (
        { config, lib, ... }:
        let
          people = [
            "joni"
            "anni"
          ];
          secrets = [ "admin" ] ++ people;
          secretOf = name: "jellyfin-${config.host-context.hostName}-${name}";
        in
        {
          jellyfin = {
            admin.passwordFile = config.age.secrets.${secretOf "admin"}.path;
            users = lib.genAttrs people (name: {
              admin = name == "joni";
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
            # Jellyfin's own repository, each at the newest version for 12.1;
            # they load after the restart the script does. Intro Skipper (audio
            # analysis of episodes, below-normal priority) has a repository of
            # its own, for the 12.0 line
            plugins = {
              "Chapter Segments Provider" = "5.0.0.0";
              "TMDb Box Sets" = "15.0.0.0";
              Fanart = "15.0.0.0";
              "LrcLib Lyrics" = "5.0.0.0";
              "Cover Art Archive" = "10.0.0.0";
              "Intro Skipper" = "12.0.5.0";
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
          # a regenerated secret changes its ciphertext, which reruns the setup
          systemd.services.jellyfin-setup.restartTriggers = map (
            name: config.age.secrets.${secretOf name}.rekeyFile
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

      # Firefly III at flyiii.greb.es through the gateway phoebe, on nixpkgs'
      # module with SQLite and its own nginx (port 80, reached over the
      # tunnel only). Firefly has no declarative users and nixpkgs' module
      # does not make one, so `firefly-iii-user` creates the owner `joni`
      # (Firefly logs in by e-mail) before the web app starts and sets the
      # generated password again whenever the secret changes. With a user in
      # the database Firefly closes registration. The app key is a generated
      # secret too (secrets/generated).
      (
        {
          config,
          lib,
          pkgs,
          ...
        }:
        let
          cfg = config.services.firefly-iii;
          email = "joni@greb.es";
          password = config.age.secrets.firefly-iii-atlas-joni.path;
          createUser = pkgs.writeText "firefly-iii-user.php" ''
            <?php
            require '${cfg.package}/vendor/autoload.php';
            $app = require '${cfg.package}/bootstrap/app.php';
            $app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
            $users = app(FireflyIII\Repositories\User\UserRepositoryInterface::class);
            $pw = trim(file_get_contents('${password}'));
            $user = $users->findByEmail('${email}')
              ?? $users->store(['email' => '${email}', 'role' => 'owner']);
            if (!Illuminate\Support\Facades\Hash::check($pw, $user->password)) {
              $users->changePassword($user, $pw);
            }
          '';
        in
        {
          services.firefly-iii = {
            enable = true;
            enableNginx = true;
            virtualHost = "flyiii.greb.es";
            settings = {
              APP_KEY_FILE = config.age.secrets.firefly-iii-atlas-key.path;
              SITE_OWNER = email;
              # phoebe: believed on X-Forwarded-For and -Proto
              TRUSTED_PROXIES = lib.concatStringsSep "," config.publicProxy.trustedProxies;
            };
          };
          publicProxy.expose.firefly-iii = {
            subdomain = "flyiii";
            port = 80;
          };

          # The Data Importer (CSV and bank feed) at flyiii-import.greb.es, see
          # `publicProxy.expose.firefly-importer` above: the hub reaches all of it,
          # everyone else only the bank's return path. It reaches Firefly on
          # localhost and asks for the access token (Profile > OAuth in Firefly)
          # at the start of an import, so no token is stored.
          services.firefly-iii-data-importer = {
            enable = true;
            enableNginx = true;
            virtualHost = "importer";
            settings = {
              FIREFLY_III_URL = "http://localhost";
              VANITY_URL = "https://flyiii.greb.es";
              # phoebe: believed on X-Forwarded-Proto, so that the redirect URL it
              # sends to the bank is https
              TRUSTED_PROXIES = lib.concatStringsSep "," config.publicProxy.trustedProxies;
            };
          };
          services.nginx.virtualHosts.importer.listen = [
            {
              addr = "0.0.0.0";
              port = 8081;
            }
          ];

          systemd.services.firefly-iii-user = {
            after = [ "firefly-iii-setup.service" ];
            requires = [ "firefly-iii-setup.service" ];
            requiredBy = [ "phpfpm-firefly-iii.service" ];
            before = [ "phpfpm-firefly-iii.service" ];
            restartTriggers = [ config.age.secrets.firefly-iii-atlas-joni.rekeyFile ];
            script = ''
              APP_KEY="$(< ${config.age.secrets.firefly-iii-atlas-key.path})" ${cfg.package.phpPackage}/bin/php ${createUser}
            '';
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              User = cfg.user;
              Group = cfg.group;
              WorkingDirectory = cfg.package;
            };
          };

          persist.directories = [
            {
              directory = cfg.dataDir;
              inherit (cfg) user group;
              mode = "0710";
            }
            {
              directory = config.services.firefly-iii-data-importer.dataDir;
              inherit (config.services.firefly-iii-data-importer) user group;
              mode = "0710";
            }
          ];
          # Daily copy of the database to the RAID, 30 days kept. `.backup`
          # is consistent while Firefly writes. Only the database: uploaded
          # attachments (storage/upload) are not in it. The RAID covers a dead
          # disk, not a deleted file or a dead machine: copy /data/backup off
          # the box now and then.
          systemd.tmpfiles.rules = [ "d /data/backup/firefly-iii 0700 ${cfg.user} ${cfg.group} -" ];
          systemd.services.firefly-iii-backup = {
            unitConfig.RequiresMountsFor = "/data";
            path = [ pkgs.sqlite ];
            script = ''
              dir=/data/backup/firefly-iii
              sqlite3 ${cfg.dataDir}/storage/database/database.sqlite ".backup $dir/database-$(date +%F).sqlite"
              find $dir -name 'database-*.sqlite' -mtime +30 -delete
            '';
            serviceConfig = {
              Type = "oneshot";
              User = cfg.user;
              Group = cfg.group;
            };
          };
          systemd.timers.firefly-iii-backup = {
            wantedBy = [ "timers.target" ];
            timerConfig = {
              OnCalendar = "daily";
              Persistent = true;
            };
          };
          age.secrets = lib.genAttrs [ "firefly-iii-atlas-joni" "firefly-iii-atlas-key" ] (name: {
            owner = cfg.user;
            generator = {
              script =
                { pkgs, ... }:
                "${pkgs.pwgen}/bin/pwgen -s ${if name == "firefly-iii-atlas-key" then "32" else "24"} 1";
              tags = [ "password" ];
            };
          });
        }
      )

      # Fabric on Minecraft 26.3 at mc.greb.es, port 25565. The game version is
      # pinned; the Fabric loader moves with `nix flake update nix-minecraft`.
      # Mods from Modrinth, the newest build for 26.3 each (C2ME and ScalableLux
      # publish alphas only); bump version, file and hash together. More
      # servers go next to it, see modules/roles/minecraft-server.nix
      (
        { pkgs, ... }:
        let
          modrinth =
            id: version: file: sha512:
            pkgs.fetchurl {
              name = file;
              url = "https://cdn.modrinth.com/data/${id}/versions/${version}/${
                builtins.replaceStrings [ "+" ] [ "%2B" ] file
              }";
              inherit sha512;
            };
        in
        {
          services.minecraft-servers.servers.survival = {
            enable = true;
            serverProperties = {
              white-list = true;
              difficulty = "hard";
              enforce-whitelist = true;
              gamemode = "survival";
              max-players = 6;
              motd = "mc.greb.es minecraft server";
              pause-when-empty-seconds = 0;
              spawn-protection = 0;
            };
            # nix-minecraft's Fabric wrapper runs nixpkgs' default Java (21);
            # 26.3 needs the one its vanilla server declares (25)
            package = pkgs.fabricServers.fabric-26_3.override {
              jre_headless = pkgs.vanillaServers.vanilla-26_3.java;
            };
            symlinks.mods = pkgs.linkFarmFromDrvs "mods" [
              (modrinth "P7dR8mSH" "v2j28coa" "fabric-api-0.162.0+26.3.jar"
                "5ab70908952f1d2346d16b122ca31327f4055db59c279a1bc3c3c581ce359bb541cba15730f55b0727be7c7c4debc4a4412a183c228e0d4dea81c734f7b412ce"
              )
              (modrinth "uXXizFIs" "d5ddUdiB" "ferritecore-9.0.0-fabric.jar"
                "d81fa97e11784c19d42f89c2f433831d007603dd7193cee45fa177e4a6a9c52b384b198586e04a0f7f63cd996fed713322578bde9a8db57e1188854ae5cbe584"
              )
              (modrinth "gvQqBUqZ" "xS0Q8LSi" "lithium-fabric-0.26.2+mc26.3.jar"
                "4d7fee66132eedc71feab9390b92c95d7058edbdad0fecfac1d836a2950b97a7ca463afbede61c7ef361ce65e1f927ab9e89dde5bf2e0e0ce486afb5c5dbee40"
              )
              (modrinth "Ps1zyz6x" "g4eqNSKd" "ScalableLux-fabric-mc26.3-0.3.0-alpha.0.6-all.jar"
                "ded5a939fb20ab81c1f33b147ca9b98050773dbb28dff16df939c7d567b626809522994ec8dbfb99e7f498dc6a4e62f25e141a87d18efb43f73fc5ad1569ccc9"
              )
              (modrinth "VSNURh3q" "ODMLK8M9" "c2me-fabric-mc26.3-0.4.2-alpha.0.90.jar"
                "d0140ebdad22b7ee002c4e17685dbb254d667562840000ef98cedabafa53bc67d1011b9fc4d70f26f964fc781373e61583d39b001e7e15644ba97dd19ea1c2ce"
              )
              (modrinth "fALzjamp" "4Eotm6ov" "Chunky-Fabric-1.5.3.jar"
                "b83bfe7b218d0aa6232af977ae741dc1f82b10e50cd12bb759f65cf416b8b62beccb543e587ef0b9670abe03815660f8e091bc6823624d65cf07300571573516"
              )
              (modrinth "r0v8vy1s" "nSBWPz6x" "alternate-current-mc26.3-1.9.0.jar"
                "347fa8d0338a7e113c0cde70306d05037dbf9fc1e33c476159b4f5cf7b4fce8d3798d820ebf0e0dedd8450417802cb3a030bdcbecaf509961a83b2e43a469ad5"
              )
              (modrinth "fQEb0iXm" "UugdIYJw" "krypton-0.3.2.jar"
                "d1d57ebd41395b75b01f130cd9503eb8d208212424a399ff9f367f50be8fbc1c6472442b33c686e777c3148f6a609520e8fb732c755157c358cb207fd4d1123a"
              )
              (modrinth "2ecVyZ49" "kzLBJQLn" "Ksyxis-1.4.6.jar"
                "1571cd9b15b6733002dd164beab4ad1022fab2c904414b39db6fb609a41c48cca394f1751e5634ebc555795d9bd9dba48c2c280c152d9e0f570795d47a91c1d5"
              )
              (modrinth "Wnxd13zP" "J4I1wxJZ" "Clumps-fabric-26.3-26.3.2.jar"
                "8c166ae97e1999d0f213d0a181d6ef87b99648016c92c9aa1414d2c2e24364b12549569cd7e247a3d675df703ae6a8a88fc175d3f527818c710578408508c8ab"
              )
            ];
            # Half of atlas's 8 GiB, fixed so G1 never resizes the heap; the
            # rest is for the system, copyparty and Jellyfin. Aikar's G1 flags
            # (https://docs.papermc.io/paper/aikars-flags), tuned for heaps
            # under 12 GiB; compact object headers (Java 25) cut heap use.
            jvmOpts = [
              "-Xms4G"
              "-Xmx4G"
              "-XX:+UseG1GC"
              "-XX:+ParallelRefProcEnabled"
              "-XX:MaxGCPauseMillis=200"
              "-XX:+UnlockExperimentalVMOptions"
              "-XX:+DisableExplicitGC"
              "-XX:G1NewSizePercent=30"
              "-XX:G1MaxNewSizePercent=40"
              "-XX:G1HeapRegionSize=8M"
              "-XX:G1ReservePercent=20"
              "-XX:G1HeapWastePercent=5"
              "-XX:G1MixedGCCountTarget=4"
              "-XX:InitiatingHeapOccupancyPercent=15"
              "-XX:G1MixedGCLiveThresholdPercent=90"
              "-XX:G1RSetUpdatingPauseTimePercent=5"
              "-XX:SurvivorRatio=32"
              "-XX:MaxTenuringThreshold=1"
              "-XX:+PerfDisableSharedMem"
              "-XX:+UseCompactObjectHeaders"
              # the kernel's THP mode is madvise, so Java has to ask for them
              "-XX:+UseTransparentHugePages"
            ];
          };
          publicProxy.expose.minecraft-survival.subdomain = "mc";
        }
      )
    ];
  };
}
