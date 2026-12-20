# A university's network: eduroam with a geteduroam certificate, an eduVPN
# tunnel for the university's own services, and an SMB share. The servers and
# names are options (`university.*`), filled in by the host; ours are in
# nix-private (modules/private.nix).
#
#   roles = [ "workstation" "university" ];        # eduroam and the tunnel
#   roles = [ "workstation" "university-share" ];  # the same, and the mount
#
# - eduroam: a NetworkManager profile with EAP-TLS. The certificate comes from
#   geteduroam (`university.eduroam.geteduroamUrl`) and is valid for one
#   semester. The server is checked against the CA of the eap-config and
#   `university.eduroam.radiusServerName`. The certificate and the CA sit in
#   /etc/wpa_supplicant, the one place of ours the sandboxed wpa_supplicant sees.
# - eduVPN: a tunnel that is never started by itself and routes only
#   `university.vpn.routes`, the university's address block; everything else
#   keeps its way (`openvpn-eduvpn` or `wg-quick-eduvpn`, see
#   `university.vpn.protocol`). The certificate is valid for 90 days.
# - share (`university-share`): `//<server>/<name>`, mounted at the first
#   access (automount); that access starts the tunnel, on eduroam too, and the
#   mount tries on if the tunnel fails.
#
# Everything of the logins is a secret, per host (`uni-<host>-*`): the
# eap-config of geteduroam (which only feeds the others), the certificate, the
# CA, the certificate's name, the VPN profile and the credentials of the share.
# The user makes them:
#
#   agenix generate -t uni              # two logins in the browser
#   agenix edit secrets/manual/uni-<host>-share.age
#                                       # username=<login>
#                                       # password=<password>
#   agenix rekey -a
#
# A host that lists the role does not evaluate until these files exist
# (agenix-rekey checks them). Renew with `agenix generate -f -t uni-eduroam`
# each semester and `-t uni-vpn` every 90 days (`UNI_VPN_PROFILE=<id>` picks
# another profile than the first), then `agenix rekey -a` and `deploy switch`.
# The login helper is `university.py`; it uses the client ids of
# geteduroam-cli and eduvpn-client, the only ones the servers accept.
#
# Checked by `nix build .#checks.x86_64-linux.university`: the conversion of
# an eap-config and of the eduVPN profiles, on fixtures. The logins are not.
{
  config,
  lib,
  self,
  ...
}:
let
  secretsDir = config.registry.secretsDir;

  # the p12 is encrypted by age already; NetworkManager wants some passphrase
  p12Password = "eduroam";

  python = pkgs: "${pkgs.python3}/bin/python -I ${./university.py}";

  # stdin: eap-config, stdout: `mode` of it, one of
  #   p12  key and certificate as a PKCS12 NetworkManager can read
  #   ca   the CA chain
  #   env  EDUROAM_IDENTITY=..., the name in the certificate (`@realm` added
  #        to a bare one)
  # It fails unless the eap-config names `radius` as the RADIUS server.
  eapConvert =
    pkgs:
    { radius, realm }:
    pkgs.writeShellScript "university-eap" ''
      set -euo pipefail
      export PATH=${
        lib.makeBinPath [
          pkgs.coreutils
          pkgs.gnused
          pkgs.openssl
        ]
      }
      mode=$1
      xml=$(cat)
      eap() { ${python pkgs} eap "$1" ${lib.escapeShellArg radius} <<<"$xml"; }
      [ "$mode" != ca ] || { eap ca; exit; }
      dir=$(mktemp -d)
      trap 'rm -rf "$dir"' EXIT
      eap p12 >"$dir/in.p12"
      export P12PASS=$(eap pass)
      # geteduroam's PKCS12 is old (3DES, RC2), which OpenSSL 3 needs -legacy for
      case $mode in
        p12)
          openssl pkcs12 -legacy -in "$dir/in.p12" -nodes -passin env:P12PASS >"$dir/all.pem"
          openssl pkcs12 -export -in "$dir/all.pem" -passout pass:${p12Password}
          ;;
        env)
          openssl pkcs12 -legacy -in "$dir/in.p12" -nokeys -clcerts -passin env:P12PASS >"$dir/cert.pem"
          cn=$(openssl x509 -in "$dir/cert.pem" -noout -subject -nameopt RFC2253 | sed -n 's/^subject=.*CN=\([^,]*\).*/\1/p')
          [ -n "$cn" ] || { echo "no CN in the certificate" >&2; exit 1; }
          [[ $cn == *@* ]] || cn=$cn@${lib.escapeShellArg realm}
          echo "EDUROAM_IDENTITY=$cn"
          ;;
        *) echo "unknown mode $mode" >&2; exit 1 ;;
      esac
    '';

  optionsModule =
    { lib, ... }:
    let
      str =
        description:
        lib.mkOption {
          type = lib.types.str;
          inherit description;
        };
    in
    {
      key = "modules/roles/university.nix";

      options.university = {
        eduroam = {
          geteduroamUrl = str "The university's geteduroam (letswifi) server, e.g. `https://geteduroam.example.org/`.";
          radiusServerName = str "Name of the RADIUS server the eap-config must name and the server's certificate must match.";
          realm = str "Added as `@<realm>` to a certificate name without one, for the EAP identity.";
        };
        vpn = {
          baseUrl = str "The university's eduVPN server, e.g. `https://eduvpn.example.org/`.";
          protocol = lib.mkOption {
            type = lib.types.enum [
              "openvpn"
              "wireguard"
            ];
            default = "openvpn";
            description = ''
              What the eduVPN profile is asked for. The server frees the address
              of a WireGuard config that an eduVPN app has not been seen using for
              72 hours (`appGoneInterval`), which would silently kill the tunnel
              after a long weekend; OpenVPN has no such address. Changing it needs
              `agenix generate -f -t uni-vpn`.
            '';
          };
          routes = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            example = [ "192.0.2.0/24" ];
            description = ''
              What goes through the tunnel. It is written into the VPN secret by
              `agenix generate`, so a change needs `agenix generate -f -t uni-vpn`.
              ponytail: addresses only; the university's names that exist only
              on its own DNS server do not resolve through the tunnel.
            '';
          };
        };
        share = {
          server = str "The SMB server.";
          name = str "Name of the share on `university.share.server`.";
          mountPoint = lib.mkOption { type = lib.types.path; };
          user = str "Owner of the files on the mount.";
        };
      };
    };
in
{
  perSystem =
    { pkgs, ... }:
    let
      convert = eapConvert pkgs {
        radius = "radius.example.org";
        realm = "example.org";
      };
    in
    {
      checks.university =
        pkgs.runCommand "check-university"
          {
            nativeBuildInputs = [
              pkgs.openssl
              pkgs.python3
            ];
          }
          ''
            set -euo pipefail
            # an eap-config like letswifi's, with the old PKCS12 of geteduroam
            openssl req -x509 -newkey rsa:2048 -nodes -subj /CN=ca -days 2 -keyout ca.key -out ca.pem 2>/dev/null
            openssl req -newkey rsa:2048 -nodes -subj /CN=abc123 -keyout c.key -out c.csr 2>/dev/null
            openssl x509 -req -in c.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 2 -out c.pem 2>/dev/null
            openssl pkcs12 -export -legacy -in c.pem -inkey c.key -passout pass:fixture -out in.p12
            cat >eap.xml <<EOF
            <EAPIdentityProvider><AuthenticationMethods><AuthenticationMethod>
            <ServerSideCredential><CA format="X.509" encoding="base64">$(openssl x509 -in ca.pem -outform DER | base64 -w0)</CA><ServerID>radius.example.org</ServerID></ServerSideCredential>
            <ClientSideCredential><ClientCertificate format="PKCS12" encoding="base64">$(base64 -w0 in.p12)</ClientCertificate><Passphrase>fixture</Passphrase></ClientSideCredential>
            </AuthenticationMethod></AuthenticationMethods></EAPIdentityProvider>
            EOF
            ${convert} p12 <eap.xml >out.p12
            ${convert} ca <eap.xml >ca.out
            ${convert} env <eap.xml >env.out
            # a bare name gets the realm
            test "$(cat env.out)" = EDUROAM_IDENTITY=abc123@example.org
            grep -q 'BEGIN CERTIFICATE' ca.out
            openssl pkcs12 -in out.p12 -nokeys -passin pass:${p12Password} | grep -q 'BEGIN CERTIFICATE'
            openssl pkcs12 -in out.p12 -nocerts -nodes -passin pass:${p12Password} | grep -q 'PRIVATE KEY'

            python -I - <<'EOF'
            import importlib.util
            s = importlib.util.spec_from_file_location("u", "${./university.py}")
            u = importlib.util.module_from_spec(s)
            s.loader.exec_module(u)
            wg = "[Interface]\nAddress = 10.0.0.2/24\nDNS = 9.9.9.9\n\n[Peer]\nPublicKey = k\nAllowedIPs = 0.0.0.0/0, ::/0\nEndpoint = e:51820\n"
            assert u.wg_config(wg, "PRIV", ["1.2.3.0/28"]) == "[Interface]\nPrivateKey = PRIV\nAddress = 10.0.0.2/24\n\n[Peer]\nPublicKey = k\nAllowedIPs = 1.2.3.0/28\nEndpoint = e:51820\n"
            assert u.ovpn_config("client\nredirect-gateway def1\nremote x\n", ["1.2.3.0/28", "5.6.7.8/32"]) == "client\nremote x\nroute-nopull\npull-filter ignore redirect-gateway\nroute 1.2.3.0 255.255.255.240\nroute 5.6.7.8 255.255.255.255\n"
            try:
                u.wg_config(wg.replace("e:51820", "9.9.1.1:51820"), "PRIV", ["9.9.0.0/16"])
            except SystemExit:
                pass
            else:
                raise AssertionError("an endpoint inside the routes was accepted")
            xml = open("eap.xml").read()
            assert u.eap("ca", xml, "radius.example.org").startswith(b"-----BEGIN")
            try:
                u.eap("ca", xml, "radius.evil.org")
            except SystemExit:
                pass
            else:
                raise AssertionError("a foreign RADIUS server was accepted")
            EOF
            touch $out
          '';
    };

  flake.modules.nixos.university =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.university;
      host = config.host-context.hostName;
      secret = part: "uni-${host}-${part}";
      secrets = config.age.secrets;
      convert =
        pkgs:
        eapConvert pkgs {
          radius = cfg.eduroam.radiusServerName;
          inherit (cfg.eduroam) realm;
        };

      # wpa_supplicant runs as its own user in a root of /run/wpa_supplicant
      # with only /etc/wpa_supplicant of ours bound in: /run/agenix is not
      # there. NetworkManager hands it these two files by path, so agenix
      # writes them in place (a symlink into /run/agenix.d would dangle in the
      # sandbox). ponytail: they live on the root fs, which impermanence wipes
      # at boot; agenix writes them again on activation.
      forSupplicant = name: {
        path = "/etc/wpa_supplicant/${name}";
        symlink = false;
        owner = "wpa_supplicant";
      };

      # what comes out of the eap-config, which itself is only an input
      derived = mode: {
        mode = "0400";
        generator = {
          dependencies = [ secrets.${secret "eap"} ];
          tags = [
            "uni"
            "uni-eduroam"
          ];
          script =
            {
              pkgs,
              lib,
              decrypt,
              deps,
              ...
            }:
            ''
              ${decrypt} ${lib.escapeShellArg (lib.head deps).file} | ${convert pkgs} ${mode}
            '';
        };
      };
    in
    {
      imports = [ optionsModule ];

      age.secrets = {
        ${secret "eap"} = {
          intermediary = true;
          generator = {
            tags = [
              "uni"
              "uni-eduroam"
            ];
            script =
              { lib, pkgs, ... }: "${python pkgs} eduroam ${lib.escapeShellArg cfg.eduroam.geteduroamUrl}";
          };
        };
        ${secret "eduroam-p12"} = derived "p12" // forSupplicant (secret "eduroam-p12");
        ${secret "eduroam-ca"} = derived "ca" // forSupplicant (secret "eduroam-ca");
        ${secret "eduroam-env"} = derived "env";

        ${secret "vpn"} = {
          mode = "0400";
          generator = {
            tags = [
              "uni"
              "uni-vpn"
            ];
            script =
              { lib, pkgs, ... }:
              ''
                export PATH=${pkgs.wireguard-tools}/bin:$PATH
                ${python pkgs} vpn ${lib.escapeShellArg cfg.vpn.baseUrl} ${lib.escapeShellArg (lib.concatStringsSep "," cfg.vpn.routes)} ${cfg.vpn.protocol}
              '';
          };
        };
      };

      networking.networkmanager.ensureProfiles = {
        environmentFiles = [ secrets.${secret "eduroam-env"}.path ];
        profiles.eduroam = {
          connection = {
            id = "eduroam";
            type = "wifi";
          };
          wifi = {
            mode = "infrastructure";
            ssid = "eduroam";
          };
          wifi-security.key-mgmt = "wpa-eap";
          "802-1x" = {
            eap = "tls";
            identity = "$EDUROAM_IDENTITY";
            client-cert = secrets.${secret "eduroam-p12"}.path;
            private-key = secrets.${secret "eduroam-p12"}.path;
            private-key-password = p12Password;
            private-key-password-flags = "0";
            ca-cert = secrets.${secret "eduroam-ca"}.path;
            domain-suffix-match = cfg.eduroam.radiusServerName;
          };
          ipv4.method = "auto";
          ipv6 = {
            method = "auto";
            addr-gen-mode = "stable-privacy";
          };
        };
      };

      # ponytail: no refusal of the LAN ports on this tunnel like workstation does
      # for the fleet's; the university network reaches them as it does on eduroam.
      networking.wg-quick.interfaces.eduvpn = lib.mkIf (cfg.vpn.protocol == "wireguard") {
        configFile = secrets.${secret "vpn"}.path;
        autostart = false;
      };
      services.openvpn.servers.eduvpn = lib.mkIf (cfg.vpn.protocol == "openvpn") {
        # the VPN server itself may be inside the routed block: without this
        # its packets would go into the tunnel
        config = ''
          config ${secrets.${secret "vpn"}.path}
          route remote_host 255.255.255.255 net_gateway
        '';
        autoStart = false;
      };
    };

  flake.modules.nixos.university-share =
    { config, lib, ... }:
    let
      cfg = config.university;
      credName = "uni-${config.host-context.hostName}-share";
      tunnel = if cfg.vpn.protocol == "wireguard" then "wg-quick-eduvpn" else "openvpn-eduvpn";
    in
    {
      imports = [ self.modules.nixos.university ];

      # made by hand: `agenix edit secrets/manual/${credName}.age`
      age.secrets.${credName}.rekeyFile = secretsDir + "/manual/${credName}.age";

      systemd.mounts = [
        {
          what = "//${cfg.share.server}/${cfg.share.name}";
          where = cfg.share.mountPoint;
          type = "cifs";
          options = "vers=3.0,credentials=${
            config.age.secrets.${credName}.path
          },uid=${cfg.share.user},_netdev";
          # wants, not requires: on campus the mount works without the tunnel
          wants = [
            "${tunnel}.service"
            "network-online.target"
          ];
          after = [
            "${tunnel}.service"
            "network-online.target"
          ];
          mountConfig.TimeoutSec = 30;
        }
      ];
      systemd.automounts = [
        {
          where = cfg.share.mountPoint;
          wantedBy = [ "multi-user.target" ];
          automountConfig.TimeoutIdleSec = 600;
        }
      ];
      boot.supportedFilesystems.cifs = true;
    };
}
