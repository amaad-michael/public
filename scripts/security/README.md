# scripts/security

Server hardening scripts, the SSH key toolkit, and the
pre-publication repo scanner.

## 📦 Contents

- [secure-server-init family](#secure-server-init-family)
   - [Pre-flight (read before running anything)](#pre-flight-read-before-running-anything)
   - [What every variant does](#what-every-variant-does)
   - [Variant selection](#variant-selection)
   - [v1 versus v1.1](#v1-versus-v11)
- [SSH access toolkit](#ssh-access-toolkit)
   - [New workstation, in order](#new-workstation-in-order)
   - [export_ssh.sh: host identity backup](#export_sshsh-host-identity-backup)
- [Fleet password cycle](#fleet-password-cycle)
- [⚠️ ssh_reset_defaults.sh: destructive, last resort only](#-ssh_reset_defaultssh-destructive-last-resort-only)
- [repo_public_check.sh](#repo_public_checksh)
- [pack_encrypted_7z-v1.0.sh](#pack_encrypted_7z-v10sh)
- [assess-java4shell-v1.1.0.sh](#assess-java4shell-v110sh)
- [assess-sshole-v1.2.sh](#assess-sshole-v12sh)
- [assess-phpaftershell-v1.0.sh](#assess-phpaftershell-v100sh)
- [quantum_verify-v1.0.sh](#quantum_verify-v100sh)

## secure-server-init family

Eight scripts across three variants, that take a fresh
Debian-family or RHEL-family install to a hardened baseline. The
conservative variant is the workflow default; the standard
variant runs to v1.4, the conservative to v1.3, and the legacy
variant stops at v1.2. All are run as root on
the target, right after a clean install.

### Pre-flight (read before running anything)

The standard and conservative variants disable SSH password
authentication. If key-based access is not already working, running
one of them locks you out of SSH, and recovery needs physical or
console access. Every standard and conservative script carries this
same pre-flight in its header:

1. On your local machine, confirm you have a key
   (`ls -la ~/.ssh/id_ed25519.pub`), or generate one:
   `ssh-keygen -t ed25519 -a 100 -C 'michael@hostname'`.
1. Copy the public key to the target before running the script:
   `ssh-copy-id -i ~/.ssh/id_ed25519.pub michael@<server-ip>`.
1. Test key-based login in a separate terminal:
   `ssh -i ~/.ssh/id_ed25519 michael@<server-ip>`.
1. Run the script only after that login works, and test again in a
   second terminal before closing the session you ran it from.

The legacy variant keeps password authentication, so it has no
lockout pre-flight; its compensating controls are listed below.

### What every variant does

- Detects the distro (debian or ubuntu map to the Debian path; rhel,
  rocky, almalinux, centos, and fedora to the RHEL path) and stops on
  anything else.
- Updates all packages, then disables automatic patching (removes
  unattended-upgrades or dnf-automatic and zeroes the periodic update
  settings).
- Creates the user `michael` if missing, with a NOPASSWD sudoers
  drop-in at `/etc/sudoers.d/michael`. Conservative v1.3 and
  standard v1.4 also create the `ansible` user with its own
  NOPASSWD drop-in (the fleet default trio is root, michael,
  ansible). Conservative v1.3 additionally enables persistent
  journaling (`Storage=persistent`) and time synchronization;
  the other variants predate those additions.
- Writes the SSH policy as a drop-in,
  `/etc/ssh/sshd_config.d/01-hardening.conf`, validates it with
  `sshd -t`, and restarts SSH. Login is restricted to `AllowUsers
  michael` in every variant (conservative v1.3 and standard
  v1.4: `AllowUsers michael ansible`).
- Configures the firewall as a whitelist with port 22 only: UFW
  (reset, default deny incoming) on Debian, firewalld (public zone,
  ssh service) on RHEL.
- Installs fail2ban with an sshd jail, auditd with watch rules on the
  passwd, shadow, and sudoers files, the sshd config, and root
  executions, and lynis for follow-up audits.
- Configures daily log rotation for the auth log, reports the
  AppArmor or SELinux status, and disables IPv6 by sysctl.
- Applies the Pi cluster personalization: appends the cluster hosts
  (pi0 to pi4 and neo1, 192.168.0.100 to 105) to `/etc/hosts` and
  installs a fastfetch MOTD with the same host list. The username and
  these hosts are baked into the scripts; adapt them before running
  anywhere else.

### Variant selection

All three variants use the same skeleton. They differ in the SSH
cryptography and authentication policy (the scripts call the modern
algorithm set the Bernstein stack: Ed25519, Curve25519,
ChaCha20-Poly1305, and the post-quantum hybrid
sntrup761x25519-sha512).

| | Standard | Conservative | Legacy |
| --- | --- | --- | --- |
| Files | `secure_server_init-v1.sh`, `secure_server_init-v1.1.sh`, `secure_server_init-v1.4.sh` | `secure_server_init_conservative-v1.sh`, `secure_server_init_conservative-v1.1.sh`, `secure_server_init_conservative-v1.3.sh` | `secure_server_init_legacy-v1.sh`, `secure_server_init_legacy-v1.2.sh` |
| Use when | Modern OpenSSH on both ends | Clients cannot do the post-quantum key exchange | Old OpenSSH that needs password auth and RSA |
| Password auth | No | No | Yes |
| Root login | No | Key only (`prohibit-password`) | No |
| Host key | Ed25519 only | Ed25519 only | RSA-4096 (generated if missing or undersized) |
| Key exchange | sntrup761x25519 hybrid, Curve25519 | Curve25519 only | DH group exchange and group14, SHA-256 |
| Ciphers | ChaCha20-Poly1305, AES-256-GCM | ChaCha20-Poly1305 only | AES-CTR (256, 192, 128) |
| MACs | HMAC-SHA2-512 and 256, ETM | HMAC-SHA2-256, ETM and plain | HMAC-SHA2-512 and 256, no ETM |
| MaxAuthTries | 3 | 4 | 5 |
| fail2ban sshd jail | 3 retries, 20 minute ban | 3 retries, 20 minute ban | 5 retries, 30 minute ban |

Conservative is the compatibility step down from standard: it drops
the post-quantum key exchange, the AES-GCM cipher, and the SHA-512
MAC, and it adds explicit forwarding restrictions (`X11Forwarding`,
`AllowAgentForwarding`, `AllowTcpForwarding` all no). Its own summary
states the trade: compatibility over post-quantum resistance.

Legacy is for systems whose OpenSSH is too old for the modern stack.
It accepts password or public-key authentication
(`AuthenticationMethods password publickey`) and adds the controls
that password auth needs: a pwquality policy (minimum length 14, all
four character classes required, enforcing) and pam_faillock account
lockout (5 failures locks the account for 900 seconds). Set the
`michael` password immediately after running it
(`sudo passwd michael`), and watch fail2ban with
`fail2ban-client status sshd`.

### v1 versus v1.1

Within each variant, v1.1 changes two things relative to v1:

- The auditd rules also watch the SSH host key files (the Ed25519 key
  pair, or the RSA pair in legacy).
- Log rotation tightens for SD-card systems: the auth log rotates at
  14 days instead of 30, with mode 600 on the rotated file, and a
  second logrotate entry covers `/var/log/audit/audit.log` the same
  way. Note that the v1.1 scripts' own end-of-run summary still prints
  the old 30-day line; the written config is 14 days.

The legacy variant has no v1.1 release (its line runs v1 to v1.2);
the v1.1 notes above describe the standard and conservative step.

After any variant, run `sudo lynis audit system` for the follow-up
audit, as the scripts themselves suggest.

## SSH access toolkit

The scripts that move keys between a workstation and the fleet. The
fleet in every script is pi0 to pi4 plus neo1 at 192.168.0.100 to 105,
and the login user is `michael`.

### New workstation, in order

1. Controller setup: `ssh_setup_new_box-v1.3.sh` (dnf and apt family
   boxes; v1.0 was Rocky-family only). It installs keychain (on dnf,
   enabling EPEL if the package is not in the enabled repos; on apt,
   refreshing the package lists and retrying), adds the keychain eval
   line to `~/.bashrc`, generates `~/.ssh/id_ed25519` if missing,
   loads the key into the persistent agent (passphrase asked once),
   and copies the public key to all six nodes with ssh-copy-id,
   using a 5-second connect timeout so an off-fleet run fails fast
   on unreachable hosts, and continuing through failures: every
   host gets its attempt, and any host the key did not reach is
   named in a closing warning. Idempotent; safe to re-run.
1. If the workstation already has a key and agent setup, use
   `send_keys.sh` instead for step one's copy phase. It loops the six
   hosts with ssh-copy-id, prompting for the `michael` password on
   each host unless the key is already installed, and skips hosts that
   already carry the key. Note that it reads `~/.ssh/id_rsa.pub`
   specifically, while `ssh_setup_new_box-v1.3.sh` works with
   ed25519; point the file variable at the right public key before
   running.
1. Pre-trust the fleet: `add_known_hosts.sh` appends an ssh-keyscan of
   every host to `~/.ssh/known_hosts` (hashed), so first connections
   do not stop at the confirmation prompt. It appends blindly:
   re-running duplicates entries, and if a host was rebuilt, clean its
   old entries out of the file first.
1. One host outside the fleet (a new VPS, a rebuilt box):
   `./setup_key_access.sh <remote_ip>`. It logs in as `michael` over
   SSH and appends this machine's `~/.ssh/id_rsa.pub` to the remote
   `~/.ssh/authorized_keys`, creating the directory with mode 700 and
   the file with mode 600 if needed. Re-running appends a duplicate
   key line: harmless but untidy.

### export_ssh.sh: host identity backup

Run on a host, as root, when that host's SSH identity needs to survive
a rebuild. It collects, into a staging directory under `/tmp`:

- `host_keys/`: every `/etc/ssh/ssh_host_*` file (public and private
  keys) plus `sshd_config`.
- `user_keys/<user>/`: the `authorized_keys` of root and of every user
  under `/home`.
- `SOURCE_IDENTITY.txt`: hostname, export date, OS version, SSH
  version.
- `selinux_contexts.txt` on RHEL-family systems only: the SELinux
  contexts of the host keys.

It then writes `ssh-backup-<hostname>-<timestamp>.tar.gz` into the
current directory, mode 600, verifies the tarball lists cleanly, and
writes a `.tar.gz.sha256` checksum file beside it. The staging
directory is deleted.

Handle the tarball as private key material: it contains the host's
private keys, and it is not encrypted. No restore script ships in this
folder; the layout above is the restore map (checksum first, then
host keys back to `/etc/ssh`, authorized_keys back to each user's
`.ssh`, SELinux contexts reapplied on RHEL-family targets).

## Fleet password cycle

`cycle_fleet_passwords.sh` is the bash form of the fleet password
cycle whose Ansible form is the password_cycle kit in
`ansible/playbooks/accounts/password_cycle/`. It performs the same
cycle from the controller over SSH and with the same safety
semantics:

- Password values are runtime-injected only, from a vars file
  outside the repo in the same shape as the kit's
  `passwords.example.yml` (one unique 32-character value per host
  per account, generated in the vault). No secret value is in the
  repo, in the script, or in its output.
- A pre-flight validates every selected host and account before
  anything changes anywhere; a bad vars file changes nothing.
- The cycle connects as root with the fleet key
  (`~/.ssh/pi_cluster_key` by default), creates any missing
  account (home directory, `/bin/bash`), writes the passwordless
  sudo drop-ins for `michael` and `ansible` (visudo-validated),
  then sets the `root`, `michael`, and `ansible` passwords by
  piping the values to the remote `chpasswd` on stdin — never in
  a command line, never logged. sshd is not restarted.
- The first host failure aborts the run. After the cycle, the
  script verifies each host the way `verify_cycle_creds.yml`
  does: reachable as `ansible` with sudo to root, a set password
  for all three accounts, and the sshd hardening in effect
  (`PermitRootLogin prohibit-password`,
  `PasswordAuthentication no`).

```bash
./cycle_fleet_passwords.sh --passwords-file ~/passwords.yml --limit neo1
./cycle_fleet_passwords.sh --passwords-file ~/passwords.yml
./cycle_fleet_passwords.sh --passwords-file ~/passwords.yml --verify-only
```

Pilot on one host first (`neo1` is the canary), keep the vars file
until the whole fleet verifies, then shred it. `--dry-run`
validates the vars file and prints the plan without connecting.
There is no Docker form: the cycle is a controller-side operation
driven by vault-held secrets.

## ⚠️ ssh_reset_defaults.sh: destructive, last resort only

This is not part of the bootstrap flow above. `ssh_reset_defaults.sh`
is recovery for a host whose SSH configuration is mangled beyond
repair, and it wipes the current hardening to get a known-good distro
baseline back. Run it as root, from the local console or an
out-of-band method, never over the SSH session it is about to restart.

What it does, in order:

1. Backs up the current config files and host key pairs, plus
   `/etc/ssh/ssh_known_hosts` and `/root/.ssh/authorized_keys`, to
   `/root/ssh_backup`. Verify that backup exists before relying on
   the reset.
1. Overwrites `/etc/ssh/sshd_config`, `/etc/ssh/ssh_config`, and
   `/etc/ssh/moduli` from `/usr/share/openssh/sshd_config`.
1. Regenerates any missing host key pairs (RSA, ECDSA, Ed25519).
   Existing keys are kept.
1. Empties `/etc/ssh/ssh_known_hosts` and
   `/root/.ssh/authorized_keys`. Key-based root login is gone until
   keys are re-added, and clients will see host key warnings wherever
   keys changed.
1. Restarts sshd.

After a reset, re-harden with the secure-server-init variant that
fits the host, then rebuild key access with the toolkit above.

## repo_public_check.sh

A read-only heuristic scan to run before a repo goes public. It scans
tracked files and, unless told otherwise, the full git history,
because deleted content stays in history.

```bash
./repo_public_check.sh [--no-history] [path-to-repo]
```

With no path it scans the current directory. It must be a git repo,
and git must be installed; both failures are exit 1, as is an unknown
option. `-h` or `--help` prints the header comment and usage.

What it checks, in seven sections:

1. Sensitive filenames among tracked files: `.env` files, `.pem`,
   `.key`, `.p12`, `.pfx`, private key filenames (`id_rsa`, `id_dsa`,
   `id_ecdsa`, `id_ed25519`), `credentials.json`, `secret(s).yml` or
   `.yaml`, and vault password files. Names ending in `.example`,
   `.sample`, `.template`, or `.dist` are treated as intentional
   templates and skipped.
1. Secret patterns in current tracked files: AWS access keys and
   secret key assignments, GitHub, GitLab, Slack, and Stripe tokens,
   private key blocks, PuTTY key files, URLs with embedded
   credentials, and generic password and API key assignments.
1. The same secret patterns across all of git history, deduplicated so
   one leaked line prints once rather than once per commit. Findings
   here need `git filter-repo` or BFG to purge; deleting the file is
   not enough.
1. Internal hostnames and private IPs in current files: names under
   internal-style suffixes (`.internal`, `.corp`, `.intranet`, `.lan`,
   `.local`, `.home.arpa`, `.invalid`) and RFC1918 addresses. These
   are warnings, not blockers.
1. Oversized blobs across all history: warn at 50MB, fail at 100MB
   (the GitHub hard block).
1. `.gitignore` hygiene: warns if there is no root `.gitignore` or it
   does not cover `.env`, and warns about untracked sensitive-named
   files that a careless `git add -A` could sweep in.
1. Contributor emails: every author email in history, listed as info,
   because they become public with the repo.

Two safeguards on the output itself: placeholder-looking values
(`changeme`, `example`, `<...>` spans, template expressions, and
similar) are filtered out before reporting, and matched secrets are
masked to `<redacted>`, so the output is safe to share.

Exit codes:

| Code | Meaning |
| --- | --- |
| 0 | No blocking findings. Warnings may exist; review them before publishing |
| 2 | Blocking findings. Do not make the repo public until they are resolved |
| 1 | Usage or environment error (not a git repo, git missing, bad option) |

The scan is heuristic, as its header states: a clean verdict means
nothing matched known patterns, not that the repo is provably safe.
Every finding needs human review. The nightly public-repo audit runs
this script as its security pass, and it is worth running by hand
before any repo changes visibility.

## assess-java4shell-v1.1.0.sh

Read-only host assessment for Java4Shell (CVE-2026-114938), the JVM
Base64-decoder overflow. It runs Checks 1 and 2 of the companion guide
(`java4shell-assessment-guide-v1.0.md`, in this folder): the Java
version against the affected ranges (17.0.6 to <17.0.21.1,
21.x <21.0.13.1, 25.x <25.0.5.1, 27.x <27.0.1.1, plus a flag for the
Java 8 Performance Pack build), and the CPU for the four flags the
vulnerable decoder needs (avx512f, avx512bw, avx512vbmi, bmi2).
Check 3, reachability, is an application question; the script prints
it as a reminder, never a verdict.

`--java PATH` assesses one runtime, `--scan DIR` assesses every
`*/bin/java` under a tree (an /app folder of bundled runtimes is one
command), and `--cpuinfo FILE` overrides the cpuinfo source. With
neither flag it assesses every `java` on PATH plus
`/usr/lib/jvm/*/bin/java`, de-duplicated by resolved path. Run it
inside any VM or container in question: only the guest's own cpuinfo
settles the CPU check.

| Code | Meaning |
| --- | --- |
| 0 | No exposed runtime found |
| 1 | At least one runtime meets Checks 1+2 |
| 2 | Usage or input error |

## assess-sshole-v1.2.sh

Read-only host assessment for CVE-2026-123158 ("sshole"), the OpenSSH
password-authentication bypass on musl libc without PAM. Six steps:
sshd present; musl vs glibc; patched package (the Alpine branch table
from the advisory, or the upstream 10.6p2 floor judged from the
banner); PAM out of the path; PasswordAuthentication on; and the
account conditions in /etc/shadow — a `*` account plus a $5$/$6$ hash
account, with root's `*` discounted unless PermitRootLogin is yes.
Run as root for the complete result; without root the shadow checks
report NOT CHECKED and the verdict is INDETERMINATE unless another
step already clears the host. The verdict covers the installed
package: an upgraded package with an unrestarted sshd is still the
old daemon.

| Code | Meaning |
| --- | --- |
| 0 | NOT AFFECTED |
| 1 | VULNERABLE |
| 2 | INDETERMINATE (a check could not run) |

v1.2 fixes the banner patch-level parse: v1.1 read the "p" in a
banner's ", OpenSSL ..." suffix and judged every 10.6p2 host
unpatched.

## assess-phpaftershell-v1.0.sh

Read-only host assessment for phpAfterShell (CVE-2026-126714) and
the two companion flaws fixed in the same PHP builds
(CVE-2026-115560, CVE-2026-129289). Checks every PHP binary it can
find against the affected ranges (8.2 before 8.2.36, 8.3 before
8.3.37, 8.4 before 8.4.28, 8.5 before 8.5.13) and, for affected
builds, whether the published exposure path is open (file-based
sessions with upload progress enabled). Prints EXPOSED, ACTION
NEEDED, or NOT AFFECTED per host; exit 0/1/2. Distro backports can
carry the fix under an upstream version number, so confirm an
AFFECTED verdict against the package changelog before treating it
as final.

## quantum_verify-v1.0.sh

Read-only verification that a host negotiates post-quantum
protection, one verdict line per leg: SSH hybrid key exchange
(mlkem768x25519-sha256 or sntrup761x25519-sha512, live or
config-verified), the Proton Mail post-quantum opt-in (operator
attestation — no local probe exists for an account setting),
WireGuard preshared keys (presence counted, values never printed),
and OpenSSL 3.5 or later with ML-KEM available. Every leg reports
PASS, FAIL with the fix named, or NOT EXECUTED; a leg that cannot
be measured is never counted as a pass.

## pack_encrypted_7z-v1.0.sh

Packs a file or folder into an AES-256 7z archive with header
encryption on, for upload to provider-key cloud storage. With
header encryption on, the archive's file list is encrypted along
with the contents, so neither the material nor its filenames are
visible to the provider.

```bash
./pack_encrypted_7z-v1.0.sh <path-to-pack> [archive-name]
./pack_encrypted_7z-v1.0.sh --verify <archive.7z>
```

The passphrase is entered at 7-Zip's own interactive prompt: the
script passes -p with no value and lets 7z do the asking, so the
passphrase never appears on a command line, in a file, or in a
log. Pack mode writes the archive into the current directory
(default name: `<source>_packed_YYYY-MM-DD.7z`), refuses to
overwrite an existing file, and then verifies the new archive
before reporting success. Verify mode runs the same two checks
on an existing archive:

- Opacity: a listing attempt with an empty passphrase must fail
  and show no filenames (the header-encryption proof).
- Integrity: a test run with the real passphrase (7z prompts
  again) must report everything OK.

An archive that fails either check is not safe to upload. The
7z lookup tries 7z, then 7zz on PATH, then
~/workspace/tools/bin/7zz.

## Guides

- `ssh_hardening_bernstein_stack-v2.1.md` — The Bernstein SSH hardening stack guide.
