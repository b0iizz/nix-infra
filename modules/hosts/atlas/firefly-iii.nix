# Firefly III (personal finance) at flyiii.greb.es, through the gateway phoebe
# (modules/public-proxy/), on nixpkgs' module with its own nginx and
# PostgreSQL (SQLite managed about 10 imported transactions a minute on
# atlas's btrfs). In German. No Data Importer.
#
# One user, the owner, who logs in by e-mail: the address is
# `services.firefly-iii.settings.SITE_OWNER`, set in nix-private. Firefly has no
# declarative users, so `firefly-iii-user` creates the owner before the web
# app starts, with what a registration adds (its user group, without which
# every page is a 500, and the exchange rates), and sets the generated
# password again whenever the secret changes. With a user in the database
# Firefly closes registration. Both secrets are generated (`agenix generate`):
# `firefly-iii-<host>-owner` is the password, `firefly-iii-<host>-key` the app
# key.
#
# State is in /var/lib/firefly-iii and the database in /var/lib/postgresql,
# both kept across the wiped root by `persist`; Firefly connects as its own
# system user over the socket, no password. A daily `pg_dump` goes to
# /data/backup/firefly-iii (the RAID), 30 days kept. Restore into an empty
# database with `gunzip -c database-<date>.sql.gz | psql firefly-iii` as the
# firefly-iii user. Only the database: attachments (storage/upload) are not in
# it, and the RAID covers a dead disk, not a dead machine.
#
# Added to registry.hosts.atlas.modules.
{
  registry.hosts.atlas.modules = [
    (
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        cfg = config.services.firefly-iii;
        owner = cfg.settings.SITE_OWNER or "";
        secretOf = name: "firefly-iii-${config.host-context.hostName}-${name}";
        password = config.age.secrets.${secretOf "owner"}.path;
        appKey = config.age.secrets.${secretOf "key"}.path;
        backupDir = "/data/backup/firefly-iii";
        createUser = pkgs.writeText "firefly-iii-user.php" ''
          <?php
          require '${cfg.package}/vendor/autoload.php';
          $app = require '${cfg.package}/bootstrap/app.php';
          $app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
          $users = app(FireflyIII\Repositories\User\UserRepositoryInterface::class);
          $pw = trim(file_get_contents('${password}'));
          $user = $users->findByEmail('${owner}')
            ?? $users->store(['email' => '${owner}', 'role' => 'owner']);
          // what registration does after the user exists (it also sends mails,
          // which are not set up)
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
        assertions = [
          {
            assertion = owner != "";
            message = "firefly-iii: set services.firefly-iii.settings.SITE_OWNER (in nix-private) to the owner's login address";
          }
        ];

        services.firefly-iii = {
          enable = true;
          enableNginx = true;
          virtualHost = "flyiii.greb.es";
          settings = {
            APP_KEY_FILE = appKey;
            # German, with German number and date formats (DEFAULT_LOCALE
            # "equal"), and the host's time instead of UTC
            DEFAULT_LANGUAGE = "de_DE";
            TZ = config.time.timeZone;
            DB_CONNECTION = "pgsql";
            DB_DATABASE = cfg.user;
            DB_USERNAME = cfg.user;
            # the gateways: believed on X-Forwarded-For and -Proto
            TRUSTED_PROXIES = lib.concatStringsSep "," config.publicProxy.trustedProxies;
          };
        };
        publicProxy.expose.firefly-iii = {
          subdomain = "flyiii";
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
        # the database must exist before the setup migrates it
        systemd.services.firefly-iii-setup.requires = [ "postgresql.target" ];

        systemd.services.firefly-iii-user = {
          after = [ "firefly-iii-setup.service" ];
          requires = [ "firefly-iii-setup.service" ];
          before = [ "phpfpm-firefly-iii.service" ];
          requiredBy = [ "phpfpm-firefly-iii.service" ];
          # the ciphertext's hash, not its path, which is in the flake source and
          # so changes with every commit. Not generated yet: nothing to set.
          restartTriggers =
            let
              file = config.age.secrets.${secretOf "owner"}.rekeyFile;
            in
            [ (if builtins.pathExists file then builtins.hashFile "sha256" file else "") ];
          script = ''APP_KEY="$(< ${appKey})" ${cfg.package.phpPackage}/bin/php ${createUser}'';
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
            directory = "/var/lib/postgresql";
            user = "postgres";
            group = "postgres";
            mode = "0750";
          }
        ];

        systemd.tmpfiles.rules = [ "d ${backupDir} 0700 ${cfg.user} ${cfg.group} -" ];
        systemd.services.firefly-iii-backup = {
          unitConfig.RequiresMountsFor = "/data";
          path = [
            config.services.postgresql.package
            pkgs.gzip
          ];
          # a failed dump leaves .partial behind, never a short database-*.sql.gz
          script = ''
            set -o pipefail
            pg_dump ${cfg.user} | gzip > ${backupDir}/.partial
            mv ${backupDir}/.partial ${backupDir}/database-$(date +%F).sql.gz
            find ${backupDir} -name 'database-*.sql.gz' -mtime +30 -delete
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

        # the app key must be 32 characters (Laravel's AES-256)
        age.secrets = lib.genAttrs [ (secretOf "owner") (secretOf "key") ] (name: {
          owner = cfg.user;
          generator = {
            script =
              { pkgs, ... }: "${pkgs.pwgen}/bin/pwgen -s ${if name == secretOf "key" then "32" else "24"} 1";
            tags = [ "password" ];
          };
        });
      }
    )
  ];
}
