# Feature: state a wrapped program keeps in the home directory, for every
# wrapper (part of `self.modules.wrapper.default`, modules/wrappers/modules.nix):
#
#   persist.directories   paths relative to $HOME, e.g. ".mozilla"
#   persist.files         likewise
#
# Handed on as `passthru.persist` of the package, which is only read on hosts
# with `disko-root-impermanence` (modules/impermanence.nix): it keeps them for
# every user that has the wrapper installed.
{ lib, ... }:
{
  flake.modules.wrapper.default =
    { config, ... }:
    {
      key = "modules/wrappers/persist.nix";
      options.persist = lib.genAttrs [ "directories" "files" ] (
        _:
        lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
        }
      );
      config.passthru.persist = { inherit (config.persist) directories files; };
    };
}
