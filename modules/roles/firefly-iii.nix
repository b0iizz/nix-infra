# Firefly III (personal finance) and its Data Importer, published through the
# publicProxy gateways (modules/public-proxy/), on nixpkgs' modules with PostgreSQL
# (SQLite managed about 10 imported transactions a minute on atlas's btrfs)
# and their own nginx.
#
#   roles = [ "firefly-iii" ];   # atlas, on a host with /data (the RAID)
#   firefly-iii.domain = "flyiii.greb.es";
#   firefly-iii.importerDomain = "flyiii-import.greb.es";
#   firefly-iii.owner = "joni@greb.es";   # the login (Firefly logs in by e-mail)
#
# Needs the `hub` WireGuard network (modules/wireguard.nix) and a client that
# resolves `importerDomain` to the gateway's hub address, see below.
#
# Firefly has no declarative users and nixpkgs' module makes none, so
# `firefly-iii-user` creates the owner before the web app starts and sets the
# generated password again whenever the secret changes. With a user in the
# database Firefly closes registration. The script also does what a
# registration does after creating the user: its user group (without it every
# page is a 500) and the exchange rates. Both secrets are generated
# (`agenix generate`): `firefly-iii-<host>-owner` is the password,
# `firefly-iii-<host>-key` the app key.
#
# The bank feed is Enable Banking. Its application ID and private key (from
# the Enable Banking control panel) are made by hand, one command each, and
# the importer reads them as files:
#
#   agenix edit secrets/manual/firefly-iii-<host>-eb-id.age    # the ID only
#   agenix edit secrets/manual/firefly-iii-<host>-eb-key.age   # the whole PEM
#   agenix rekey -a
#
# The Data Importer (CSV and bank feed) listens on port 8081 on the origin.
# It reaches Firefly on localhost and logs in with an OAuth client you make in
# Firefly (Profile > OAuth > OAuth Clients, "Keep a secret?" unticked,
# redirect URL https://<importerDomain>/callback), so no token is stored. The
# redirect URL it gives the bank is built from the name the browser used, so
# the whole flow has to run on `importerDomain` (https://<importerDomain>/eb-callback
# in the Enable Banking application). The gateway answers 404 for all but that
# path unless the client comes through the hub tunnel: a client that resolves
# the name to the gateway's hub address (`networking.hosts` on prometheus, see
# modules/hosts/prometheus) gets the whole app, the bank's redirect lands on
# the same page, and the internet sees nothing else.
# ponytail: the /24 of the hub is assumed.
#
# State is in /var/lib/firefly-iii and /var/lib/firefly-iii-data-importer and
# survives the wiped root through `persist`, as does the database in
# /var/lib/postgresql (Firefly connects as its own system user over the
# socket, no password). A daily `pg_dump` goes to /data/backup/firefly-iii (the
# RAID), 30 days kept. Restore into an empty database with
# `gunzip -c database-<date>.sql.gz | psql firefly-iii` as the firefly-iii
# user. Only the database: uploaded attachments (storage/upload) are not in it.
# The RAID covers a dead disk, not a deleted file or a dead machine: copy
# /data/backup off the box now and then.
{ self, config, ... }:
let
  secretsDir = config.registry.secretsDir;
in
{
  flake.modules.nixos.firefly-iii =
    {
      config,
      lib,
      pkgs,
      wireguard,
      ...
    }:
    let
      inherit (lib) mkOption types;
      jc = config.firefly-iii;
      cfg = config.services.firefly-iii;
      importer = config.services.firefly-iii-data-importer;
      secretOf = name: "firefly-iii-${config.host-context.hostName}-${name}";
      password = config.age.secrets.${secretOf "owner"}.path;
      appKey = config.age.secrets.${secretOf "key"}.path;
      proxies = lib.concatStringsSep "," config.publicProxy.trustedProxies;
      importSeconds = "14400";
      # "10.10.0\." from this host's hub address
      hub = lib.concatStringsSep "\\." (
        lib.take 3 (
          lib.splitString "." (lib.head (lib.splitString "/" (lib.head wireguard.interfaces.hub.addresses)))
        )
      );
      createUser = pkgs.writeText "firefly-iii-user.php" ''
        <?php
        require '${cfg.package}/vendor/autoload.php';
        $app = require '${cfg.package}/bootstrap/app.php';
        $app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
        $users = app(FireflyIII\Repositories\User\UserRepositoryInterface::class);
        $pw = trim(file_get_contents('${password}'));
        $user = $users->findByEmail('${jc.owner}')
          ?? $users->store(['email' => '${jc.owner}', 'role' => 'owner']);
        // what registration does after the user exists (the listener sends
        // mails too, which are not set up): the group every query needs
        if ($user->user_group_id === null) {
          FireflyIII\Console\Commands\Correction\CreatesGroupMemberships::createGroupMembership($user);
          (new Database\Seeders\ExchangeRateSeeder())->run();
        }
        if (!Illuminate\Support\Facades\Hash::check($pw, $user->password)) {
          $users->changePassword($user, $pw);
        }
      '';
    in
    {
      imports = [ self.modules.nixos.persist ];

      options.firefly-iii = {
        domain = mkOption {
          type = types.str;
          example = "flyiii.example.org";
          description = "Where Firefly III is published.";
        };
        importerDomain = mkOption {
          type = types.str;
          example = "flyiii-import.example.org";
          description = "Where the Data Importer is published: the hub gets all of it, the internet only /eb-callback.";
        };
        owner = mkOption {
          type = types.str;
          example = "joni@example.org";
          description = "E-mail address of the one user, who logs in with the generated password.";
        };
      };

      config = {
        services.firefly-iii = {
          enable = true;
          enableNginx = true;
          virtualHost = jc.domain;
          settings = {
            APP_KEY_FILE = appKey;
            SITE_OWNER = jc.owner;
            DB_CONNECTION = "pgsql";
            DB_DATABASE = cfg.user;
            DB_USERNAME = cfg.user;
            # the gateways: believed on X-Forwarded-For and -Proto
            TRUSTED_PROXIES = proxies;
          };
        };
        publicProxy.expose.firefly-iii = {
          domains = [ jc.domain ];
          port = 80;
        };

        services.postgresql = {
          enable = true;
          ensureDatabases = [ cfg.user ];
          ensureUsers = [
            {
              name = cfg.user;
              ensureDBOwnership = true;
            }
          ];
        };
        # the tables must exist before the setup migrates them
        systemd.services.firefly-iii-setup.requires = [ "postgresql.target" ];

        services.firefly-iii-data-importer = {
          enable = true;
          enableNginx = true;
          virtualHost = "importer";
          settings = {
            FIREFLY_III_URL = "http://localhost";
            VANITY_URL = "https://${jc.domain}";
            # debug writes a line per request and per row, and the token
            LOG_LEVEL = "info";
            ENABLE_BANKING_APP_ID_FILE = config.age.secrets.${secretOf "eb-id"}.path;
            ENABLE_BANKING_PRIVATE_KEY_FILE = config.age.secrets.${secretOf "eb-key"}.path;
            # ponytail: asks icanhazip.com on each import; hardcode the home
            # address if you would rather not
            ENABLE_BANKING_IMPORT_IP = "autodetect";
            # the gateways: believed on X-Forwarded-Proto, so that the redirect
            # URL it sends to the bank is https
            TRUSTED_PROXIES = proxies;
          };
        };
        services.nginx.virtualHosts.importer.listen = [
          {
            addr = "0.0.0.0";
            port = 8081;
          }
        ];
        # An import is one request that runs for hours (about a row a second):
        # PHP's 30 s of CPU time killed it at row ~1100, and nginx's 60 s gave
        # the browser a 504. The gateway's proxy_read_timeout below matches.
        services.nginx.virtualHosts.importer.extraConfig = "fastcgi_read_timeout ${importSeconds}s;";
        services.phpfpm.pools.firefly-iii-data-importer.phpOptions = {
          max_execution_time = importSeconds;
        };
        publicProxy.expose.firefly-importer = {
          domains = [ jc.importerDomain ];
          port = 8081;
          nginx.locationConfig = ''
            set $importer_ok 0;
            if ($uri = /eb-callback) { set $importer_ok 1; }
            if ($remote_addr ~ "^${hub}\.") { set $importer_ok 1; }
            if ($importer_ok = 0) { return 404; }
            # see the importer's own limits above
            proxy_read_timeout ${importSeconds}s;
          '';
        };

        systemd.services.firefly-iii-user = {
          after = [ "firefly-iii-setup.service" ];
          requires = [ "firefly-iii-setup.service" ];
          requiredBy = [ "phpfpm-firefly-iii.service" ];
          before = [ "phpfpm-firefly-iii.service" ];
          restartTriggers = [ config.age.secrets.${secretOf "owner"}.rekeyFile ];
          script = ''
            APP_KEY="$(< ${appKey})" ${cfg.package.phpPackage}/bin/php ${createUser}
          '';
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            User = cfg.user;
            Group = cfg.group;
            WorkingDirectory = cfg.package;
          };
        };

        persist.directories =
          map
            (s: {
              directory = s.dataDir;
              inherit (s) user group;
              mode = "0710";
            })
            [
              cfg
              importer
            ]
          ++ [
            {
              directory = "/var/lib/postgresql";
              user = "postgres";
              group = "postgres";
              mode = "0750";
            }
          ];

        systemd.tmpfiles.rules = [ "d /data/backup/firefly-iii 0700 ${cfg.user} ${cfg.group} -" ];
        systemd.services.firefly-iii-backup = {
          unitConfig.RequiresMountsFor = "/data";
          path = [
            config.services.postgresql.package
            pkgs.gzip
          ];
          # a failed dump leaves .partial behind, never a short database-*.sql.gz
          script = ''
            set -o pipefail
            dir=/data/backup/firefly-iii
            pg_dump ${cfg.user} | gzip > $dir/.partial
            mv $dir/.partial $dir/database-$(date +%F).sql.gz
            find $dir -name 'database-*.sql.gz' -mtime +30 -delete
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

        age.secrets =
          lib.genAttrs [ (secretOf "owner") (secretOf "key") ] (name: {
            owner = cfg.user;
            generator = {
              script =
                { pkgs, ... }: "${pkgs.pwgen}/bin/pwgen -s ${if name == secretOf "key" then "32" else "24"} 1";
              tags = [ "password" ];
            };
          })
          # the bank feed's credentials are made by hand, see the header
          // lib.genAttrs [ (secretOf "eb-id") (secretOf "eb-key") ] (name: {
            owner = importer.user;
            rekeyFile = secretsDir + "/manual/${name}.age";
          });
      };
    };
}
