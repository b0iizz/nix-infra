# Helpers for checks. A check is one of three kinds (see CLAUDE.md):
#
#   unit   `self.lib.unitCheck pkgs "<name>" tests`: `lib.runTests` entries,
#          failing at eval time, so `nix flake check --no-build` reports them
#   build  a `runCommand` that runs or reads built files: `checks.<area>[-<aspect>]`
#   VM     `pkgs.testers.runNixOSTest`, as `packages.vm-<name>` (modules/vm-test.nix)
#
# `self.lib.testHost { system; roles; extra; }` evaluates a bare NixOS system
# with the named roles of `self.modules.nixos`, for tests that need a host but
# not one of the fleet. `fails x` is true when evaluating x throws.
{
  lib,
  self,
  inputs,
  ...
}:
{
  flake.lib = {
    fails = x: !(builtins.tryEval (builtins.deepSeq x x)).success;

    unitCheck =
      pkgs: name: tests:
      let
        failed = lib.runTests tests;
      in
      if failed == [ ] then
        pkgs.runCommand "check-${name}" { } "touch $out"
      else
        throw "checks.${name} failed:\n${lib.generators.toPretty { } failed}";

    testHost =
      {
        system,
        roles,
        extra ? { },
      }:
      (inputs.nixpkgs.lib.nixosSystem {
        modules = [
          extra
          {
            nixpkgs.hostPlatform = system;
            fileSystems."/" = {
              device = "none";
              fsType = "tmpfs";
            };
            boot.loader.grub.enable = false;
            system.stateVersion = "26.05";
            users.users.alice.isNormalUser = true;
          }
        ]
        ++ map (r: self.modules.nixos.${r}) roles;
      }).config;
  };
}
