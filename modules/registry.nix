{
  lib,
  config,
  self,
  ...
}:
let
  inherit (lib)
    mkOption
    types
    importJSON
    fileContents
    ;
  rcfg = config.registry;

  hostSubmodule = types.submodule (
    { name, config, ... }:
    {
      options = {

        path = mkOption {
          type = types.path;
          description = ''
            Directory holding this hosts out-of-band state: The facter
            report, the public host key, host-local definitions. Should
            always be `./.` from wherever this option is defined.
          '';
        };

        hostName = mkOption {
          type = types.str;
          default = name;
        };

        system = mkOption {
          type = types.raw;
          default = rcfg.defaultSystem;
        };

        stateVersion = mkOption {
          type = types.str;
          default = lib.trivial.release;
        };

        roles = mkOption {
          type = types.listOf types.str;
          default = [ ];
          example = [ "server" ];
          description = ''
            Names resolved against `flake.modules.nixos.<name>`
          '';
        };

        modules = mkOption {
          type = types.listOf types.deferredModule;
          default = [ ];
          description = "Host specific NixOS modules";
        };

        # Read-only: the provision and host-keys CLIs write these files at
        # exactly these paths, so a different value would split the two.
        facter = {

          reportPath = mkOption {
            type = types.nullOr types.path;
            readOnly = true;
            default =
              if builtins.pathExists (config.path + "/facter.json") then config.path + "/facter.json" else null;
            description = "`<path>/facter.json` if it exists (written by `provision facter`).";
          };

          report = mkOption {
            type = types.nullOr types.raw;
            readOnly = true;
            default = if config.facter.reportPath != null then (importJSON config.facter.reportPath) else null;
          };

          detected = mkOption {
            type = types.bool;
            readOnly = true;
            default = config.facter.report != null;
          };

        };

        hostkey = {

          publicKeyFile = mkOption {
            type = types.nullOr types.path;
            readOnly = true;
            default =
              if builtins.pathExists (config.path + "/host.pub") then config.path + "/host.pub" else null;
            description = "`<path>/host.pub` if it exists (written by `host-keys generate`).";
          };

          publicKey = mkOption {
            type = types.nullOr types.str;
            readOnly = true;
            default =
              if config.hostkey.publicKeyFile != null then fileContents config.hostkey.publicKeyFile else null;
          };

          privateKeyFile = mkOption {
            type = types.path;
            default = rcfg.hostKeysDir + "/${name}.age";
          };

          # The host's post-quantum age identity (`age-keygen -pq`): what agenix
          # decrypts with once it exists; the ssh key above is for sshd only.
          agePublicKeyFile = mkOption {
            type = types.nullOr types.path;
            readOnly = true;
            default =
              if builtins.pathExists (config.path + "/host-age.pub") then config.path + "/host-age.pub" else null;
            description = "`<path>/host-age.pub` if it exists (written by `host-keys generate`).";
          };

          agePublicKey = mkOption {
            type = types.nullOr types.str;
            readOnly = true;
            default =
              if config.hostkey.agePublicKeyFile != null then
                fileContents config.hostkey.agePublicKeyFile
              else
                null;
          };

          agePrivateKeyFile = mkOption {
            type = types.path;
            default = rcfg.hostKeysDir + "/${name}-age.age";
          };

        };

        deploy = {

          groups = mkOption {
            type = types.listOf types.str;
            default = [ ];
          };

          targetHosts = mkOption {
            type = types.listOf types.str;
            default = [ ];
            description = ''
              Hostnames or addresses reachable over SSH from the operator,
              in order of preference: `deploy` and `host-keys` take the first
              that takes a login with the host's key.

              `[ ]` means this host is only ever deployed from itself:
              In that case `deploy` runs `nixos-rebuild` locally with no
              `--target-host`.
            '';
          };

          targetUser = mkOption {
            type = types.str;
            default = "root";
            description = ''
              SSH user. Anything other than `root` makes `deploy` pass
              `nixos-rebuild` it's remote sudo flag.
            '';
          };

          sshOpts = mkOption {
            type = types.listOf types.str;
            default = rcfg.defaultSshOpts;
          };

          buildOnTarget = mkOption {
            type = types.bool;
            default = false;
          };

        };

        provision = {

          method = mkOption {
            type = types.enum [
              "remote"
              "local"
            ];
            default = "remote";
          };

          kexec = mkOption {
            type = types.bool;
            default = true;
            description = ''
              Try to boot every machine into an installer that isn't
              already in one using kexec.
            '';
          };

          targetHost = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = ''
              Hostname or address reachable over SSH from the operator
              during installation.
            '';
          };

          targetUser = mkOption {
            type = types.str;
            default = "root";
          };

        };

      };
    }
  );
in
{

  options.registry = {

    defaultSystem = mkOption {
      type = types.raw;
      default = "x86_64-linux";
    };

    defaultSshOpts = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [
        "-p"
        "2222"
      ];
      description = "Extra ssh arguments for deploy and host-keys.";
    };

    secretsDir = mkOption {
      type = types.path;
      default = self + "/secrets";
      description = "Directory containing all commited cyphertext.";
    };

    hostKeysDir = mkOption {
      type = types.path;
      default = rcfg.secretsDir + "/host-keys";
    };

    hosts = mkOption {
      type = types.attrsOf hostSubmodule;
      default = { };
    };

  };

}
