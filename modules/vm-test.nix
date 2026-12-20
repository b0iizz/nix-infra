# Installs a host into a QEMU VM with `provision commit --local`, boots it,
# reboots it, and checks that the root wipe of `disko-root-impermanence` keeps
# what it must. One test per host with that role, no hardware and no secrets
# needed:
#
#   nix build .#vm-install-prometheus
#
# The VM runs the host's own roles and modules with a few changes: small
# virtual disks (1 GiB for each disk besides root, RAID members too) and swap,
# the test backdoor (so the test can run commands), no EFI variables,
# throwaway host keys and no password secret (they cannot decrypt it), plus
# one test secret for the throwaway post-quantum age key. Everything else, the
# btrfs layout, LUKS and md arrays where the host has them, the initrd
# rollback service and `preservation`, is the host's own.
#
# `provision` is the real tool; only what it reaches out to is stood in for:
# the flake (`nix` answers from the target's configuration), the disks
# (`disko` is the target's own script) and the network (a remote commit first,
# against nothing, records what nixos-anywhere would have been handed). A few
# minutes, mostly the install.
{
  lib,
  config,
  self,
  ...
}:
let
  hosts = lib.filterAttrs (
    _: host: lib.elem "disko-root-impermanence" host.roles
  ) config.registry.hosts;
in
{
  perSystem =
    { pkgs, system, ... }:
    let
      # A throwaway post-quantum host key and a secret encrypted to it, made at
      # build time so the VM's system can carry the secret: proves agenix
      # decrypts with the key provision installs, across the root wipe.
      pqKey = pkgs.runCommand "vm-test-age-key" { } ''
        mkdir $out
        ${pkgs.age}/bin/age-keygen -pq -o $out/age_host_pq_key 2>/dev/null
        ${pkgs.age}/bin/age-keygen -y $out/age_host_pq_key >$out/age_host_pq_key.pub
        echo pq-ok | ${pkgs.age}/bin/age -e -R $out/age_host_pq_key.pub -o $out/test.age
      '';
    in
    {
      packages = lib.mapAttrs' (
        name: _host:
        lib.nameValuePair "vm-install-${name}" (
          let
            target = self.nixosConfigurations.${name}.extendModules {
              modules = [
                (
                  { modulesPath, ... }:
                  {
                    imports = [ "${modulesPath}/testing/test-instrumentation.nix" ];

                    age.secrets.vm-test-pq.file = "${pqKey}/test.age";

                    disko.devices.disk = {
                      root.device = lib.mkForce "/dev/vda";
                    }
                    # the other disks (RAID members, data) on vdc, vdd, ...; vdb is the installer's
                    // lib.listToAttrs (
                      lib.imap0 (
                        i: n: lib.nameValuePair n { device = lib.mkForce "/dev/vd${lib.elemAt lib.lowerChars (i + 2)}"; }
                      ) otherDisks
                    );
                    disko-layouts.ramBytes = lib.mkForce (512 * 1024 * 1024);
                    disko-layouts.swap.size = lib.mkForce (256 * 1024 * 1024);
                    # ponytail: the VM has no token, so it tests the passphrase path; a canokey
                    # device (nixos/tests/systemd-initrd-luks-fido2.nix) would test this one
                    disko-layouts.luks.fido2 = lib.mkForce false;

                    boot.loader.efi.canTouchEfiVariables = lib.mkForce false;
                    boot.initrd.availableKernelModules = [
                      "virtio_blk"
                      "virtio_pci"
                    ];
                    # the host key the secrets are encrypted to is not in the VM
                    users.users = lib.genAttrs ([ "root" ] ++ lib.attrNames config.registry.users) (_: {
                      hashedPasswordFile = lib.mkForce null;
                      initialPassword = "test";
                    });
                    documentation.enable = lib.mkForce false;
                  }
                )
              ];
            };
            otherDisks = lib.attrNames (
              removeAttrs self.nixosConfigurations.${name}.config.disko.devices.disk [ "root" ]
            );
            # the installer's root, then 1 GiB for each other disk; the target
            # boots with the same files (it shares the installer's state dir)
            emptyDisks = [ 8192 ] ++ map (_: 1024) otherDisks;
            # the md arrays and their mountpoints, checked after each boot
            arrays = lib.mapAttrsToList (n: md: {
              inherit n;
              mp = md.content.mountpoint;
            }) target.config.disko.devices.mdadm;
            forArrays = f: lib.concatMapStringsSep "\n    " f arrays;
            tc = target.config.system.build;
            persistDir = target.config.disko-layouts.impermanence.persistDir;
            sshPort = lib.head target.config.services.openssh.ports;
            luks = target.config.disko-layouts.luks;
            # a person's home; the people are in nix-private
            home = target.config.users.users.${lib.head (lib.attrNames config.registry.users)}.home;
            passphrase = "test";
            # lines of the test script for a host with LUKS (the type check
            # refuses an `if` on a constant)
            ifLuks = lib.optionalString luks.enable;
            resume = target.config.boot.resumeDevice;

            provision = self.packages.${system}.provision-cli.withRuntimeInputs [
              (pkgs.writeShellScriptBin "nix" ''
                case "$*" in
                  *'#provisionData')
                    echo ${
                      lib.escapeShellArg (
                        builtins.toJSON {
                          ${name} = {
                            age = "/host.age";
                            pub = "/host.pub";
                            agePub = "/host-age.pub";
                            facter = "/facter.json";
                            method = "local";
                          };
                        }
                      )
                    } ;;
                  *.disko.devices.disk*)
                    echo ${
                      lib.escapeShellArg (
                        builtins.toJSON (lib.mapAttrs (_: d: d.device) target.config.disko.devices.disk)
                      )
                    } ;;
                  *.luks.enable) echo ${lib.boolToString luks.enable} ;;
                  *.luks.fido2) echo ${lib.boolToString luks.fido2} ;;
                  *.luks.passwordFile) echo ${luks.passwordFile} ;;
                  *.toplevel) echo ${tc.toplevel} ;;
                  *'#host-key-cli'*) mkdir -p "''${*: -1}/etc/ssh" && cp /tmp/key/* "''${*: -1}/etc/ssh/" ;;
                  *) echo "nix, standing in: unexpected $*" >&2; exit 1 ;;
                esac
              '')
              (pkgs.writeShellScriptBin "disko" "exec ${tc.diskoScript}")
              (pkgs.writeShellScriptBin "ssh" "true")
              (pkgs.writeShellScriptBin "ssh-keyscan" ''echo "''${*: -1} $(cat /tmp/key/ssh_host_mldsa44_ed25519_key.pub)"'')
              (pkgs.writeShellScriptBin "nixos-anywhere" ''
                while [ $# -gt 0 ]; do
                  case $1 in
                    --extra-files) (cd "$2" && find . | sort) >/tmp/sent-files; shift ;;
                    --chown) echo "$2 $3" >>/tmp/sent-chown; shift 2 ;;
                    --disk-encryption-keys) cp "$3" /tmp/sent-luks-key; shift 2 ;;
                  esac
                  shift
                done
              '')
            ];
          in
          pkgs.testers.runNixOSTest {
            name = "vm-test-${name}";
            nodes = {
              installer =
                { pkgs, ... }:
                {
                  virtualisation.memorySize = 4096;
                  virtualisation.diskSize = 20 * 1024;
                  virtualisation.cores = 4;
                  # the installed system lives on /dev/vda; the installer boots from vdb
                  virtualisation.emptyDiskImages = emptyDisks;
                  virtualisation.rootDevice = "/dev/vdb";
                  virtualisation.fileSystems."/".autoFormat = true;
                  virtualisation.diskImage = "./target.qcow2";
                  virtualisation.additionalPaths = [
                    tc.toplevel
                    tc.diskoScript
                  ];
                  environment.systemPackages = [
                    pkgs.nixos-install-tools
                    provision
                  ];
                  nix.settings.substituters = lib.mkForce [ ];
                  # what `provision commit --local` looks for, as on the ISO
                  environment.etc."provision-installer".text = "iso";
                  # mdadm's udev rules make /dev/md/<name>, as the ISO's installation-device profile does
                  boot.swraid.enable = true;
                  boot.swraid.mdadmConf = "PROGRAM ${pkgs.coreutils}/bin/true";
                };
              target = {
                # LUKS' key derivation takes 1 GiB
                virtualisation.memorySize = 4096;
                virtualisation.emptyDiskImages = emptyDisks;
                virtualisation.diskImage = "./target.qcow2";
                virtualisation.useBootLoader = true;
                virtualisation.useEFIBoot = true;
                virtualisation.useDefaultFilesystems = false;
                virtualisation.efi.keepVariables = false;
                virtualisation.fileSystems."/" = {
                  device = "/dev/disk/by-label/this-is-not-real-and-will-never-be-used";
                  fsType = "ext4";
                };
              };
            };

            testScript = ''
              installer.start()
              installer.wait_for_unit("multi-user.target")
              installer.succeed("udevadm settle")

              # throwaway host keys, and the files `provision` checks for in the repository
              installer.succeed(
                  "mkdir -p /tmp/key /tmp/flake",
                  '${pkgs.openssh}/bin/ssh-keygen -q -t mldsa44-ed25519 -N "" -C "" -f /tmp/key/ssh_host_mldsa44_ed25519_key',
                  "install -m 400 ${pqKey}/age_host_pq_key /tmp/key/",
                  "install -m 644 ${pqKey}/age_host_pq_key.pub /tmp/key/",
                  "cp /tmp/key/ssh_host_mldsa44_ed25519_key.pub /tmp/flake/host.pub",
                  "cp /tmp/key/age_host_pq_key.pub /tmp/flake/host-age.pub",
                  "touch /tmp/flake/host.age /tmp/flake/facter.json",
              )
              key = installer.succeed("cat /tmp/key/ssh_host_mldsa44_ed25519_key.pub")
              commit = "printf '%s\\n' ${passphrase} ${passphrase} | FLAKE_ROOT=/tmp/flake provision commit ${name} --yes"

              with subtest("a remote commit sends the host keys and nothing else"):
                  installer.succeed(f"{commit} --target root@192.0.2.1 >&2")
                  sent = installer.succeed("cat /tmp/sent-files").split()
                  assert sent == [".", "./etc", "./etc/ssh", "./etc/ssh/age_host_pq_key", "./etc/ssh/age_host_pq_key.pub", "./etc/ssh/ssh_host_mldsa44_ed25519_key", "./etc/ssh/ssh_host_mldsa44_ed25519_key.pub"], sent
                  chown = installer.succeed("cat /tmp/sent-chown").splitlines()
                  assert "/etc/ssh/age_host_pq_key 0:0" in chown, chown
                  ${ifLuks ''installer.succeed("test \"$(cat /tmp/sent-luks-key)\" = ${passphrase}")''}

              with subtest("a local commit formats, installs and keeps no passphrase"):
                  installer.succeed(f"{commit} --local >&2")
                  installer.succeed("findmnt /mnt${persistDir} && findmnt /mnt/etc/ssh && findmnt /mnt/boot")
                  installer.fail("test -e ${luks.passwordFile}")
                  assert installer.succeed("cat /mnt/etc/ssh/ssh_host_mldsa44_ed25519_key.pub") == key
                  installer.succeed("umount -R /mnt && sync")
                  installer.shutdown()

              def boot():
                  target.start()
                  # one passphrase opens root and swap: a second prompt would time out below
                  ${ifLuks ''target.wait_for_console_text("Please enter passphrase")''}
                  ${ifLuks ''target.send_console("${passphrase}\n")''}
                  target.wait_for_unit("multi-user.target")

              # the same machine and disk, booted from the disk this time
              target.state_dir = installer.state_dir
              boot()

              with subtest("first boot has the layout, the host key and the kept state"):
                  target.succeed("findmnt ${persistDir} && findmnt /etc/ssh && findmnt /var/log")
                  assert target.succeed("cat /etc/ssh/ssh_host_mldsa44_ed25519_key.pub") == key, "not the installed host key"
                  # sshd serves it, the key deploy and host-keys pin
                  target.wait_for_unit("sshd.service")
                  served = target.succeed("${pkgs.openssh}/bin/ssh-keyscan -p ${toString sshPort} 127.0.0.1 2>/dev/null")
                  assert key.split()[1] in served, served
                  # swap, and so the hibernation image, is in the encrypted volume
                  ${ifLuks ''target.succeed('test "$(swapon --show=NAME --noheadings)" = "$(readlink -f /dev/mapper/system-swap)"')''}
                  ${lib.optionalString (
                    resume != ""
                  ) ''target.succeed("grep -q 'resume=${resume}' /proc/cmdline")''}
                  target.succeed("test -s /etc/machine-id")
                  target.succeed("test -d ${home}/Projects")
                  target.succeed("echo kept > ${home}/Projects/kept; echo gone > ${home}/gone; echo gone > /root/gone")
                  target.succeed("cat /etc/machine-id > ${home}/Projects/machine-id")
                  # every array is assembled, not degraded, and mounted
                  ${forArrays (
                    a:
                    ''target.succeed("mdadm --detail --test /dev/md/${a.n} && findmnt ${a.mp} && echo kept > ${a.mp}/kept")''
                  )}

              target.shutdown()
              boot()

              with subtest("a reboot wipes the root and keeps the declared state"):
                  target.succeed("test \"$(cat ${home}/Projects/kept)\" = kept")
                  target.fail("test -e ${home}/gone")
                  target.fail("test -e /root/gone")
                  target.succeed("test \"$(cat /etc/machine-id)\" = \"$(cat ${home}/Projects/machine-id)\"")
                  target.succeed("mkdir /top && mount -o subvolid=5 ${
                    if luks.enable then "/dev/mapper/system-root" else "/dev/disk/by-partlabel/disk-root-root"
                  } /top")
                  target.succeed("test \"$(cat /top/old_roots/*${home}/gone)\" = gone")
                  ${forArrays (a: ''target.succeed("test \"$(cat ${a.mp}/kept)\" = kept")'')}

              with subtest("agenix decrypts with the post-quantum host key"):
                  target.succeed("test \"$(stat -c %a:%U /etc/ssh/age_host_pq_key)\" = 400:root")
                  target.succeed("test \"$(cat /run/agenix/vm-test-pq)\" = pq-ok")
            '';
          }
        )
      ) (lib.filterAttrs (_: host: host.system == system) hosts);
    };
}
