# Power management of a machine on battery: power profiles, upower, no ssh
# from foreign networks, and suspend-then-hibernate on lid close where there
# is a hibernation image. Next to `workstation`:
#
#   roles = [ "workstation" "laptop" ];
#
# On a host with `disko-root-impermanence` it keeps the power profile and the
# battery history.
{ self, ... }:
{
  flake.modules.nixos.laptop =
    { config, lib, ... }:
    {
      imports = [ self.modules.nixos.persist ];

      services.power-profiles-daemon.enable = true;
      services.upower.enable = true;

      # a laptop is not a server: no ssh from the café network
      services.openssh.openFirewall = lib.mkDefault false;

      # a suspended laptop with an empty battery loses its session, so it
      # moves to the hibernation image after an hour (where there is one)
      services.logind.settings.Login.HandleLidSwitch = lib.mkIf (config.boot.resumeDevice != "") (
        lib.mkDefault "suspend-then-hibernate"
      );
      systemd.sleep.settings.Sleep.HibernateDelaySec = lib.mkDefault "1h";

      persist.directories = [
        "/var/lib/power-profiles-daemon"
        "/var/lib/upower"
      ];
    };
}
