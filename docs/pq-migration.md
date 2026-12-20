# Post-quantum migration and secret rotation

Goal: nothing an attacker can record today (this public repo, its git history,
WireGuard traffic, SSH and TLS sessions) becomes readable once quantum computers
exist, and every secret gets a new value. Delete this file once phase 5 is done.

Status: phases 0 and 1 done; phase 2 is next.

## Why

Everything in `secrets/` is encrypted to classical keys whose public halves are
in this repo, so Shor's algorithm opens all of it, including git history:

| Where                                                      | Encrypted to                 |
| ---------------------------------------------------------- | ---------------------------- |
| `secrets/generated`, `manual`, `public-proxy`, `host-keys` | fido2-hmac master (X25519)   |
| `secrets/rekeyed/*`                                        | ssh-ed25519 host keys        |
| WireGuard `hub` and `edge` traffic                         | Curve25519 handshake, no PSK |

History cannot be taken back, so every value is rotated, and no new value may
be pushed under a classical key.

Already post-quantum: SSH key exchange (OpenSSH 10.6 negotiates
`mlkem768x25519-sha256`), TLS on phoebe (`recommendedTlsSettings` offers
`X25519MLKEM768` first), LUKS (symmetric).

Authentication only matters once a quantum computer exists, and only for active
attacks: SSH host keys can move to `ssh-mldsa44-ed25519` (phase 6); FIDO2 SSH
keys have no post-quantum type (`sk-` only for ed25519 and ecdsa), so a second
software key is the only option (phase 7). WireGuard static keys, TLS
certificates and Nix signatures stay as they are.

## Facts this relies on (checked 2026-12-20)

- Hosts run age 1.3.2: native hybrid ML-KEM-768 + X25519 keys (`age-keygen -pq`,
  `age1pq1…`, `AGE-SECRET-KEY-PQ-1…`); the package ships `age-plugin-pq`.
- agenix-rekey always runs rage 0.12.1. rage encrypts to `age1pq1` only with
  `age-plugin-pq` on PATH, and decrypts only with the plugin form of an
  identity (`age-plugin-pq -identity`, `AGE-PLUGIN-PQ-1…`).
- age and rage both refuse to mix post-quantum and classical recipients.
- age-plugin-fido2-hmac 0.5.0 `-g -pq` (separate identity) gives a native
  `age1pq1` recipient and no classical key line. rage encrypts to it without the
  token and decrypts with one touch; so does age. Its credential is
  non-discoverable (`RK: "false"`), so it uses no slot on the key: the identity
  file is the only copy of the credential id.
- The hmac secret is both the X25519 scalar and the seed of the hybrid key
  (`SHAKE256(seed)`). The existing credentials' classical keys are public, so
  they can never become post-quantum: new credentials are needed, and a
  classical key of a new one must never be published. `-y` prints one unless
  `-pq` is given.
- `/etc/ssh` is a persistent subvolume needed for boot on prometheus, so a host
  key in it needs no disko change and no reinstall.

## Decisions

1. Kept values: the Cloudflare tokens are rotated in the dashboard; the
   university values (share, eduroam, VPN) only by the university. What is kept
   stays readable from history to a future quantum attacker.
2. The admin FIDO2 SSH key files (`user-ssh-*-fido2*`) are re-encrypted, not
   regenerated: their public keys are the weak point, the file is only a key
   handle, and new keys would force an awkward deploy order.
3. New root, admin and family passwords (`user-plain-*`, copyparty, Jellyfin)
   need handing out.

## Phase 0: try the tools (done)

rage through `age-plugin-pq`, the plugin-form identity, age on the host side,
mixing refused, and a throwaway `-g -pq` credential on the main token: all
passed.

## Phase 1: code (only public material)

Done. What exists now:

- `pkgs.age` (age-plugin-pq) in `age.rekey.agePlugins`, the dev shell and the
  `host-keys` CLI; the master comment in `modules/secrets.nix` says how to make
  a post-quantum pair.
- A second host key, the age key: `hostkey.agePublicKeyFile`
  (`modules/hosts/<h>/host-age.pub`) and `agePrivateKeyFile`
  (`secrets/host-keys/<h>-age.age`) in `modules/registry.nix`, in the half-pair
  check. `hostPubkey` is the age key once `host-age.pub` exists, the ssh key
  before. `identityPaths` lists `/etc/ssh/age_host_pq_key`, then the ssh key.
- `host-keys`: `generate` makes the keys a host lacks, skipping the age key
  while the master is classical; `rotate --only ssh|age` (without `--only`
  just the ssh key while the master is classical); `deploy` installs
  both (the age pair checked locally, the host has no `age-keygen`) with the
  age key's `.pub` next to it; `verify` compares that `.pub`; `export` writes
  both; `show`/`pub --age`; `list` has an AGE column. Any age key generation
  refuses a master that is not all `age1pq1`.
- `provision`: `plan` shows the age key, `commit` chowns it.
- `deploy switch|boot|test|dry-activate` stops before activating a host whose
  `/etc/ssh/age_host_pq_key.pub` is not its `host-age.pub` (tested in
  `checks.deploy-targets`).
- `wireguard.presharedKeys` (default false): a generated PSK per pair of peers,
  `wireguard-psk-<net>-<a>-<b>`, one file rekeyed onto both. Off because
  agenix-rekey fails a build whose generated file is missing.
- `checks.secrets-pq`: once every master `.pub` is `age1pq1`, fails on any
  stanza in `secrets/**/*.age` (armored ones decoded, `master-old/` skipped)
  other than `mlkem768x25519` and grease, or a file without one.
- Dropped: restricting SSH `KexAlgorithms`. A downgrade needs a forged host key
  signature, impossible today, and OpenSSH to OpenSSH already negotiates
  ML-KEM; the restriction would only break the nas mount (copyparty's SFTP is
  paramiko 5.0.0: curve25519 at best).
- Tested: `vm-test-prometheus` installs a throwaway age key through `provision`
  and, after the wiping reboot, agenix decrypts a post-quantum test secret with
  it. `host-keys` and the PSK wiring were exercised on a scratch copy with a
  throwaway post-quantum master; `checks.secrets-pq` failed on today's
  ciphertext there and passed on post-quantum files.

## Phase 2: new keys (local, not pushed)

1. Move the old pairs out:
   `git mv secrets/master/{fido2,fido2-backup}{-identity.hmac,.pub} secrets/master-old/`.
2. `age-plugin-fido2-hmac -g -pq` on each token, answering y to a separate
   identity, under the old names: `secrets/master/fido2-identity.hmac` +
   `fido2.pub`, `fido2-backup-identity.hmac` + `fido2-backup.pub`. The `.pub`
   holds the `(pq safe)` key. The pair's name is the token's name, which names
   the admin SSH keys (`user-ssh-<id>-<token>`, `modules/users.nix`): a new
   name makes `agenix generate` delete the old keys as orphans and make new
   ones. Commit both steps together; mixed pairs fail every encryption. From here on
   `checks.secrets-pq` fails until phase 3 is done: do not push.
   `nix flake check --no-build` does not build it and stays green, so before
   any push until phase 5 run `nix build .#checks.x86_64-linux.secrets-pq`.
3. Re-encrypt the ssh host keys (`secrets/host-keys/<h>.age`, armored) to the
   new master as in phase 3 step 2: `host-keys deploy` and `export` decrypt
   them too.
4. `host-keys generate --all`: host age keys, encrypted to the new master.
5. `host-keys deploy` per host, then `host-keys verify`. Until phase 4 the
   hosts ignore the file. `deploy switch|boot|test` refuses a host without
   the age key in its `host-age.pub`.

## Phase 3: rotate (local, not pushed)

1. New Cloudflare tokens into `agenix edit`; university re-enrolment if decided.
2. Kept values, re-encrypted file by file, the plaintext on tmpfs, `-a` for the
   armored ones (`host-keys/`, `public-proxy/`):
   `rage -d -i secrets/master-old/fido2-identity.hmac F.age > F.plain`, then
   `rage -e -R secrets/master/fido2.pub -R secrets/master/fido2-backup.pub -o F.new F.plain && mv F.new F.age && shred -u F.plain`.
3. Set `wireguard.presharedKeys` to true (its default in
   `modules/wireguard.nix`). `git rm` every generated file not kept (with the
   `.pub` files of the WireGuard and sftp keys), then `agenix generate`
   recreates them and makes the PSKs.
4. `git rm -r secrets/rekeyed/*`, then `agenix rekey -a`.
5. Build every host's `system.build.toplevel` (new rekeyed paths), then
   `nix flake check`; `nix build .#checks.x86_64-linux.secrets-pq` passes.
6. Note the new passwords: `rage -d -i secrets/master/fido2-identity.hmac secrets/generated/user-plain-<host>-<id>.age`.

## Phase 4: deploy

0. Jellyfin's `admin` password first: the setup script logs in with the file,
   so Jellyfin must have the new password before atlas gets the new file
   (`modules/roles/jellyfin-setup.sh`, ponytail note). Sign in on the LAN as
   `admin` with the old one (`cat /run/agenix/jellyfin-atlas-admin` on atlas),
   set the new one (decrypted from `secrets/generated/jellyfin-atlas-admin.age`)
   under Profile, Password.
1. atlas and phoebe back to back (the PSK changes on both ends; nas and the hub
   are down in between): `deploy test atlas`, check `/run/agenix` and
   `journalctl -b | grep agenix`, then `deploy switch atlas`,
   `deploy switch phoebe`.
2. prometheus last, locally: `deploy test`, check `/run/agenix`, `sudo -v` with
   the new password, `wg show`; then `deploy switch`. On failure, boot the
   previous generation.
3. Hand out the new passwords; revoke the old Cloudflare tokens.

## Phase 5: push and clean up

1. Push only now, after `nix build .#checks.x86_64-linux.secrets-pq`.
2. Drop the SSH key from `identityPaths`, deploy.
3. `git rm -r secrets/master-old`.
4. Drop the `wireguard.presharedKeys` option (always on), and the classical
   fallback of `hostPubkey`.
5. Update CLAUDE.md (current state, admin access), the headers of
   `secrets.nix`, `host-keys.nix` and `wireguard.nix`, and the `host-keys`
   help.

## Phase 6 (recommended): post-quantum SSH host keys

1. A key type setting in `host-keys`, `provision` and the vm-test fixtures:
   `ssh-keygen -t mldsa44-ed25519`.
2. sshd offers both keys; `host.pub` switches to the mldsa key, which the tools
   pin; then ed25519 goes.
3. Update `known_hosts` everywhere else.

## Phase 7 (optional): second, post-quantum admin key

1. A software `mldsa44-ed25519` key per admin, generated like the admin FIDO2
   keys (`modules/users.nix`) and installed on the `keyHosts`.
2. `AuthenticationMethods "publickey,publickey"`: login needs both keys.
3. One host first, with a root session open.

## Pitfalls

- A pushed classical key of a new credential, or new values pushed before
  phase 3 ends, is recorded for good.
- rewriting history does not help: it is already copied.
- Out of reach: the university VPN, and clients that only offer classical TLS.
- copyparty's SFTP server (paramiko) has no post-quantum key exchange: the nas
  mount is only post-quantum through the hub tunnel's PSK. Keep it on the hub
  address.
- Keep the PSKs after WireGuard v2.
- networkd reads WireGuard private keys and PSKs (systemd credentials) only
  when it starts. Phase 4 restarts it, since the PSKs change its credential
  list; a later rotation of a key or PSK keeps the path, so restart
  systemd-networkd on both ends after deploying it, or the tunnel breaks once
  either side restarts.
