# Wrapped programs on nix-wrapper-modules
# (github:nix-community/nix-wrapper-modules), through its own flake-parts
# module: `flake.wrappers.<name>` is a wrapper module, built for every system
# as `packages.<name>`, importable by other wrappers as
# `self.wrapperModules.<name>`, and installable in NixOS:
#
#   flake.wrappers.hello = { config, wlib, pkgs, ... }: {
#     imports = [ wlib.modules.default self.modules.wrapper.default ];
#     package = pkgs.hello;
#     flags."--greeting" = "hi";
#     constructFiles.conf = { relPath = "etc/hello.conf"; content = "..."; };
#     env.HELLO_CONFIG = config.constructFiles.conf.path;
#     persist.directories = [ ".local/share/hello" ];
#   };
#
#   # a role: the option `wrappers.hello` is the wrapper module itself, built
#   # with the host's pkgs; `enable` installs it
#   flake.modules.nixos.hello = {
#     imports = [ self.wrappers.hello.install ];
#     wrappers.hello = { enable = true; flags."--greeting" = "moin"; };
#   };
#
# `wlib.modules.default` (env, flags, runShell, runtimePkgs, constructFiles,
# wrapperVariants, ...) comes with upstream's program modules
# (`wlib.wrapperModules.<x>`); a module of our own imports it. Every wrapper
# imports `self.modules.wrapper.default`: theme.nix, persist.nix and the
# defaults below. Its parts carry a `key`, as a variant imports its base
# wrapper and so the defaults twice.
#
# Wrappers are shell scripts (`wrapperImplementation = "shell"`), so `$HOME`
# in `env` stays literal: expand it in `runShell`, or give that entry
# `esc-fn = wlib.escapeShellArgWithEnv`. `wrapper.override` and
# `.overrideAttrs` act on the package (`overrides`), `wrapper.wrap { ... }`
# adds a module to the wrapper itself.
#
# `.install` declares no `key`: import it in one aspect only, or in one that
# has a key (a second import declares `wrappers.<name>` twice).
{
  withInputs,
  ...
}:
withInputs
  {
    nix-wrapper-modules = {
      url = "github:nix-community/nix-wrapper-modules";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  }
  (
    { inputs, lib, ... }:
    {
      imports = [ inputs.nix-wrapper-modules.flakeModules.wrappers ];

      flake.modules.wrapper.default = {
        key = "modules/wrappers/modules.nix#default";
        wrapperImplementation = lib.mkDefault "shell";
        # every output mirrored would fetch `debug` to build
        outputs = lib.mkDefault [ "out" ];
      };
    }
  )
