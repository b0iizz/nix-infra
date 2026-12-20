# Jellyfin media server with Intel Quick Sync transcoding, on nixpkgs'
# `services.jellyfin`, and a declarative setup of what the NixOS module leaves
# to the dashboard: users, libraries, plugins and the network settings.
#
#   roles = [ "jellyfin" ];
#
# Written for an Intel iGPU of the N100 generation (atlas): the iHD VA-API
# driver and oneVPL runtime, `qsv` on /dev/dri/renderD128, hardware decoding of
# every codec the N100 supports, hardware encoding of H.264 and HEVC.
# The transcoding options are written into the server's encoding configuration
# by the setup script (`jellyfin.settings.encoding`, derived from them), so a
# change in the dashboard lasts until the script runs again. The NixOS module's
# own `forceEncodingConfig` is off then: it replaces encoding.xml at every start,
# which would wipe the keys that the script merges in and leave a backup file
# each time.
#
# State (database, metadata, plugins) is in /var/lib/jellyfin and survives the
# wiped root through `persist`.
#
# `jellyfin.mediaPaths` are folders another service owns (copyparty's uploads):
# Jellyfin gets read-only ACLs on them and their contents, and a default ACL so
# that new files and folders keep it. Every parent folder must already be
# traversable by everyone (the usual 755). The default ACL also pins group and
# others to nothing, since a default ACL makes the creator's umask void.
#
# The declarative part is the oneshot `jellyfin-setup` (jellyfin-setup.sh),
# which talks to the running server's API after every boot and after a deploy
# that changes the declared setup or a password secret (the host adds the
# secrets' ciphertext to `restartTriggers`), and does
# nothing when nothing differs:
#
#   jellyfin.admin.passwordFile = "/run/agenix/jellyfin-admin";  # turns it on
#   jellyfin.users.<name> = { passwordFile; admin; disabled; libraries; };
#   jellyfin.libraries.<name> = { type = "movies"; paths = [ "/data/video" ]; };
#   jellyfin.plugins."Open Subtitles" = "25.0.0.0";   # from the repositories
#   jellyfin.pluginRepositories.<name> = "https://.../manifest.json";
#   jellyfin.pluginSettings."TMDb".MaxCastMembers = 7;  # a plugin's configuration
#   jellyfin.settings.network.KnownProxies = [ "10.77.0.1" ];  # who may set X-Forwarded-For
#   jellyfin.settings.system.ServerName = "atlas";        # any key of the server's configs
#   jellyfin.splashscreen = ./login.jpg;
#   jellyfin.pruneUsers = true;
#
# The script has an account of its own (`jellyfin.admin`, named "admin"): the
# setup wizard creates it on a fresh server, it is hidden from the login screen
# and never in `users` or pruned, and its password is for no human to type
# (root can read the secret in an emergency). To rotate it, change the password
# in Jellyfin first, then the file: see the ponytail note in jellyfin-setup.sh. The people are `users`, with
# `admin = true` for those who may use the dashboard. Passwords come from files (agenix
# secrets), and are set again whenever a file changes. A user that leaves the
# list is deleted; with `pruneUsers` off only if this module created it (it
# remembers, as NixOS does for declarative users), with it on every user not in
# the list goes, also those made in the dashboard. Libraries are created and
# their paths follow the list, but a library that leaves it stays; the same for
# plugins (remove them in the dashboard).
#
# ponytail: the ACLs are applied by tmpfiles on each boot and deploy. A file
# moved in from outside the folder, or chmod 600 by its owner, is unreadable
# for Jellyfin until then; run `systemd-tmpfiles --create --prefix=<folder>`.
# Upgrade to a timer if that happens often.
#
# ponytail: no OpenCL (intel-compute-runtime), so tone mapping is only for HDR10
# through VPP (`settings.encoding.EnableVppTonemapping`, tried on atlas with a
# synthetic clip); Dolby Vision and HLG are not tested. No low-power encoding
# (needs the i915 GuC and HuC firmware loaded). Add them if HDR files stutter.
#
# Checked by `nix build .#checks.x86_64-linux.jellyfin-setup`, a VM with a real
# Jellyfin.
{ self, ... }:
let
  moduleFor =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.jellyfin;
      jc = config.jellyfin;
      inherit (lib) mkOption types;

      declarative = jc.admin.passwordFile != null;

      desired = pkgs.writeText "jellyfin-desired.json" (
        builtins.toJSON {
          baseUrl = "http://127.0.0.1:8096";
          stateFile = "${cfg.dataDir}/declarative-setup.json";
          pluginsDir = "${cfg.dataDir}/plugins";
          inherit (jc)
            admin
            users
            libraries
            plugins
            pluginRepositories
            pluginSettings
            settings
            splashscreen
            pruneUsers
            ;
        }
      );

      setup = pkgs.writeShellApplication {
        name = "jellyfin-setup";
        runtimeInputs = with pkgs; [
          curl
          jq
          coreutils
          systemd
        ];
        # the $names in the jq programs in single quotes are jq variables
        excludeShellChecks = [ "SC2016" ];
        text = builtins.readFile ./jellyfin-setup.sh;
      };
    in
    {
      imports = [ self.modules.nixos.persist ];

      options.jellyfin = {
        mediaPaths = mkOption {
          type = types.listOf types.path;
          default = [ ];
          example = [ "/data/share/video" ];
          description = "Folders of other services that Jellyfin may read, but not change.";
        };

        admin = {
          name = mkOption {
            type = types.str;
            default = "admin";
            description = "Login of the account the setup script uses; not to be in `users`.";
          };
          passwordFile = mkOption {
            type = types.nullOr types.str;
            default = null;
            example = "/run/agenix/jellyfin-admin";
            description = ''
              File with the password of the script's own admin account, read at
              run time. Setting it turns the declarative setup on. Make it long
              and random: nobody types it.
            '';
          };
        };

        users = mkOption {
          default = { };
          description = "Users of the server, apart from the script's `admin`.";
          type = types.attrsOf (
            types.submodule {
              options = {
                passwordFile = mkOption {
                  type = types.str;
                  example = "/run/agenix/jellyfin-carol";
                  description = "File with the password, read at run time (not a store path).";
                };
                admin = mkOption {
                  type = types.bool;
                  default = false;
                };
                disabled = mkOption {
                  type = types.bool;
                  default = false;
                };
                libraries = mkOption {
                  type = types.nullOr (types.listOf types.str);
                  default = null;
                  description = "Names of the libraries the user sees; null is all of them.";
                };
                policy = mkOption {
                  type = types.attrsOf types.anything;
                  default = { };
                  example.EnableLiveTvAccess = false;
                  description = "Keys of the user's policy (the API's `Policy`), merged over the server's.";
                };
              };
            }
          );
        };

        pruneUsers = mkOption {
          type = types.bool;
          default = false;
          description = ''
            Delete every user that is not in `users`. Off: only users this
            module created before and that have left `users` since.
          '';
        };

        libraries = mkOption {
          default = { };
          type = types.attrsOf (
            types.submodule {
              options = {
                type = mkOption {
                  type = types.enum [
                    "movies"
                    "tvshows"
                    "music"
                    "musicvideos"
                    "homevideos"
                    "boxsets"
                    "books"
                    "mixed"
                  ];
                };
                paths = mkOption {
                  type = types.listOf types.str;
                  description = "Folders; Jellyfin needs read access (see `mediaPaths`).";
                };
                options = mkOption {
                  type = types.attrsOf types.anything;
                  default = { };
                  example.EnableRealtimeMonitor = true;
                  description = "Keys of the library's `LibraryOptions` in the API, merged over the server's.";
                };
              };
            }
          );
        };

        plugins = mkOption {
          type = types.attrsOf types.str;
          default = { };
          example = {
            "Open Subtitles" = "25.0.0.0";
          };
          description = "Plugin name to version, installed from `pluginRepositories` and the official one.";
        };

        pluginRepositories = mkOption {
          type = types.attrsOf types.str;
          default = { };
          description = "Name to manifest URL, added to the server's repositories.";
        };

        pluginSettings = mkOption {
          type = types.attrsOf (types.attrsOf types.anything);
          default = { };
          example."TMDb".MaxCastMembers = 7;
          description = ''
            Plugin name, as the dashboard lists it, to keys of its configuration
            (the API's `GET /Plugins/<id>/Configuration`), merged into what the
            plugin has. Values end up in the Nix store: no passwords.
          '';
        };

        settings = mkOption {
          type = types.attrsOf (types.attrsOf types.anything);
          default = { };
          example = {
            system.ServerName = "atlas";
            network.KnownProxies = [ "10.77.0.1" ];
          };
          description = ''
            The server's own configurations, by name: `system`, `network`,
            `branding`, `encoding`, `metadata` and `xbmcmetadata`. What is listed
            is merged into what the server has (objects key by key, lists and
            values replaced); the rest stays as it is. The keys are the ones of
            the API (`GET /System/Configuration`), `network` changes restart the
            server. The dashboard shows the same values.
          '';
        };

        splashscreen = mkOption {
          type = types.nullOr types.path;
          default = null;
          description = "Image for the login screen (branding.SplashscreenEnabled), uploaded when it changes.";
        };
      };

      config = {
        assertions = [
          {
            assertion =
              declarative
              || (
                jc.users == { }
                && jc.libraries == { }
                && jc.plugins == { }
                && jc.pluginSettings == { }
                && jc.settings == { }
                && jc.splashscreen == null
              );
            message = "jellyfin: users, libraries, plugins and settings are applied through the script's account; set `jellyfin.admin.passwordFile`.";
          }
          {
            assertion = !lib.any (n: lib.toLower n == lib.toLower jc.admin.name) (lib.attrNames jc.users);
            message = "jellyfin: `jellyfin.users` lists the script's own account (`jellyfin.admin.name`).";
          }
        ];

        services.jellyfin = {
          enable = true;
          # without the script the module's own file is all there is
          forceEncodingConfig = !declarative;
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
          };
        };

        # what the module would have put into encoding.xml, merged in by the
        # setup script instead (see the top)
        jellyfin.settings.encoding =
          let
            t = cfg.transcoding;
            decode = t.hardwareDecodingCodecs;
          in
          lib.mkIf (declarative && cfg.hardwareAcceleration.enable) (
            {
              HardwareAccelerationType = cfg.hardwareAcceleration.type;
              EnableHardwareEncoding = t.enableHardwareEncoding;
              AllowHevcEncoding = t.hardwareEncodingCodecs.hevc;
              AllowAv1Encoding = t.hardwareEncodingCodecs.av1;
              EnableThrottling = t.throttleTranscoding;
              EnableTonemapping = t.enableToneMapping;
              EnableSubtitleExtraction = t.enableSubtitleExtraction;
              H264Crf = t.h264Crf;
              H265Crf = t.h265Crf;
              EnableIntelLowPowerH264HwEncoder = t.enableIntelLowPowerEncoding;
              EnableIntelLowPowerHevcHwEncoder = t.enableIntelLowPowerEncoding;
              EnableDecodingColorDepth10Hevc = decode.hevc10bit;
              EnableDecodingColorDepth10HevcRext = decode.hevcRExt10bit;
              EnableDecodingColorDepth12HevcRext = decode.hevcRExt12bit;
              HardwareDecodingCodecs = lib.filter (c: decode.${c}) [
                "h264"
                "hevc"
                "mpeg2"
                "vc1"
                "vp8"
                "vp9"
                "av1"
              ];
            }
            // lib.optionalAttrs (cfg.hardwareAcceleration.device != null) (
              if cfg.hardwareAcceleration.type == "qsv" then
                { QsvDevice = cfg.hardwareAcceleration.device; }
              else
                { VaapiDevice = cfg.hardwareAcceleration.device; }
            )
          );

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
        ) jc.mediaPaths;

        # wants, not requires: the script restarts jellyfin itself, which a
        # requirement would carry over to this unit
        systemd.services.jellyfin-setup = lib.mkIf declarative {
          description = "Apply the declared Jellyfin setup";
          after = [ "jellyfin.service" ];
          wants = [ "jellyfin.service" ];
          wantedBy = [ "multi-user.target" ];
          restartTriggers = [ desired ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${lib.getExe setup} ${desired}";
            # the first start of a new major version migrates for minutes
            TimeoutStartSec = "15min";
          };
        };
      };
    };
in
{
  flake.modules.nixos.jellyfin = moduleFor;

  perSystem =
    { pkgs, lib, ... }:
    let
      users =
        names:
        lib.genAttrs names (n: {
          passwordFile = "/etc/jf-pw/${n}";
          admin = n == "boss";
          libraries = if n == "alice" then [ "Movies" ] else null;
          policy = lib.optionalAttrs (n == "alice") { EnableLiveTvAccess = false; };
        });

      splash = pkgs.runCommand "splash.jpg" {
        nativeBuildInputs = [ pkgs.imagemagick ];
      } "magick -size 64x64 xc:red $out";

      # a plugin repository with one empty plugin: the install is the test,
      # not what the plugin does
      repo = pkgs.runCommand "jf-repo" { nativeBuildInputs = [ pkgs.zip ]; } ''
        mkdir $out && cd $out
        echo dummy > Jellyfin.Plugin.Test.dll
        zip -q test.zip Jellyfin.Plugin.Test.dll && rm Jellyfin.Plugin.Test.dll
        sum=$(md5sum test.zip | cut -d' ' -f1)
        cat > manifest.json <<EOF
        [{"guid":"11111111-2222-3333-4444-555555555555","name":"Test Plugin","description":"","overview":"","owner":"test","category":"General","imageUrl":"",
          "versions":[{"version":"1.0.0.0","changelog":"","targetAbi":"10.9.0.0","sourceUrl":"http://127.0.0.1:8000/test.zip","checksum":"$sum","timestamp":"2024-01-01T00:00:00Z"}]}]
        EOF
      '';
    in
    {
      checks.jellyfin-setup = pkgs.testers.runNixOSTest {
        name = "jellyfin-setup";
        nodes.machine =
          { pkgs, ... }:
          {
            imports = [ moduleFor ];
            virtualisation.memorySize = 3072;
            virtualisation.cores = 2;
            # Jellyfin 12 refuses to start with less than 2 GiB free in its data folder
            virtualisation.diskSize = 8192;
            networking.firewall.enable = false;

            environment.etc = lib.listToAttrs (
              map (n: lib.nameValuePair "jf-pw/${n}" { text = "pw-${n}\n"; }) [
                "admin"
                "alice"
                "boss"
                "carol"
                "alice2"
                "boss2"
                "admin2"
              ]
            );
            systemd.services.jf-repo = {
              wantedBy = [ "multi-user.target" ];
              serviceConfig.ExecStart = "${lib.getExe pkgs.python3} -m http.server 8000 --directory ${repo}";
            };
            systemd.tmpfiles.rules = [
              "d /media/video 0755 root root"
              "d /media/video2 0755 root root"
            ];
            environment.systemPackages = [
              pkgs.jq
              (pkgs.writeShellScriptBin "jf-api" ''
                hdr='MediaBrowser Client="t", Device="t", DeviceId="t", Version="1"'
                token=$(curl -sf -X POST -H "Authorization: $hdr" -H 'Content-Type: application/json' \
                  -d "{\"Username\":\"admin\",\"Pw\":\"''${JF_PW:-pw-admin}\"}" http://127.0.0.1:8096/Users/AuthenticateByName | jq -r .AccessToken)
                curl -sf -X "$1" -H "Authorization: $hdr, Token=\"$token\"" "''${@:3}" "http://127.0.0.1:8096$2"
              '')
            ];

            jellyfin = {
              admin.passwordFile = "/etc/jf-pw/admin";
              users = users [
                "alice"
                "boss"
                "carol"
              ];
              libraries = {
                Movies = {
                  type = "movies";
                  paths = [ "/media/video" ];
                  options = {
                    EnableRealtimeMonitor = true;
                    SaveSubtitlesWithMedia = false;
                  };
                };
                Music = {
                  type = "music";
                  paths = [ "/media/music" ];
                };
              };
              settings = {
                system = {
                  ServerName = "testsrv";
                  TrickplayOptions.Interval = 5000;
                };
                network.KnownProxies = [ "10.0.0.1" ];
                branding = {
                  SplashscreenEnabled = true;
                  CustomCss = "body { color: red; }";
                };
                encoding.EnableSegmentDeletion = true;
              };
              splashscreen = splash;
              pluginRepositories.test = "http://127.0.0.1:8000/manifest.json";
              plugins."Test Plugin" = "1.0.0.0";
              pluginSettings = {
                TMDb.MaxCastMembers = 7;
                OMDb.CastAndCrew = true;
              };
            };
            systemd.tmpfiles.settings.media."/media/music".d = { };

            specialisation.removeCarol.configuration.jellyfin.users = lib.mkForce (users [
              "alice"
              "boss"
            ]);
            specialisation.pruneAll.configuration.jellyfin = {
              users = lib.mkForce (
                lib.recursiveUpdate
                  (users [
                    "alice"
                    "boss"
                  ])
                  {
                    alice.passwordFile = "/etc/jf-pw/alice2";
                    boss.passwordFile = "/etc/jf-pw/boss2";
                    alice.libraries = [ "Movies" ];
                  }
              );
              pruneUsers = true;
              libraries.Movies.paths = lib.mkForce [ "/media/video2" ];
            };
            specialisation.rotateAdmin.configuration.jellyfin.admin.passwordFile =
              lib.mkForce "/etc/jf-pw/admin2";
          };

        testScript = ''
          def names():
              return machine.succeed("jf-api GET /Users | jq -r '.[].Name' | sort | tr '\\n' ' '")

          def last_run():
              return machine.succeed(
                  "journalctl -o cat _SYSTEMD_INVOCATION_ID=$(systemctl show -p InvocationID --value jellyfin-setup)"
              )

          machine.wait_for_unit("jellyfin-setup.service", timeout=900)
          print(last_run())
          assert names() == "admin alice boss carol ", names()

          # the declared state is there
          machine.succeed("jf-api GET /Users | jq -e '.[] | select(.Name==\"alice\") | .Policy | (.IsAdministrator==false and .EnableAllFolders==false and (.EnabledFolders|length)==1)'")
          machine.succeed("jf-api GET /Library/VirtualFolders | jq -e '[.[].Name] | sort == [\"Movies\",\"Music\"]'")
          machine.succeed("jf-api GET /Library/VirtualFolders | jq -e '.[] | select(.Name==\"Movies\") | .Locations == [\"/media/video\"]'")
          machine.succeed("jf-api GET /System/Configuration/network | jq -e '.KnownProxies == [\"10.0.0.1\"]'")
          machine.succeed("test -d '/var/lib/jellyfin/plugins/Test Plugin_1.0.0.0'")
          # plugin settings: merged in, the other keys of the plugin kept
          machine.succeed("jf-api GET /Plugins/$(jf-api GET /Plugins | jq -r '.[] | select(.Name==\"TMDb\") | .Id')/Configuration | jq -e '.MaxCastMembers == 7 and .IncludeAdult == false and .MaxCrewMembers == 15'")
          machine.succeed("jf-api GET /Plugins/$(jf-api GET /Plugins | jq -r '.[] | select(.Name==\"OMDb\") | .Id')/Configuration | jq -e '.CastAndCrew'")
          # the server's configurations, a library's options, a user's policy and the image
          machine.succeed("jf-api GET /System/Configuration | jq -e '.ServerName == \"testsrv\" and .TrickplayOptions.Interval == 5000 and .TrickplayOptions.ProcessThreads == 1'")
          machine.succeed("jf-api GET /System/Configuration/branding | jq -e '.SplashscreenEnabled and .CustomCss == \"body { color: red; }\"'")
          machine.succeed("jf-api GET /System/Configuration/encoding | jq -e '.EnableSegmentDeletion and .HardwareAccelerationType == \"qsv\" and .QsvDevice == \"/dev/dri/renderD128\"'")
          # the encoding keys survive a restart of Jellyfin (nothing re-applies them)
          machine.succeed("systemctl restart jellyfin")
          machine.wait_until_succeeds("jf-api GET /System/Configuration/encoding | jq -e '.EnableSegmentDeletion and .HardwareAccelerationType == \"qsv\"'", timeout=300)
          machine.succeed("jf-api GET /Library/VirtualFolders | jq -e '.[] | select(.Name==\"Movies\") | .LibraryOptions | (.EnableRealtimeMonitor and (.SaveSubtitlesWithMedia | not))'")
          machine.succeed("jf-api GET /Users | jq -e '.[] | select(.Name==\"alice\") | .Policy.EnableLiveTvAccess | not'")
          machine.succeed("test \"$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8096/Branding/Splashscreen)\" = 200")
          # passwords work
          machine.succeed("curl -sf -X POST -H 'Authorization: MediaBrowser Client=\"t\", Device=\"t\", DeviceId=\"t\", Version=\"1\"' -H 'Content-Type: application/json' -d '{\"Username\":\"carol\",\"Pw\":\"pw-carol\"}' http://127.0.0.1:8096/Users/AuthenticateByName")

          # the script's account is not on the login screen, the people are
          machine.succeed("curl -sf http://127.0.0.1:8096/Users/Public | jq -e 'map(.Name) | (index(\"admin\") == null) and (index(\"alice\") != null)'")
          machine.succeed("jf-api GET /Users | jq -e '.[] | select(.Name==\"admin\") | .Policy | (.IsAdministrator and .IsHidden)'")

          # a second run changes nothing
          machine.succeed("systemctl restart jellyfin-setup")
          out = last_run()
          print(out)
          assert "changed:" not in out, out

          # an old version of a plugin left next to the new one is removed (two
          # versions together make the real Jellyfin exit at start)
          machine.succeed("mkdir '/var/lib/jellyfin/plugins/Test Plugin_0.9.0.0'")
          machine.succeed("systemctl restart jellyfin-setup")
          out = last_run()
          print(out)
          assert "plugin Test Plugin: removed old Test Plugin_0.9.0.0" in out, out
          machine.fail("test -e '/var/lib/jellyfin/plugins/Test Plugin_0.9.0.0'")
          machine.succeed("test -d '/var/lib/jellyfin/plugins/Test Plugin_1.0.0.0'")

          # a user made by hand
          machine.succeed("jf-api POST /Users/New -H 'Content-Type: application/json' -d '{\"Name\":\"manual\",\"Password\":\"x\"}'")

          # carol leaves the list: deleted, being managed; manual stays
          machine.succeed("/run/booted-system/specialisation/removeCarol/bin/switch-to-configuration test")
          machine.wait_for_unit("jellyfin-setup.service")
          print(last_run())
          assert names() == "admin alice boss manual ", names()

          # pruning on: manual goes, alice's password and libraries follow the file
          machine.succeed("/run/booted-system/specialisation/pruneAll/bin/switch-to-configuration test")
          machine.wait_for_unit("jellyfin-setup.service")
          print(last_run())
          assert names() == "admin alice boss ", names()
          machine.succeed("curl -sf -X POST -H 'Authorization: MediaBrowser Client=\"t\", Device=\"t\", DeviceId=\"t\", Version=\"1\"' -H 'Content-Type: application/json' -d '{\"Username\":\"alice\",\"Pw\":\"pw-alice2\"}' http://127.0.0.1:8096/Users/AuthenticateByName")
          machine.fail("curl -sf -X POST -H 'Authorization: MediaBrowser Client=\"t\", Device=\"t\", DeviceId=\"t\", Version=\"1\"' -H 'Content-Type: application/json' -d '{\"Username\":\"alice\",\"Pw\":\"pw-alice\"}' http://127.0.0.1:8096/Users/AuthenticateByName")
          # boss is an admin whose password changed: demoted for the change, an admin again
          machine.succeed("curl -sf -X POST -H 'Authorization: MediaBrowser Client=\"t\", Device=\"t\", DeviceId=\"t\", Version=\"1\"' -H 'Content-Type: application/json' -d '{\"Username\":\"boss\",\"Pw\":\"pw-boss2\"}' http://127.0.0.1:8096/Users/AuthenticateByName")
          machine.succeed("jf-api GET /Users | jq -e '.[] | select(.Name==\"boss\") | .Policy.IsAdministrator'")
          # a library path replaced by another
          machine.succeed("jf-api GET /Library/VirtualFolders | jq -e '.[] | select(.Name==\"Movies\") | .Locations == [\"/media/video2\"]'")

          # rotating the script's own password, by the recipe in jellyfin-setup.sh:
          # change it in Jellyfin with the old one first, then deploy the new file
          machine.succeed(
              "jf-api POST /Users/$(jf-api GET /Users | jq -r '.[] | select(.Name==\"admin\") | .Id')/Password"
              " -H 'Content-Type: application/json' -d '{\"CurrentPw\":\"pw-admin\",\"NewPw\":\"pw-admin2\"}'"
          )
          machine.succeed("/run/booted-system/specialisation/rotateAdmin/bin/switch-to-configuration test")
          machine.wait_for_unit("jellyfin-setup.service")
          print(last_run())
          out = machine.succeed("JF_PW=pw-admin2 jf-api GET /Users | jq -r '.[].Name' | sort | tr '\\n' ' '")
          assert out == "admin alice boss carol ", out
          machine.fail("jf-api GET /Users")  # the old password is gone
        '';
      };
    };
}
