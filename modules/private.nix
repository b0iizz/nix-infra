# The private half of the fleet: people and site data live in the private
# repo github:b0iizz/nix-private (cloned to ~/Projects/nix-private), input
# `private`. Its `default.nix` is a flake-parts module imported here, which sets
# the options public modules declare (`registry.users`, `registry.secretIds`,
# `registry.hosts.<host>.modules`, ...). This repo is public and names nobody.
#
# Try a change of nix-private before pushing it:
#
#   nix flake check --no-build --override-input private path:$HOME/Projects/nix-private
#
# then push it and `nix flake update private` here.
#
# `checks.public-tree` fails if a name of `registry.users` or
# `registry.secretIds` appears as a word in this repo's files or file names.
{
  config,
  lib,
  self,
  withInputs,
  ...
}:
let
  names = lib.unique (lib.attrNames config.registry.users ++ lib.attrNames config.registry.secretIds);
in
{
  imports = [
    (withInputs {
      private = {
        url = "git+ssh://git@github.com/b0iizz/nix-private.git";
        flake = false;
      };
    } ({ inputs, ... }: { imports = [ "${inputs.private}/default.nix" ]; }))
  ];

  options.registry.secretIds = lib.mkOption {
    type = lib.types.attrsOf (lib.types.strMatching "[a-z0-9]{8}");
    default = { };
    example = {
      alice = "k3f9x2q1";
    };
    description = ''
      A random id per person, used instead of the name in secret names
      (`user-hash-<host>-<id>`, `copyparty-<host>-<id>`, ...), which are
      public. Random, as a hash of a first name is undone by a list of names.
      Read it as `config.registry.secretIds.''${name} or name`.
    '';
  };

  config.perSystem =
    { pkgs, ... }:
    {
      checks.public-tree = pkgs.runCommand "check-public-tree" { } ''
        cd ${self}
        printf '%s\n' ${lib.escapeShellArgs names} >$TMPDIR/names
        if [ -s $TMPDIR/names ]; then
          if grep -rIliwF -f $TMPDIR/names . || find . | grep -iwF -f $TMPDIR/names; then
            echo "a name from nix-private is in the public tree (files above)" >&2
            exit 1
          fi
        fi
        touch $out
      '';
    };
}
