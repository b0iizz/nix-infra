# AMP (CubeCoders' game server panel) on typhon, in mitchtalmadge's
# amp-dockerized image, at http://192.168.178.11:8080. AMP keeps its own state:
# its home (ADS01, instances.json, Satisfactory's saves in .config) is
# /media/data/amp-home, the instances are /media/data/amp/<name>, both on the
# RAID and both mounted at the paths instances.json names. The image updates
# AMP itself at every start.
#
# Host networking: no port list to keep in step with the instances, and AMP
# sees the NIC's MAC address, which its licence is bound to (a bridged
# container gets a new one per start). The files belong to uid 1001, `amp`
# here as on Ubuntu before.
#
# Public through phoebe (modules/public-proxy/): ARK's game port, UDP 7777, as
# ark.grebe-online.com, and Minecraft's TCP 25565-25570 at mc.grebe-online.com,
# 25565 found by its SRV record, the others by port. The web UI and RCON stay
# on the LAN and the hub.
#
# Added to registry.hosts.typhon.modules.
{ lib, ... }:
{
  registry.hosts.typhon.modules = [
    {
      # one service per port, the proxy forwards no ranges; 25565 owns the
      # name, its A record covers the others
      publicProxy.expose = {
        ark = {
          protocol = "udp";
          zone = "grebe-online.com";
          subdomain = "ark";
          port = 7777;
        };
      }
      // lib.genAttrs' (lib.range 25565 25570) (
        port:
        lib.nameValuePair "minecraft-${toString port}" (
          {
            protocol = "tcp";
            inherit port;
          }
          // lib.optionalAttrs (port == 25565) {
            zone = "grebe-online.com";
            subdomain = "mc";
            dns.srv.service = "minecraft";
          }
        )
      );
    }
    {
      virtualisation.docker.enable = true;
      virtualisation.oci-containers.backend = "docker";
      virtualisation.oci-containers.containers.amp = {
        image = "mitchtalmadge/amp-dockerized:v31";
        volumes = [
          "/media/data/amp-home:/home/amp"
          "/media/data/amp:/media/data/amp"
        ];
        environment = {
          UID = "1001";
          GID = "1001";
          TZ = "Europe/Berlin";
        };
        extraOptions = [ "--network=host" ];
      };
      # Without the RAID, docker would create empty folders on the wiped root
      # and AMP would start over in them.
      systemd.services.docker-amp.unitConfig.RequiresMountsFor = [ "/media/data" ];

      users.users.amp = {
        isSystemUser = true;
        uid = 1001;
        group = "amp";
      };
      users.groups.amp.gid = 1001;

      # the image (2 GB) and docker's state, not pulled again every boot
      persist.directories = [ "/var/lib/docker" ];

      networking.firewall = {
        # web UI; Minecraft (four servers); Satisfactory (UDP and TCP 7778,
        # TCP 8889 as its instance sets them); ARK (UDP 7777)
        allowedTCPPorts = [
          8080
          7778
          8889
        ];
        allowedTCPPortRanges = [
          {
            from = 25565;
            to = 25568;
          }
        ];
        allowedUDPPorts = [ 27015 ];
        allowedUDPPortRanges = [
          {
            from = 25565;
            to = 25568;
          }
          {
            from = 7777;
            to = 7778;
          }
        ];
      };
    }
  ];
}
