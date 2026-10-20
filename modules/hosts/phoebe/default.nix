# Gateway VPS (IONOS, 1 vCPU, 1.8 GiB RAM, public IPv4 and IPv6): the one
# public address of the fleet.
#
# - Hub of the `hub` WireGuard network (hub and spoke) at wg.greb.es: atlas
#   and prometheus dial it and reach each other through it.
# - Gateway of the proxy's own `edge` tunnel: terminates TLS (Let's Encrypt,
#   DNS-01 through Cloudflare, records not proxied) and reverse proxies what
#   origins `publicProxy.expose`, e.g. nas.grebes.net for copyparty on atlas.
# - Keeps the Cloudflare records of all this up to date.
# - Bans, rate limits and filters forwarding as the `public-facing` role
#   (modules/roles/public-facing.nix).
#
# The publicProxy and wireguard settings are for the whole flake; see
# modules/public-proxy/module.nix and modules/wireguard.nix. Secrets (agenix
# edit, then agenix rekey -a):
#   secrets/public-proxy/cloudflare-dns-token.age   record sync
#   secrets/public-proxy/cloudflare-acme-token.age  DNS-01 challenge
# plus `agenix generate` for the WireGuard keys (edge and hub networks).
#
# Disks: root on ext4 with swap, no LUKS (a VPS has to boot unattended).
{ config, lib, ... }:
let
  hubEndpoint = "wg.greb.es";
  address = {
    ipv4 = "87.106.233.164";
    ipv6 = "2a02:2479:db:ce00::1";
  };
in
{
  publicProxy = {
    zones."greb.es" = { };
    zones."grebes.net" = { };
    defaultZone = "greb.es";

    gateways.phoebe = address;
    origins = [ "atlas" ];

    tls.acme.challenge = "dns";
    # the provider's resolver kept answering "no such name" for the challenge
    # record that Cloudflare, 1.1.1.1 and 8.8.8.8 all returned
    tls.acme.dnsResolver = "1.1.1.1:53";
    dns.enable = true;

    extraRecords = [
      {
        name = hubEndpoint;
        type = "A";
        content = address.ipv4;
      }
      {
        name = hubEndpoint;
        type = "AAAA";
        content = address.ipv6;
      }
    ];
  };

  # Every machine of the fleet, reachable from every other through phoebe.
  # Separate from the proxy's `edge` tunnel (10.77.0.0/24, UDP 51820), which
  # only carries what the gateway publishes.
  wireguard.networks.hub = {
    topology = "hub-and-spoke";
    hub = "phoebe";
    ipv4 = "10.10.0.0/24";
    port = 51821;
    # the laptop roams: on a carrier-grade NAT (2026-10-12) only ~1290-byte
    # packets got through and ssh hung in key exchange; 1280 fits any path
    mtu = 1280;
    members = {
      phoebe.endpoint = hubEndpoint;
      atlas = { };
      prometheus = { };
    };
  };

  registry.hosts.phoebe = {
    path = ./.;
    stateVersion = "26.11";
    roles = [
      "disko-root-ext4"
      "public-facing"
    ];
    # its public address, else through its own hub
    deploy.targetHosts = [
      address.ipv4
      (lib.head config.wireguard.resolved.hub.members.phoebe.addresses)
    ];
    provision.targetUser = "root";
    provision.targetHost = address.ipv4;

    modules = [
      {
        boot.loader.systemd-boot.enable = true;
        # a VPS has no persistent firmware variables to rely on
        boot.loader.efi.canTouchEfiVariables = false;

        # the hop to atlas loses 1-5% of its packets (2026-10-13): Cubic
        # stays under 1 MB/s there, BBR does not back off for random loss
        boot.kernelModules = [ "tcp_bbr" ];
        boot.kernel.sysctl = {
          "net.core.default_qdisc" = "fq";
          "net.ipv4.tcp_congestion_control" = "bbr";
        };

        # thebeast reaches atlas through here (role `ingest`): a login that
        # can forward to atlas's hub address, port 22, and do nothing else
        users.groups.ingest-jump = { };
        users.users.ingest-jump = {
          isSystemUser = true;
          group = "ingest-jump";
          shell = "/run/current-system/sw/bin/nologin";
          openssh.authorizedKeys.keys =
            let
              pub = ../atlas/ingest.pub;
            in
            lib.optional (builtins.pathExists pub) (
              ''restrict,port-forwarding,permitopen="${lib.head config.wireguard.resolved.hub.members.atlas.addresses}:22" ''
              + lib.fileContents pub
            );
        };

        # The captive portal check of the laptop's browser (firefox wrapper,
        # `captivedetect.canonicalURL`): plain HTTP to an unknown host name,
        # here wg.greb.es, which only the catch-all vhost answers.
        services.nginx.virtualHosts."_".locations."= /success.txt".extraConfig = ''
          default_type text/plain;
          return 200 "success\n";
        '';

        # 1.8 GiB of RAM and nginx: some swap on disk, zram in front of it
        disko-layouts.swap.size = "2GiB";
        zramSwap.enable = true;

        # the provider hands out the IPv4 and IPv6 address by DHCP
        networking.useDHCP = true;
        networking.useNetworkd = true;
      }
    ];
  };
}
