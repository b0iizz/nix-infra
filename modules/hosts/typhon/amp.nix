# AMP (CubeCoders' game server panel) on typhon, in mitchtalmadge's
# amp-dockerized image, at http://192.168.178.24:8080. AMP keeps its own state:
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
# Added to registry.hosts.typhon.modules.
{
  registry.hosts.typhon.modules = [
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
        # web UI; Minecraft (four servers); Satisfactory; ARK
        allowedTCPPorts = [
          8080
          7777
          8888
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
