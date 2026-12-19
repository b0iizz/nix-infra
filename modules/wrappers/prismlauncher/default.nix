# Prism Launcher (Minecraft), wrapped (modules/wrappers/modules.nix). nixpkgs'
# package brings the Java versions Minecraft needs. Prism writes its settings
# itself, so the wrapper renders none; it only keeps the launcher's folder
# (accounts, instances, worlds) across reboots.
#
# Installed by the `gaming` role (modules/roles/gaming.nix).
{ self, lib, ... }:
{
  flake.wrappers.prismlauncher =
    { wlib, pkgs, ... }:
    {
      imports = [
        wlib.modules.default
        self.modules.wrapper.default
      ];
      package = lib.mkDefault pkgs.prismlauncher;
      persist.directories = [ ".local/share/PrismLauncher" ];
    };
}
