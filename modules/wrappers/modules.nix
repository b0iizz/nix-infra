# `perSystem.wrapperModules.<name>`: a wrapper built by nix-wrapper-modules
# (github:nix-community/nix-wrapper-modules), exposed as `packages.<name>`.
# The new engine; it lives next to the infuse one (base.nix) until every
# wrapper is ported (REFACTOR.md, S10).
#
#   perSystem = { pkgs, ... }: {
#     wrapperModules.hello = { config, pkgs, ... }: {
#       package = pkgs.hello;
#       flags."--greeting" = "hi";
#       constructFiles.conf = { relPath = "etc/hello.conf"; content = "..."; };
#       env.HELLO_CONFIG = config.constructFiles.conf.path;
#       persist.directories = [ ".local/share/hello" ];
#     };
#   };
#
# Each one is evaluated with `wlib.modules.default` (env, flags, runShell,
# runtimePkgs, constructFiles, wrapperVariants, ...; see its docs) and the
# features every wrapper gets, `flake.modules.wrapper.default` (theme.nix,
# persist.nix). Wrappers are shell scripts (`wrapperImplementation = "shell"`)
# unless a module says otherwise, so `$HOME` in `env` stays literal: expand it
# in `runShell`, or give that entry `esc-fn = wlib.escapeShellArgWithEnv`. `wrapper.override` and `.overrideAttrs` act on the package,
# `wrapper.wrap { ... }` adds a module to the wrapper itself.
#
# `self.lib.wlib` is upstream's lib outside the wrappers, for NixOS options
# that must merge like a wrapper's (modules/wrappers/niri).
{
  withInputs,
  self,
  lib,
  flake-parts-lib,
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
    { inputs, ... }:
    let
      wlib = inputs.nix-wrapper-modules.lib;
    in
    {
      config.flake.lib.wlib = wlib;

      options.perSystem = flake-parts-lib.mkPerSystemOption {
        options.wrapperModules = lib.mkOption {
          type = lib.types.lazyAttrsOf lib.types.deferredModule;
          default = { };
          description = "Wrapper name to its nix-wrapper-modules module.";
        };
      };

      config.perSystem =
        { config, pkgs, ... }:
        {
          packages = lib.mapAttrs (
            _: module:
            wlib.evalPackage [
              wlib.modules.default
              self.modules.wrapper.default
              {
                inherit pkgs;
                wrapperImplementation = lib.mkDefault "shell";
                # as the old engine: every output mirrored would fetch `debug` to build
                outputs = lib.mkDefault [ "out" ];
              }
              module
            ]
          ) config.wrapperModules;
        };
    }
  )
