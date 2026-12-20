# What a machine someone sits at needs, whatever compositor it runs: UEFI boot,
# NetworkManager, removable media, file sharing and the home directories that
# matter. Nothing in it is specific to a model or a person; power management
# on battery is `laptop` (laptop.nix).
#
#   roles = [ "workstation" "desktop" "greeter" ];
#
# Every account of `registry.users` joins the groups in `users.accountGroups`
# below: the ones this role creates (`networkmanager`) or NixOS always has.
#
# On a host with `disko-root-impermanence` it keeps the saved networks, paired
# devices and the home directories below; more are added through `persist.*`.
{ self, lib, ... }:
{
  flake.modules.nixos.workstation =
    {
      config,
      pkgs,
      ...
    }:
    {
      imports = [ self.modules.nixos.persist ];

      users.accountGroups = [
        "networkmanager"
        "audio"
        "video"
        "dialout"
      ];

      boot.loader.systemd-boot.enable = lib.mkDefault true;
      # every generation puts its kernel and initrd (~70 MB) on the 1 GiB ESP
      boot.loader.systemd-boot.configurationLimit = lib.mkDefault 10;
      boot.loader.efi.canTouchEfiVariables = lib.mkDefault true;

      nix.gc = {
        automatic = lib.mkDefault true;
        dates = lib.mkDefault "weekly";
        options = lib.mkDefault "--delete-older-than 30d";
      };

      # known_hosts lives in a directory of its own: `ssh-keygen -R` replaces
      # the file by renaming over it, which a bind-mounted file refuses
      programs.ssh.extraConfig = "UserKnownHostsFile %d/.local/share/ssh/known_hosts";

      networking.networkmanager = {
        enable = true;
        plugins = [ pkgs.networkmanager-openvpn ];
      };
      # NetworkManager does DHCP itself; facter's dhcpcd on the same interface
      # fights it for the DHCPv6 port
      hardware.facter.detected.dhcp.enable = false;

      services.gvfs.enable = true;
      programs.localsend.enable = true;

      # The ports opened for the LAN (LocalSend, Steam, mDNS, ...) stay shut to
      # the fleet's WireGuard tunnels: a broken-into server must not reach them.
      # A port opened on the tunnel itself (`networking.firewall.interfaces`)
      # leaves that tunnel alone.
      # ponytail: iptables only; with networking.nftables this needs a table of its own
      networking.firewall.extraCommands = lib.concatMapStrings (
        i:
        lib.optionalString (!(config.networking.firewall.interfaces ? ${i})) ''
          ip46tables -I nixos-fw -i ${i} -m conntrack --ctstate NEW -j nixos-fw-refuse
        ''
      ) (lib.attrNames config.networking.wireguard.interfaces);

      persist = {
        directories = [
          "/var/lib/NetworkManager"
          "/etc/NetworkManager/system-connections"
          # backlight and rfkill state, timers that catch up after a reboot
          "/var/lib/systemd/backlight"
          "/var/lib/systemd/rfkill"
          "/var/lib/systemd/timers"
        ]
        ++ lib.optional config.hardware.bluetooth.enable "/var/lib/bluetooth"
        # enrolled fingerprints (some hardware profiles turn the daemon on)
        ++ lib.optional config.services.fprintd.enable "/var/lib/fprint";

        home.directories = [
          "Documents"
          "Downloads"
          "Pictures"
          "Videos"
          "Music"
          ".local/share/ssh" # known_hosts
          # evaluation and download caches, or the first deploy after
          # every boot starts from scratch; trusted flake settings
          ".cache/nix"
          ".local/share/nix"
        ];
      };
    };
}
