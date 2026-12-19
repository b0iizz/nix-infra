# Feature: state a wrapped program keeps in the home directory.
#
#   passthru.persist.directories   paths relative to $HOME, e.g. ".mozilla"
#   passthru.persist.files         likewise
#
# Only read on hosts with `disko-root-impermanence` (modules/impermanence.nix),
# which keeps them for every user that has the wrapper installed.
#
# Wrappers on nix-wrapper-modules (modules.nix): the options
# `persist.directories` and `persist.files`, from
# `self.modules.wrapper.default`, handed on as the same `passthru.persist`.
# The infuse engine (neovim) sets `passthru.persist` itself until REFACTOR.md S10.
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

  perSystem.wrapperExtensions = lib.mkOrder 110 [
    {
      passthru.persist = {
        directories = _: [ ];
        files = _: [ ];
      };
    }
  ];
}
