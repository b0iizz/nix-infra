# wger (workout, nutrition and weight tracker) for the people of the house.
# nixpkgs has no wger, the package is modules/roles/_wger-package.nix.
#
#   roles = [ "wger" ];   # atlas
#   wger.adminPasswordFile = config.age.secrets.wger-<host>-admin.path;
#   wger.publicUrl = "https://wger.example.org";          # optional, below
#   wger.trustedProxies = config.publicProxy.trustedProxies;
#   publicProxy.expose.wger = { subdomain = "wger"; port = 8182; };
#
# Two ways in. On the `hub` WireGuard network at http://<hub address of the
# host>:8180 (plain HTTP on purpose: WireGuard encrypts it), with the port open
# on the tunnel interface alone. And, with `publicUrl`, through the gateway
# phoebe at that address: port 8182 is only open to the gateway's tunnel (the
# `expose` above), phoebe adds TLS, the rate limit and the fail2ban bans. The
# gateway's port believes X-Forwarded-For, -Proto and the Host header of
# `trustedProxies` and of nobody else, so the login lockout counts the real
# client (a shared count would let anyone lock `admin` out for everyone); the
# hub port believes none of them.
#
# nginx (own virtual host, own port) serves the static files and the uploads
# and hands the rest to gunicorn on 127.0.0.1:8181, one worker with threads:
# wger's cache lives in the process (no Redis), so a second worker would see
# stale exercise data. Celery is off for the same reason. The data is in
# PostgreSQL over the socket (peer login as `wger`).
#
# People: `admin` is made on the first start and logs in with the password of
# `adminPasswordFile` (set again at every start, so rotating the secret works;
# `agenix generate` makes it). It is made a superuser, so the people of the
# house get their accounts in its admin pages (/en/user/list or /admin). The
# registration page and guest users are off. The Django secret key and the
# JWT keys of the app API are made by the first start and kept in
# /var/lib/wger/secrets.env (root of the host and the service only).
# Losing it logs everyone out; it is not data.
#
# The exercise library, muscles and equipment are fetched from wger.de once a
# week (`wger-sync-exercises`, start it by hand for the first fill); the
# nutrition database is not (hours of download, `manage.py sync-ingredients`
# if it is ever wanted). Photos and uploads are in /var/lib/wger/media.
#
# State survives the wiped root through `persist`. A daily `pg_dump` goes to
# /data/backup/wger (the RAID), 30 days kept; restore into an empty database
# with `gunzip -c database-<date>.sql.gz | psql wger` as the wger user. Only the
# database: uploads (media) and secrets.env are not in it. The RAID covers a
# dead disk, not a deleted file or a dead machine: copy /data/backup off the
# box now and then.
#
# Checked by `nix build .#checks.x86_64-linux.wger`, a VM with a real wger.
{ self, ... }:
let
  moduleFor =
    {
      config,
      lib,
      pkgs,
      wireguard,
      ...
    }:
    let
      inherit (lib) mkOption types;
      cfg = config.wger;
      pkg = pkgs.callPackage ./_wger-package.nix { };
      hub = wireguard.interfaces.hub;
      address = lib.head (lib.splitString "/" (lib.head hub.addresses));
      port = 8180;
      state = "/var/lib/wger";
      url = "http://${address}:${toString port}";
      gatewayPort = 8182;
      public = cfg.publicUrl != null;

      environment = {
        PYTHONPATH = "${pkg}/share/wger";
        PYTHONDONTWRITEBYTECODE = "1";
        DJANGO_SETTINGS_MODULE = "settings.main";
        DJANGO_DEBUG = "False";
        DJANGO_DB_ENGINE = "django.db.backends.postgresql";
        DJANGO_DB_DATABASE = "wger";
        DJANGO_DB_USER = "wger";
        DJANGO_DB_HOST = "/run/postgresql";
        # the collected files, with the manifest of their hashed names
        DJANGO_STATIC_ROOT = "${pkg}/static";
        DJANGO_MEDIA_ROOT = "${state}/media";
        SITE_URL = if public then cfg.publicUrl else url;
        CSRF_TRUSTED_ORIGINS = lib.concatStringsSep "," ([ url ] ++ lib.optional public cfg.publicUrl);
        # the gateway's port says https; the hub port sends no header
        X_FORWARDED_PROTO_HEADER_SET = lib.boolToString public;
        ALLOW_REGISTRATION = "False";
        ALLOW_GUEST_USERS = "False";
        # wger's default, the cache handler, does not lock anyone out on the
        # in-process cache (the VM test showed it: axes.W001)
        AXES_HANDLER = "axes.handlers.database.AxesDatabaseHandler";
        # the login lockout counts the address nginx passes on, not nginx's
        AXES_IPWARE_META_PRECEDENCE_ORDER = "HTTP_X_FORWARDED_FOR,REMOTE_ADDR";
      };

      serviceConfig = {
        User = "wger";
        Group = "wger";
        WorkingDirectory = "${pkg}/share/wger";
        EnvironmentFile = "${state}/secrets.env";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ReadWritePaths = [ state ];
      };

      python = lib.getExe pkg.python;

      # a virtual host: the static files and uploads from disk, the rest to
      # gunicorn. `host` and `proto` are what Django is told about the request
      site = listenPort: host: proto: extra: {
        listen = [
          {
            addr = "0.0.0.0";
            port = listenPort;
          }
        ];
        extraConfig = extra;
        locations."/static/".alias = "${pkg}/static/";
        locations."/media/".alias = "${state}/media/";
        locations."/" = {
          proxyPass = "http://127.0.0.1:8181";
          extraConfig = ''
            proxy_set_header Host ${host};
            proxy_set_header X-Forwarded-For $remote_addr;
            proxy_set_header X-Forwarded-Proto ${proto};
            client_max_body_size 50M;
          '';
        };
      };
    in
    {
      imports = [ self.modules.nixos.persist ];

      options.wger = {
        adminPasswordFile = mkOption {
          type = types.str;
          example = "/run/agenix/wger-atlas-admin";
          description = "File with the password of the `admin` user, readable by the `wger` user.";
        };
        publicUrl = mkOption {
          type = types.nullOr types.str;
          default = null;
          example = "https://wger.example.org";
          description = ''
            Where the gateway publishes wger (with `publicProxy.expose` for
            port 8182 in the host). Null: the hub tunnel only.
          '';
        };
        trustedProxies = mkOption {
          type = types.listOf types.str;
          default = [ ];
          description = "Addresses of the gateways, the only ones believed on port 8182.";
        };
      };

      config = {
        users.users.wger = {
          isSystemUser = true;
          group = "wger";
          home = state;
        };
        users.groups.wger = { };
        # reads the uploads
        users.users.nginx.extraGroups = [ "wger" ];

        services.postgresql = {
          enable = true;
          ensureDatabases = [ "wger" ];
          ensureUsers = [
            {
              name = "wger";
              ensureDBOwnership = true;
            }
          ];
        };

        # secrets.env is not in the unit: the setup makes it
        systemd.services.wger-setup = {
          after = [ "postgresql.target" ];
          requires = [ "postgresql.target" ];
          requiredBy = [ "wger.service" ];
          before = [ "wger.service" ];
          inherit environment;
          serviceConfig = lib.removeAttrs serviceConfig [ "EnvironmentFile" ] // {
            Type = "oneshot";
            RemainAfterExit = true;
            # the first start loads the fixtures and migrates
            TimeoutStartSec = "10min";
          };
          script = ''
            secrets=${state}/secrets.env
            if [ ! -s $secrets ]; then
              umask 077
              {
                echo "SECRET_KEY=$(${python} -c 'import secrets; print(secrets.token_urlsafe(50))')"
                ${python} manage.py generate-jwt-keys | grep '^JWT_'
              } > $secrets.new
              mv $secrets.new $secrets
            fi
            set -a; . $secrets; set +a

            # on an empty database: tables, fixtures and `admin` with the
            # default password, which is replaced below
            ${python} -m wger bootstrap --no-process-static
            ${python} manage.py migrate --no-input
            ADMIN_PASSWORD_FILE=${cfg.adminPasswordFile} ${python} manage.py shell -c "
            import os
            from django.contrib.auth.models import User
            u = User.objects.get(username='admin')
            u.set_password(open(os.environ['ADMIN_PASSWORD_FILE']).read().strip())
            u.is_superuser = True
            u.save()
            "
            ${python} manage.py set-site-url
          '';
        };

        systemd.services.wger = {
          wantedBy = [ "multi-user.target" ];
          after = [ "wger-setup.service" ];
          inherit environment;
          serviceConfig = serviceConfig // {
            ExecStart = "${pkg.python}/bin/gunicorn wger.wsgi:application --bind 127.0.0.1:8181 --workers 1 --worker-class gthread --threads 4";
            Restart = "on-failure";
            # language detection (lingua) keeps models in memory
            MemoryHigh = "1G";
            MemoryMax = "2G";
          };
        };

        systemd.services.wger-sync-exercises = {
          after = [ "wger.service" ];
          requires = [ "wger-setup.service" ];
          inherit environment;
          serviceConfig = serviceConfig // {
            Type = "oneshot";
            ExecStart = "${python} manage.py sync-exercises";
          };
        };
        systemd.timers.wger-sync-exercises = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "weekly";
            Persistent = true;
          };
        };

        services.nginx = {
          enable = true;
          virtualHosts.wger = site port "$host:$server_port" "$scheme" "";
          # the gateway's port: the real client, scheme and name come from the
          # gateway's headers (real_ip_recursive is off: the last address of
          # X-Forwarded-For, the one the gateway saw, is the client)
          virtualHosts.wger-public = lib.mkIf public (
            site gatewayPort "$host" "$http_x_forwarded_proto" ''
              ${lib.concatMapStrings (a: "set_real_ip_from ${a};\n") cfg.trustedProxies}
              real_ip_header X-Forwarded-For;
            ''
          );
        };
        networking.firewall.interfaces.${hub.interface}.allowedTCPPorts = [ port ];

        persist.directories = [
          {
            directory = state;
            user = "wger";
            group = "wger";
            mode = "0750";
          }
          {
            directory = "/var/lib/postgresql";
            user = "postgres";
            group = "postgres";
            mode = "0750";
          }
        ];

        systemd.tmpfiles.rules = [
          "d ${state} 0750 wger wger -"
          "d ${state}/media 0750 wger wger -"
        ];

        systemd.services.wger-backup = {
          unitConfig.RequiresMountsFor = "/data";
          path = [
            config.services.postgresql.package
            pkgs.gzip
          ];
          # a failed dump leaves .partial behind, never a short database-*.sql.gz
          script = ''
            set -o pipefail
            dir=/data/backup/wger
            pg_dump wger | gzip > $dir/.partial
            mv $dir/.partial $dir/database-$(date +%F).sql.gz
            find $dir -name 'database-*.sql.gz' -mtime +30 -delete
          '';
          serviceConfig = {
            Type = "oneshot";
            User = "wger";
            Group = "wger";
          };
        };
        systemd.timers.wger-backup = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "daily";
            Persistent = true;
          };
        };
      };
    };
in
{
  flake.modules.nixos.wger = moduleFor;

  perSystem =
    { pkgs, lib, ... }:
    {
      checks.wger = pkgs.testers.runNixOSTest {
        name = "wger";
        nodes.machine = {
          imports = [ moduleFor ];
          virtualisation.memorySize = 3072;
          virtualisation.cores = 2;
          networking.firewall.enable = false;
          # the host data the real fleet passes in (modules/wireguard.nix)
          _module.args.wireguard.interfaces.hub = {
            interface = "eth1";
            addresses = [ "192.168.1.1/24" ];
          };
          # the exercises of wger.de are not reachable from the sandbox
          systemd.timers.wger-sync-exercises.enable = false;
          wger.adminPasswordFile = "/etc/wger-admin-pw";
          wger.publicUrl = "https://wger.test";
          wger.trustedProxies = [ "192.168.1.1" ];
          environment.etc."wger-admin-pw" = {
            text = "pw-admin\n";
            user = "wger";
          };
          environment.systemPackages = [ pkgs.jq ];
        };
        testScript = ''
          base = "http://192.168.1.1:8180"
          jar = "/tmp/jar"
          # what phoebe sends to port 8182 for a client at 203.0.113.<n>; the
          # node is its own gateway (trustedProxies), over the public name
          pub = "http://192.168.1.1:8182"
          def via_gateway(n: int) -> str:
              return f"-H 'Host: wger.test' -H 'X-Forwarded-Proto: https' -H 'X-Forwarded-For: 203.0.113.{n}'"

          def login(password: str, base: str = base, headers: str = "", referer: str = "") -> str:
              referer = referer or base
              # the status of the POST: 302 when the login worked
              return machine.succeed(
                  f"rm -f {jar}; curl -s {headers} -c {jar} {base}/en/user/login -o /tmp/login.html; "
                  f"token=$(grep -o 'name=\"csrfmiddlewaretoken\" value=\"[^\"]*' /tmp/login.html | head -1 | sed 's/.*value=\"//'); "
                  f"curl -s {headers} -o /dev/null -w '%{{http_code}}' -b {jar} -c {jar} -e {referer}/en/user/login "
                  f"--data-urlencode csrfmiddlewaretoken=$token --data-urlencode login=admin "
                  f"--data-urlencode password={password} {base}/en/user/login"
              ).strip()

          machine.wait_for_unit("wger.service")
          machine.wait_for_open_port(8181)
          machine.wait_for_open_port(8180)
          machine.wait_for_open_port(8182)

          with subtest("the site answers on the hub address, the static files from nginx"):
              machine.succeed(f"curl -sf {base}/en/user/login | grep -i csrfmiddlewaretoken")
              machine.succeed(f"curl -sf -o /dev/null {base}/static/bootstrap-compiled.css")

          with subtest("the generated password works, the default one does not"):
              assert login("pw-admin") == "302", "admin could not log in"
              assert login("adminadmin") == "200", "the default password still works"

          with subtest("registration is closed"):
              # closed: a redirect to the features page, the form is not served
              code = machine.succeed(f"curl -s -o /dev/null -w '%{{http_code}}' {base}/en/user/registration").strip()
              assert code == "302", f"registration answered {code}"

          with subtest("through the gateway: https is believed"):
              assert login("pw-admin", pub, via_gateway(1), "https://wger.test") == "302", "no login through the gateway"
              # a secure request wants an https Referer, so it is seen as secure
              code = login("pw-admin", pub, via_gateway(1), "http://wger.test")
              assert code == "403", f"an http Referer passed for a request said to be https, got {code}"

          with subtest("a second run of the setup keeps everything"):
              machine.succeed("systemctl restart wger-setup")
              machine.wait_for_open_port(8181)
              assert login("pw-admin") == "302", "admin could not log in after the setup ran again"

          with subtest("the lockout counts the client, not nginx"):
              # nginx sees 192.168.1.1 here and 127.0.0.1 below: if the lockout
              # counted nginx's own address, both would be shut out together
              for _ in range(10):
                  login("wrong")
              code = login("pw-admin")
              assert code == "429", f"ten wrong passwords did not lock the address, got {code}"
              assert login("pw-admin", "http://127.0.0.1:8180") == "302", "the lockout shut out another address"

          with subtest("through the gateway the lockout counts the client behind it"):
              # the node itself (the gateway here) is locked out above on port 8180
              for _ in range(10):
                  login("wrong", pub, via_gateway(2), "https://wger.test")
              code = login("pw-admin", pub, via_gateway(2), "https://wger.test")
              assert code == "429", f"client 2 was not locked out, got {code}"
              assert login("pw-admin", pub, via_gateway(3), "https://wger.test") == "302", "client 3 was locked out with client 2"

          with subtest("the hub port does not believe X-Forwarded-For"):
              # client 2 is locked out; on the hub port the header is ignored,
              # so a login claiming to be client 2 is counted as 127.0.0.1
              assert login("pw-admin", "http://127.0.0.1:8180", via_gateway(2)) == "302", "the hub port believed X-Forwarded-For"
        '';
      };
    };
}
