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
      identified = lib.filterAttrs (_: host: host.hostkey.publicKeyFile != null) config.registry.hosts;

      masterIsPq = lib.all (m: lib.hasPrefix "age1pq1" m.pubkey) masterIdentities;
    in
    {
      imports = [ inputs.agenix-rekey.flakeModule ];

      perSystem =
        { config, pkgs, ... }:
        {
          # Once the master is post-quantum, every ciphertext must be too: a
          # classical stanza in this public repo is readable by a future
          # quantum computer. Fails between phase 2 and 3 of
          # docs/pq-migration.md, which is when nothing may be pushed.
          # secrets/master-old holds the retired master until phase 5.
          checks.secrets-pq =
            pkgs.runCommand "check-secrets-pq" { secrets = top.config.registry.secretsDir; }
              (
                if !masterIsPq then
                  ''
                    echo "master is not post-quantum yet: nothing to check"
                    touch $out
                  ''
                else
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
                    done < <(find "$secrets" -name '*.age' -not -path '*/master-old/*' -print0)
                    [ $bad = 0 ] || { echo "re-encrypt these to post-quantum keys (docs/pq-migration.md)" >&2; exit 1; }
                    touch $out
                  ''
              );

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

          config = lib.mkIf (config.host-context.hostkey.publicKey != null) {
            age.rekey = {
              inherit masterIdentities;

              # rage encrypts to age1pq1 recipients only through age-plugin-pq,
              # which ships with age.
              agePlugins = [
                pkgs.age-plugin-fido2-hmac
                pkgs.age
              ];

              # The post-quantum age key once the host has one (docs/pq-migration.md).
              hostPubkey =
                let
                  k = config.host-context.hostkey;
                in
                if k.agePublicKey != null then k.agePublicKey else k.publicKey;

              storageMode = "local";
              localStorageDir = top.config.registry.secretsDir + "/rekeyed/${config.host-context.hostName}";
              generatedSecretsDir = top.config.registry.secretsDir + "/generated";
            };

            services.openssh = {
              enable = lib.mkDefault true;
              settings = {
                PasswordAuthentication = lib.mkDefault false;
                KbdInteractiveAuthentication = lib.mkDefault false;
                PermitRootLogin = lib.mkDefault "prohibit-password";
              };
              hostKeys = lib.mkForce [
                {
                  path = "/etc/ssh/ssh_host_ed25519_key";
                  type = "ed25519";
                }
              ];
            };

            # host-keys installs the age key next to the ssh key (/etc/ssh
            # persists). agenix skips a missing one. ponytail: the ssh key
            # stays until every host decrypts with its age key (phase 5).
            age.identityPaths = [
              "/etc/ssh/age_host_pq_key"
              "/etc/ssh/ssh_host_ed25519_key"
            ];
          };
        };

    }
  )
