# A development machine: git and neovim (wrapped, neovim as EDITOR), Claude Code,
# programs built for other distros (nix-ld). Toolchains come from per-project
# shells; ~/Projects exists on every host (modules/users.nix). Claude Code is
# unfree, so the role allows unfree packages (a host can still turn that off).
{ self, lib, ... }:
{
  flake.modules.nixos.programming =
    { config, pkgs, ... }:
    {
      imports = [
        self.modules.nixos.persist
        self.wrappers.git.install
      ];

      nixpkgs.config.allowUnfree = lib.mkDefault true;

      # the wrapper (modules/wrappers/git): defaults, and ~/.config/git kept;
      # `programs.git` installs it
      programs.git = {
        enable = true;
        package = lib.mkDefault config.wrappers.git.wrapper;
      };
      programs.nix-ld.enable = true;
      environment.systemPackages = [
        pkgs.claude-code
        self.packages.${pkgs.stdenv.hostPlatform.system}.neovim
      ];
      # over NixOS's mkDefault nano, as its own programs.neovim.defaultEditor does
      environment.variables.EDITOR = lib.mkOverride 900 "nvim";

      # ~/.claude.json would be a bind-mounted file, which Claude Code can't
      # replace when it saves; inside its config directory it is kept as is
      environment.variables.CLAUDE_CONFIG_DIR = "$HOME/.claude";
      persist.home.directories = [ ".claude" ];
    };
}
