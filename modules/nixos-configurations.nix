{
  lib,
  config,
  inputs,
  ...
}:
let
  inherit (lib)
    attrNames
    attrValues
    getAttrs
    subtractLists
    ;

  resolveRoles =
    host:
    let
      modules = config.flake.modules.nixos or { };
      available = attrNames modules;
      missing = subtractLists available host.roles;
    in
    lib.throwIf (missing != [ ])
      "host '${host.hostName}': unknown role(s) ${toString missing}; available are ${toString available}"
      (attrValues (getAttrs host.roles modules));

  contextModule = host: {
    options.host-context = lib.mkOption {
      type = lib.types.raw;
      readOnly = true;
    };

    config = {
      host-context = host;
      networking.hostName = host.hostName;
      nixpkgs.hostPlatform = host.system;
      system.stateVersion = host.stateVersion;
      hardware.facter.reportPath = lib.mkIf (host.facter.reportPath != null) host.facter.reportPath;
      users.users.root.openssh.authorizedKeys.keys = config.registry.rootKeys;
      assertions = [
        {
          assertion = config.registry.rootKeys != [ ];
          message = "no key can log in as root: generate an admin's key (`agenix generate`)";
        }
      ];
    };
  };

  collectHostModules =
    host:
    [
      (contextModule host)
      (config.flake.modules.nixos.base or { })
    ]
    ++ (resolveRoles host)
    ++ host.modules;
in
{
  flake.nixosConfigurations = lib.mapAttrs (
    _name: host:
    inputs.nixpkgs.lib.nixosSystem {
      modules = collectHostModules host;
    }
  ) config.registry.hosts;
}
