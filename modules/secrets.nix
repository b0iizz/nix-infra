# Secrets: agenix with agenix-rekey, imported into every host by the `base`
# role. The master is one post-quantum fido2-hmac pair per token in
# secrets/master (below). Each host decrypts with its own post-quantum age key,
# /etc/ssh/age_host_pq_key (`host-keys`, public half in host-age.pub), and its
# secrets are rekeyed to it into secrets/rekeyed/<host>. This repo is public
# and its history kept forever, so every ciphertext in it is post-quantum
# (checks.secrets-pq). The ssh host key is sshd's alone.
{ withInputs, ... }:
withInputs
  {
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    agenix-rekey = {
      url = "github:oddlama/agenix-rekey";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  }
  (
    {
      lib,
      config,
      inputs,
      self,
      ...
    }@top:
    let
      # One token per `<name>-identity.hmac` in secrets/master, with its public
      # key in `<name>.pub` (`fido2-identity.hmac` + `fido2.pub`): add a backup
      # token by dropping in a second pair, then `agenix rekey -a`.
      # A post-quantum pair comes from `age-plugin-fido2-hmac -g -pq` (answer y
      # to a separate identity); its `.pub` is the `(pq safe)` age1pq1 key.
      # `<name>` is the token's name, which also names the admin SSH keys
      # (modules/users.nix): a new pair for the same token keeps the name.
      # age refuses to mix post-quantum and classic recipients, so all pairs
      # are one kind. Never publish a classic key of a pq credential (`-y`
      # without `-pq` prints one): it yields the pq key too.
      masterDir = config.registry.secretsDir + "/master";
      masterIdentities = lib.pipe (builtins.readDir masterDir) [
        builtins.attrNames
        (builtins.filter (lib.hasSuffix "-identity.hmac"))
        (map (f: {
          identity = masterDir + "/${f}";
          pubkey = lib.fileContents (masterDir + "/${lib.removeSuffix "-identity.hmac" f}.pub");
        }))
      ];
      identified = lib.filterAttrs (_: host: host.hostkey.agePublicKeyFile != null) config.registry.hosts;
    in
    {
      imports = [ inputs.agenix-rekey.flakeModule ];

      perSystem =
        { config, pkgs, ... }:
        {
          # Every ciphertext must be post-quantum: a classical stanza in this
          # public repo is readable by a future quantum computer, from git
          # history too. Build it before pushing new secrets (`nix flake check
          # --no-build` does not build checks).
          checks.secrets-pq =
            pkgs.runCommand "check-secrets-pq" { secrets = top.config.registry.secretsDir; }
              ''
                export LC_ALL=C
                bad=0
                while IFS= read -r -d "" f; do
                  h=$f
                  if head -n1 "$f" | grep -q -- '-----BEGIN AGE ENCRYPTED FILE-----'; then
                    sed '1d;$d' "$f" | base64 -d >header 2>/dev/null || true
                    h=header
                  fi
                  # stanza types, up to the header's MAC line (grease
                  # names hold glob characters: read, never expand)
                  pq=0
                  while read -r t; do
                    case $t in
                      mlkem768x25519) pq=1 ;;
                      *-grease) ;;
                      *)
                        echo "''${f#"$secrets"/}: $t stanza" >&2
                        bad=1
                        ;;
                    esac
                  done < <(sed -n '/^---/q;s/^-> \([^ ]*\).*/\1/p' "$h")
                  [ $pq = 1 ] || { echo "''${f#"$secrets"/}: no post-quantum stanza" >&2; bad=1; }
                done < <(find "$secrets" -name '*.age' -print0)
                [ $bad = 0 ] || { echo "re-encrypt these to the post-quantum master and host keys" >&2; exit 1; }
                touch $out
              '';

          agenix-rekey = {
            nixosConfigurations = lib.mapAttrs (name: _: self.nixosConfigurations.${name}) identified;
            collectHomeManagerConfigurations = false;
          };

          make-shells.default = { pkgs, ... }: {
            packages = [
              pkgs.age-plugin-fido2-hmac
              pkgs.age # age-keygen -pq, and age-plugin-pq for rage
              pkgs.rage
              config.agenix-rekey.package
            ];
          };
        };

      flake.modules.nixos.base.imports = [ self.modules.nixos.secrets ];
      flake.modules.nixos.secrets =
        {
          lib,
          config,
          pkgs,
          ...
        }:
        {
          imports = [
            inputs.agenix-rekey.nixosModules.default
            inputs.agenix.nixosModules.default
          ];

          config = lib.mkMerge [
            (lib.mkIf (config.host-context.hostkey.agePublicKey != null) {
              age.rekey = {
                inherit masterIdentities;

                # rage encrypts to age1pq1 recipients only through age-plugin-pq,
                # which ships with age.
                agePlugins = [
                  pkgs.age-plugin-fido2-hmac
                  pkgs.age
                ];

                hostPubkey = config.host-context.hostkey.agePublicKey;

                storageMode = "local";
                localStorageDir = top.config.registry.secretsDir + "/rekeyed/${config.host-context.hostName}";
                generatedSecretsDir = top.config.registry.secretsDir + "/generated";
              };

              # host-keys installs it next to the ssh key: /etc/ssh persists.
              age.identityPaths = [ "/etc/ssh/age_host_pq_key" ];
            })

            (lib.mkIf (config.host-context.hostkey.publicKey != null) {
              services.openssh = {
                enable = lib.mkDefault true;
                settings = {
                  PasswordAuthentication = lib.mkDefault false;
                  KbdInteractiveAuthentication = lib.mkDefault false;
                  PermitRootLogin = lib.mkDefault "prohibit-password";
                };
                # The host key `host-keys` installs: ML-DSA-44 + Ed25519, so a
                # quantum computer cannot forge it from host.pub.
                # ponytail: ed25519 stays only while a host's committed host.pub
                # is still ed25519, which the tools pin; drop it once all three
                # are mldsa (host-keys rotate <h> --only ssh --deploy --restart-sshd).
                hostKeys = lib.mkForce [
                  {
                    path = "/etc/ssh/ssh_host_mldsa44_ed25519_key";
                    type = "mldsa44-ed25519";
                  }
                  {
                    path = "/etc/ssh/ssh_host_ed25519_key";
                    type = "ed25519";
                  }
                ];
              };
            })
          ];
        };

    }
  )
