# SSH Hardening Guide: The Bernstein Stack — Definitive Consolidated Edition

Version 2.1. This document consolidates and supersedes two earlier
documents: `ssh_hardening_bernstein_stack.md` (the implementation guide)
and `ssh_hardening_bernstein_stack_testing.md` (the RAM-based test
environment guide). Both originals were retired on 2026-12-04, after a
line-by-line verification that this edition subsumes them. This edition
is aligned with the shipped `secure_server_init-v1.4.sh`
script: where the old guide and the shipped code disagreed, the code
won, and every such case is documented in section 11. Version 2.1
records the drop-in precedence fix that landed in the scripts in
PR #189 (2026-12-05); see section 11.1.

The deployment enforces Ed25519 keypairs and the Bernstein cipher stack
across Debian and RHEL environments, delivered as an OpenSSH drop-in
file so the vendor-supplied main configuration is never edited on
Debian, and is edited in exactly one place on RHEL.

## Table of Contents

- [1. Overview and Threat Rationale](#1-overview-and-threat-rationale)
- [2. The Stack](#2-the-stack)
   - [2.1 Stack Definition](#21-stack-definition)
   - [2.2 How sshd Reads Configuration](#22-how-sshd-reads-configuration)
   - [2.3 RHEL System-Wide Crypto Policies](#23-rhel-system-wide-crypto-policies)
- [3. Prerequisites and Lockout Warnings](#3-prerequisites-and-lockout-warnings)
- [4. Client-Side Key Generation](#4-client-side-key-generation)
- [5. The sshd Drop-In](#5-the-sshd-drop-in)
- [6. Server Enforcement Scripts](#6-server-enforcement-scripts)
   - [6.1 Debian](#61-debian)
   - [6.2 RHEL 8 and 9](#62-rhel-8-and-9)
- [7. Validation](#7-validation)
   - [7.1 Syntax Test](#71-syntax-test)
   - [7.2 Effective Configuration Dump](#72-effective-configuration-dump)
   - [7.3 Live Negotiation Proof](#73-live-negotiation-proof)
- [8. RAM-Based Test Environment](#8-ram-based-test-environment)
   - [8.1 Environment Preparation](#81-environment-preparation)
   - [8.2 Key Generation in the Test Environment](#82-key-generation-in-the-test-environment)
   - [8.3 Deployment in the Test Environment](#83-deployment-in-the-test-environment)
   - [8.4 Verification in the Test Environment](#84-verification-in-the-test-environment)
   - [8.5 Failure Simulation and Rollback Test](#85-failure-simulation-and-rollback-test)
   - [8.6 Cleanup and Conclusion](#86-cleanup-and-conclusion)
- [9. Unified Emergency Rollback](#9-unified-emergency-rollback)
- [10. Success Criteria](#10-success-criteria)
- [11. Relationship to the Shipped Scripts](#11-relationship-to-the-shipped-scripts)
   - [11.1 secure_server_init Standard Variant](#111-secure_server_init-standard-variant)
   - [11.2 secure_server_init Conservative Variant](#112-secure_server_init-conservative-variant)
   - [11.3 ssh_setup_new_box](#113-ssh_setup_new_box)
- [Appendix A. Algorithm Availability by OpenSSH Version](#appendix-a-algorithm-availability-by-openssh-version)
- [Appendix B. Sources](#appendix-b-sources)

## 1. Overview and Threat Rationale

The stack is named for Daniel J. Bernstein: Ed25519, Curve25519, and
ChaCha20-Poly1305 are his designs, and the post-quantum half of the key
exchange, Streamlined NTRU Prime (sntrup761), is a design he
co-authored. The deployment restricts sshd to those algorithms and to
public-key authentication only:

- Key exchange is the urgent layer. A recorded SSH session can be
  decrypted later if a cryptographically relevant quantum computer
  breaks the classical key exchange (harvest now, decrypt later). The
  hybrid key exchange in section 2 closes that window today: the
  session key is derived from both the classical X25519 exchange and
  the post-quantum NTRU Prime exchange, so the session stays safe as
  long as either half holds.
- Authentication is on a slower clock. A login signature cannot be
  forged retroactively, so Ed25519 user and host keys remain the
  correct choice now even though they are classical algorithms.
  Post-quantum signature support in OpenSSH is experimental (see
  Appendix A) and is out of scope for this guide.
- Symmetric crypto needs no action. ChaCha20-Poly1305 is not weakened
  in any practical way by known quantum attacks.

Configuration is delivered as a drop-in file,
`/etc/ssh/sshd_config.d/01-bernstein-stack.conf`, to maintain strict
context isolation: the packaged `/etc/ssh/sshd_config` is left alone
(on RHEL, one include line in one vendor drop-in is commented out
instead; see section 2.3).

## 2. The Stack

### 2.1 Stack Definition

| Layer | Enforced value | sshd directive |
| --- | --- | --- |
| Host key | Ed25519 only | `HostKey`, `HostKeyAlgorithms` |
| User keys | Ed25519 only | `PubkeyAcceptedAlgorithms` |
| Key exchange | `sntrup761x25519-sha512@openssh.com`, then `curve25519-sha256` | `KexAlgorithms` |
| Cipher | `chacha20-poly1305@openssh.com` | `Ciphers` |
| MAC | `hmac-sha2-256-etm@openssh.com`, then `hmac-sha2-256` | `MACs` |
| Authentication | Public key only, no passwords | `AuthenticationMethods`, `PasswordAuthentication` |

Notes on the table:

- The key exchange is a hybrid: `sntrup761x25519-sha512@openssh.com`
  runs the post-quantum sntrup761 KEM and the classical X25519
  exchange together and derives the session key from both.
  `curve25519-sha256` remains in the list as the fallback for clients
  too old to offer the hybrid (anything older than OpenSSH 8.5); with
  a current client it is never negotiated, because the hybrid is
  listed first and sshd and ssh both prefer the first mutually
  supported algorithm.
- `curve25519-sha256@libssh.org` is the same Curve25519 exchange under
  the name the libssh library uses. It appeared in the v1 guide's list;
  it is omitted here to match the shipped script exactly. No
  capability is lost.
- ChaCha20-Poly1305 is an AEAD cipher: integrity is built in, the
  negotiated connection reports `MAC: <implicit>`, and the `MACs`
  list does not engage for it. The MAC list is retained as
  defense-in-depth: it governs any future non-AEAD cipher added to
  the list, and it documents intent. The encrypt-then-MAC variant
  (`-etm@openssh.com`) is listed first.
- Restricting `HostKeyAlgorithms` and `PubkeyAcceptedAlgorithms` to
  `ssh-ed25519` is what makes the Ed25519-only policy complete: a
  `HostKey` line alone still leaves sshd willing to accept other key
  types a client offers.

### 2.2 How sshd Reads Configuration

Drop-in precedence is the mechanism this whole guide rests on, and it
is the opposite of most configuration files:

- Per sshd_config(5): unless a keyword's own description says
  otherwise, **the first obtained value is used**. Later lines setting
  the same keyword are ignored. (A few keywords, such as `HostKey`,
  `Port`, and `ListenAddress`, accept multiple values and accumulate
  instead.)
- An `Include` directive splices the matched files into the
  configuration at the point where the `Include` appears, in lexical
  (alphabetical) order.
- Debian, Ubuntu, RHEL, and Fedora all ship `/etc/ssh/sshd_config`
  with `Include /etc/ssh/sshd_config.d/*.conf` at the top. Drop-ins
  are therefore read before the rest of the main file, and among
  drop-ins the lowest filename wins. That is why this guide's file is
  named `01-bernstein-stack.conf`: it is obtained before vendor
  drop-ins such as RHEL's `50-redhat.conf` and cloud-init's
  `50-cloud-init.conf`, both of which would otherwise win any keyword
  they also set.
- A drop-in only takes effect if the `Include` line is present.
  Verify it before relying on any of this (section 7.2 shows how).
- Never trust the file you wrote; trust the effective configuration.
  `sshd -T` (section 7.2) prints what sshd will actually use after
  all includes are resolved.

### 2.3 RHEL System-Wide Crypto Policies

On RHEL (and its rebuilds), sshd's algorithm lists normally come from
the system-wide crypto policies, not from sshd's own defaults:

- The generated file `/etc/crypto-policies/back-ends/opensshserver.config`
  supplies the `Ciphers`, `MACs`, `KexAlgorithms`, and
  `PubkeyAcceptedAlgorithms` lists. It is regenerated whenever
  `update-crypto-policies` runs.
- On RHEL 9 that file is pulled in by an `Include` line inside
  `/etc/ssh/sshd_config.d/50-redhat.conf`. It is **not** a line in
  `/etc/ssh/sshd_config` itself. RHEL 8 builds vary by update level;
  locate the line with `grep` before assuming where it lives.
- The v1 guide's RHEL script ran `sed` against `/etc/ssh/sshd_config`
  to comment that include out. On RHEL 9 the line is not in that file,
  so the `sed` matched nothing and silently did nothing: the
  decoupling never happened. The corrected script in section 6.2
  finds the include wherever it actually is and comments it there.
- Because `01-bernstein-stack.conf` sorts before `50-redhat.conf`,
  the drop-in's explicit algorithm lists are obtained first and win
  over the policy lists even if the include is left in place. The
  decoupling step is still performed, for one reason: it makes the
  override total and obvious. With the include active, any keyword
  the drop-in does not set (for example `GSSAPIAuthentication`-adjacent
  KEX entries in the policy file) silently comes from policy, and a
  future `update-crypto-policies --set` could change behavior the
  operator believes is pinned.
- The alternative Red Hat-supported route is to change the policy
  itself with `update-crypto-policies`. That is a system-wide change
  affecting every consumer of the policy, not just sshd, and is out
  of scope here; this guide deliberately overrides sshd only.
- Compliance note: some baselines (the CIS RHEL benchmark, via the
  ComplianceAsCode rule `sshd_include_crypto_policy`) require the
  crypto-policy include to be present. Commenting it out is a
  deliberate, documented deviation on hosts hardened with this guide;
  expect the finding and be ready to cite this section.

## 3. Prerequisites and Lockout Warnings

The enforcement scripts set `PermitRootLogin prohibit-password` and
`PasswordAuthentication no`. Read this section before running anything.

- [ ] Console or out-of-band access to the target is confirmed working
   - VNC, IPMI, hypervisor console, or physical access
   - If SSH locks you out, the console is the only way back in
- [ ] An Ed25519 public key is already deployed for every account you
  will use after hardening
   - `/root/.ssh/authorized_keys` for root, or your administrative
     user's `~/.ssh/authorized_keys`
   - **If the key is not in place before the daemon restarts, remote
     SSH access is severed and only the console can restore it**
- [ ] Key-based login with that exact key has been tested successfully
  in a separate session while password login was still available
- [ ] Your current session stays open until a brand-new login has been
  proven against the hardened configuration (section 7.3)
- [ ] You know which OS family the target runs, and you have the
  matching script from section 6
- [ ] On RHEL: you have read section 2.3 and accept the crypto-policy
  decoupling and its compliance implication

## 4. Client-Side Key Generation

Passphrase protection is a client-side property: the server cannot
verify, require, or even detect that a private key is
passphrase-protected. Generate keys with an elevated KDF round count
so a stolen key file is expensive to brute-force. Per ssh-keygen(1),
`-a` sets the number of bcrypt_pbkdf rounds used when the private key
is saved; higher numbers mean slower passphrase verification and
increased resistance to brute-force cracking if the key is stolen.
The current upstream default is 32 rounds; this guide uses 100. The
rounds protect the key file at rest only — they do not change the
strength of the key itself.

```bash
ssh-keygen -t ed25519 -a 100 -C "admin@production-host" -f ~/.ssh/id_ed25519
ssh-copy-id -i ~/.ssh/id_ed25519.pub user@target-server
```

- [ ] Generate the keypair with the command above (it prompts for a
  passphrase; use a strong one)
- [ ] Copy the public key to every target **before** hardening it
- [ ] Test the key login in a fresh session before proceeding

Existing keys can be re-wrapped at 100 rounds without changing the
keypair: `ssh-keygen -p -a 100 -f ~/.ssh/id_ed25519`.

## 5. The sshd Drop-In

This is the exact file both enforcement scripts install as
`/etc/ssh/sshd_config.d/01-bernstein-stack.conf`. It is reproduced
here so the policy can be reviewed without reading the scripts.

```text
HostKey /etc/ssh/ssh_host_ed25519_key
HostKeyAlgorithms ssh-ed25519
PubkeyAcceptedAlgorithms ssh-ed25519
AuthenticationMethods publickey
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitEmptyPasswords no
PermitRootLogin prohibit-password
MaxAuthTries 4
LoginGraceTime 30
X11Forwarding no
AllowAgentForwarding no
AllowTcpForwarding no

KexAlgorithms sntrup761x25519-sha512@openssh.com,curve25519-sha256
Ciphers chacha20-poly1305@openssh.com
MACs hmac-sha2-256-etm@openssh.com,hmac-sha2-256
```

Changes from the v1 guide's drop-in, each deliberate:

- `KexAlgorithms` now leads with the hybrid post-quantum algorithm.
  The v1 line listed classical Curve25519 only, even though the
  shipped `secure_server_init-v1.4.sh` has led with the sntrup761
  hybrid all along. The name is written in its full
  `sntrup761x25519-sha512@openssh.com` form because the short form
  exists only from OpenSSH 9.9 (Appendix A); the full form works on
  every version that supports the algorithm at all.
- `HostKeyAlgorithms` and `PubkeyAcceptedAlgorithms` added, matching
  the shipped script, so the Ed25519-only policy covers key types and
  not just the host key file.
- `KbdInteractiveAuthentication no` added, matching the shipped
  script. `PasswordAuthentication no` alone does not close the
  keyboard-interactive (PAM challenge-response) path.
- On OpenSSH 9.9 or newer you may add `mlkem768x25519-sha256` at the
  head of the `KexAlgorithms` list if you prefer the NIST-standardized
  hybrid; it is the default there for a reason. The shipped fleet
  script does not list it, so this guide does not either — the line
  above is the fleet standard. Do not add it on older versions: an
  unknown algorithm name in the list makes sshd fail to start.

## 6. Server Enforcement Scripts

Both scripts require root, back up before touching anything, generate
the Ed25519 host key if it is missing, install the drop-in from
section 5, validate with `sshd -t`, and only then restart the daemon.
Two corrections apply to both scripts relative to v1:

- Backups are named with a full timestamp
  (`sshd_config.bak.YYYY-MM-DD-HHMMSS`). The v1 scripts used the date
  only, so a second run on the same day overwrote the first run's
  backup — and a later rollback would have restored an
  already-modified configuration while reporting success.
- The drop-in directory is created if missing (`mkdir -p`), so the
  scripts also work on minimal installs.

### 6.1 Debian

Save as `debian_ssh_harden.sh` and execute with root privileges.

```bash
#!/usr/bin/env bash
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
    echo ">> FATAL: Script must be executed as root." >&2
    exit 1
fi

echo ">> Enforcing Bernstein Cipher Stack on Debian SSHD..."

# 1. Backup primary configuration
cp /etc/ssh/sshd_config "/etc/ssh/sshd_config.bak.$(date +%F-%H%M%S)"

# 2. Ed25519 Host Key Generation & Safety Check
if [[ ! -f /etc/ssh/ssh_host_ed25519_key ]]; then
    echo ">> Generating Ed25519 Host Key..."
    ssh-keygen -t ed25519 -f /etc/ssh/ssh_host_ed25519_key -N ""
fi

# 3. Inject Drop-in Configuration
mkdir -p /etc/ssh/sshd_config.d
cat << 'EOF' > /etc/ssh/sshd_config.d/01-bernstein-stack.conf
HostKey /etc/ssh/ssh_host_ed25519_key
HostKeyAlgorithms ssh-ed25519
PubkeyAcceptedAlgorithms ssh-ed25519
AuthenticationMethods publickey
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitEmptyPasswords no
PermitRootLogin prohibit-password
MaxAuthTries 4
LoginGraceTime 30
X11Forwarding no
AllowAgentForwarding no
AllowTcpForwarding no

KexAlgorithms sntrup761x25519-sha512@openssh.com,curve25519-sha256
Ciphers chacha20-poly1305@openssh.com
MACs hmac-sha2-256-etm@openssh.com,hmac-sha2-256
EOF

# 4. Validation and Robust Restart
if sshd -t; then
    echo ">> Syntax Validated. Restarting SSH Daemon..."
    systemctl restart ssh
    echo ">> SUCCESS. CRITICAL: Ensure your current session has a secondary shell open."
else
    echo ">> FATAL: SSHD syntax validation failed. Aborting." >&2
    exit 1
fi
```

### 6.2 RHEL 8 and 9

Save as `rhel_ssh_harden.sh` and execute with root privileges. The
RHEL script additionally decouples sshd from the system-wide crypto
policies (section 2.3). Note what changed from v1: the decoupling
`sed` no longer targets `/etc/ssh/sshd_config`, because on RHEL 9 the
crypto-policy include is not in that file. The script locates the
include wherever it lives — `/etc/ssh/sshd_config` on some RHEL 8
builds, `/etc/ssh/sshd_config.d/50-redhat.conf` on RHEL 9 — backs up
each file it is about to touch, and comments the line there. If the
include is found nowhere, the script says so and continues: the
`01-` drop-in still wins the keywords it sets (section 2.2).

```bash
#!/usr/bin/env bash
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
    echo ">> FATAL: Script must be executed as root." >&2
    exit 1
fi

echo ">> Enforcing Bernstein Cipher Stack on RHEL SSHD..."

TIMESTAMP="$(date +%F-%H%M%S)"

# 1. Backup primary configuration
cp /etc/ssh/sshd_config "/etc/ssh/sshd_config.bak.${TIMESTAMP}"

# 2. Decouple OS Crypto Policies
# Find the crypto-policy include wherever this build keeps it and
# comment it out in that file. Back up each file before editing it.
CRYPTO_INCLUDE='Include /etc/crypto-policies/back-ends/opensshserver.config'
DECOUPLED=0
for candidate in /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf; do
    [[ -f "${candidate}" ]] || continue
    if grep -q "^${CRYPTO_INCLUDE}" "${candidate}"; then
        cp "${candidate}" "${candidate}.bak.${TIMESTAMP}"
        sed -i "s|^${CRYPTO_INCLUDE}|#${CRYPTO_INCLUDE}|g" "${candidate}"
        echo ">> Crypto-policy include commented out in ${candidate}"
        DECOUPLED=1
    fi
done
if [[ "${DECOUPLED}" -eq 0 ]]; then
    echo ">> WARNING: Crypto-policy include not found. It may already be"
    echo ">> decoupled, or this build wires policies differently."
    echo ">> The 01- drop-in still takes precedence for the keywords it sets."
fi

# 3. Ed25519 Host Key Generation & Safety Check
if [[ ! -f /etc/ssh/ssh_host_ed25519_key ]]; then
    echo ">> Generating Ed25519 Host Key..."
    ssh-keygen -t ed25519 -f /etc/ssh/ssh_host_ed25519_key -N ""
fi

# 4. Inject Drop-in Configuration
mkdir -p /etc/ssh/sshd_config.d
cat << 'EOF' > /etc/ssh/sshd_config.d/01-bernstein-stack.conf
HostKey /etc/ssh/ssh_host_ed25519_key
HostKeyAlgorithms ssh-ed25519
PubkeyAcceptedAlgorithms ssh-ed25519
AuthenticationMethods publickey
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitEmptyPasswords no
PermitRootLogin prohibit-password
MaxAuthTries 4
LoginGraceTime 30
X11Forwarding no
AllowAgentForwarding no
AllowTcpForwarding no

KexAlgorithms sntrup761x25519-sha512@openssh.com,curve25519-sha256
Ciphers chacha20-poly1305@openssh.com
MACs hmac-sha2-256-etm@openssh.com,hmac-sha2-256
EOF

# 5. Validation and Robust Restart
if sshd -t; then
    echo ">> Syntax Validated. Restarting SSH Daemon..."
    systemctl restart sshd
    echo ">> SUCCESS. WARNING: System Crypto Policy for SSH is now overridden."
else
    echo ">> FATAL: SSHD syntax validation failed. Aborting." >&2
    exit 1
fi
```

One RHEL operational note: if the host also runs a firewall, confirm
SSH is allowed before restarting (`firewall-cmd --permanent
--add-service=ssh && firewall-cmd --reload`). The stack changes
algorithms, not ports, so an already-working SSH rule is sufficient.

## 7. Validation

Run all three legs after any deployment. A deployment is not verified
until leg 7.3 passes from a new session.

### 7.1 Syntax Test

```bash
sshd -t
```

- [ ] Exit code 0 and no output (silence is success)
- [ ] If it names a file and line, fix that line; do not restart the
  daemon until this passes

`sshd -t` checks the fully resolved configuration, including every
drop-in. Run it as root and call `sshd` by its absolute path
(`/usr/sbin/sshd -t`) in scripts and cron contexts where `PATH` may
not include it.

### 7.2 Effective Configuration Dump

```bash
sshd -T | grep -E '^(kexalgorithms|ciphers|macs|hostkeyalgorithms|pubkeyacceptedalgorithms|passwordauthentication|kbdinteractiveauthentication|permitrootlogin)'
```

- [ ] `kexalgorithms` begins with
  `sntrup761x25519-sha512@openssh.com`
- [ ] `ciphers` is exactly `chacha20-poly1305@openssh.com`
- [ ] `passwordauthentication` and `kbdinteractiveauthentication`
  both read `no`
- [ ] If any value is wrong, an earlier-obtained line set it first —
  list the drop-ins (`ls -1 /etc/ssh/sshd_config.d/`) and look for a
  file that sorts before `01-bernstein-stack.conf`, and on RHEL
  confirm the decoupling in section 6.2 actually happened

`sshd -T` requires a host to evaluate `Match` blocks against only if
the configuration uses them; this guide's configuration does not.

### 7.3 Live Negotiation Proof

From the client, in a new terminal, with your existing session still
open:

```bash
ssh -v -i ~/.ssh/id_ed25519 user@target-server 2>&1 | grep -E "cipher:|kex:"
```

- [ ] The connection succeeds with the key alone (no password prompt)
- [ ] The `kex: algorithm:` line reads
  `sntrup761x25519-sha512@openssh.com` (see section 10 for the one
  acceptable exception)
- [ ] The cipher lines read `chacha20-poly1305@openssh.com` with
  `MAC: <implicit>`
- [ ] Only after all three: close the original session

## 8. RAM-Based Test Environment

Validate the full cycle — deploy, verify, break, roll back — in a
stateless live environment before any production rollout. This
section is the consolidated form of the v1 testing guide. It uses the
exact scripts from sections 6 and 9; nothing here is a separate test
variant.

Target audience: the operator who will run the production rollout.
Objective: prove the Bernstein stack deploys, negotiates the expected
algorithms, and rolls back cleanly, in an environment where a total
lockout costs nothing.

### 8.1 Environment Preparation

Boot the target hardware or VM into a Live ISO (Debian NetInst,
Ubuntu Rescue, or SystemRescue) so the system runs entirely in RAM.
Any configuration error is wiped by the reboot at the end; there is
no persistent state to damage.

- [ ] Console access confirmed (VNC, IPMI, or physical
  monitor/keyboard)
   - If SSH locks you out mid-test, the rollback in section 9 runs
     from the console
- [ ] Booted into the live session
- [ ] OpenSSH server installed and running

For Debian/Ubuntu-based live ISOs:

```bash
apt update
apt install -y openssh-server
systemctl enable --now ssh
```

For RHEL/Fedora-based live ISOs (many minimal RHEL live images do not
include openssh-server; use a standard ISO or install it):

```bash
dnf install -y openssh-server
systemctl enable --now sshd
firewall-cmd --permanent --add-service=ssh && firewall-cmd --reload
```

### 8.2 Key Generation in the Test Environment

Run these commands in the live session, which acts as both server and
client for the test. Keys must exist and be authorized **before**
hardening, or the restart in section 8.3 locks the test session out
of its own loopback service.

```bash
mkdir -p ~/.ssh
chmod 700 ~/.ssh

ssh-keygen -t ed25519 -a 100 -N "testpassphrase" -C "admin@ram-test" -f ~/.ssh/id_ed25519

cat ~/.ssh/id_ed25519.pub >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys

echo ">> Pre-harden check: Testing local key auth..."
ssh -o StrictHostKeyChecking=accept-new -i ~/.ssh/id_ed25519 root@localhost echo "Key Auth Success"
```

- [ ] The pre-harden check prints `Key Auth Success` — do not proceed
  until it does

### 8.3 Deployment in the Test Environment

- [ ] Save the matching enforcement script from section 6 (6.1 for
  Debian-family, 6.2 for RHEL-family) to `/tmp` and make it executable
- [ ] Save the rollback script from section 9 to `/tmp` and make it
  executable — before you need it, not after

```bash
chmod +x /tmp/debian_ssh_harden.sh
/tmp/debian_ssh_harden.sh
```

Use `/tmp/rhel_ssh_harden.sh` on RHEL-family systems. Expect the
script's `SUCCESS` line; if `sshd -t` fails inside the script, the
daemon is never restarted and the still-running configuration is
unchanged — read the error, fix the drop-in, and re-run.

### 8.4 Verification in the Test Environment

Run the full validation from section 7 against the loopback service,
then the negotiation check. Open a new terminal for this; do not
reuse the deployment shell.

```bash
sshd -t
sshd -T | grep -E '^(kexalgorithms|ciphers|passwordauthentication)'
ssh -v -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -i ~/.ssh/id_ed25519 root@localhost 2>&1 | grep -E "kex:|cipher:"
```

The `UserKnownHostsFile=/dev/null` and disabled host-key checking are
test-only conveniences: the live environment's host keys are
ephemeral, so strict checking would report a spurious mismatch. Never
carry those flags into production use.

- [ ] `sshd -T` shows the stack values from section 7.2
- [ ] The negotiation output matches the passing output in section 10
- [ ] Password authentication is refused (log in with
  `-o PubkeyAuthentication=no -o PasswordAuthentication=yes` and
  confirm it fails)

### 8.5 Failure Simulation and Rollback Test

A rollback that has never been executed is a hypothesis. Break the
configuration deliberately and prove the rollback recovers it.

- [ ] Inject a syntax error into the active drop-in

```bash
echo "BadOption Yes" >> /etc/ssh/sshd_config.d/01-bernstein-stack.conf
```

- [ ] Confirm the configuration now fails validation

```bash
sshd -t
```

Expect a nonzero exit and an error naming the drop-in. Do **not**
restart the daemon to "trigger a crash": a restart with an invalid
configuration stops the running daemon and the replacement refuses to
start, taking SSH fully down. That behavior is exactly what the
enforcement scripts are built to prevent by validating first — the
failure this step needs to prove is the validation failure, and
`sshd -t` proves it without an outage. (The v1 testing guide
restarted the service at this point; in the RAM environment the
resulting outage is recoverable from the console, but it teaches the
wrong reflex for production.)

- [ ] Execute the rollback script from section 9

```bash
chmod +x /tmp/rollback_ssh.sh
/tmp/rollback_ssh.sh
```

- [ ] Verify recovery

```bash
sshd -t
systemctl status ssh
```

Use `systemctl status sshd` on RHEL-family systems. Success is:
`sshd -t` silent, the service active, the drop-in gone, and — on RHEL
— the crypto-policy include restored to its uncommented form.

### 8.6 Cleanup and Conclusion

Reboot the machine. Every change made in the live environment —
hardened configs, backups, test keys, logs — is wiped with the RAM
disk, leaving a pristine environment. If deployment, verification,
failure simulation, and rollback recovery all completed successfully,
the scripts are validated for production deployment.

## 9. Unified Emergency Rollback

Save as `rollback_ssh.sh` and execute with root privileges. The
rollback removes the drop-in and restores every file the enforcement
scripts modified, from backup:

- Debian: the main configuration was never modified, so removing the
  drop-in is the whole rollback.
- RHEL: the enforcement script may have commented the crypto-policy
  include in `/etc/ssh/sshd_config` or in a drop-in file. Each edited
  file was backed up first; the rollback restores each one.

Two corrections relative to the v1 rollback:

- The v1 script restored the **latest** backup. Combined with the v1
  backup naming (date only), a same-day second enforcement run
  overwrote the pristine backup, so the "latest" restore could return
  an already-modified file. Backups are now timestamped per run, and
  this script restores the **earliest** backup of each file — the
  state before the first enforcement run touched it.
- The v1 script only knew how to restore `/etc/ssh/sshd_config`. The
  corrected RHEL decoupling can edit a file inside
  `sshd_config.d/`, so this script restores backups from both
  locations.

```bash
#!/usr/bin/env bash
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
    echo ">> FATAL: Script must be executed as root." >&2
    exit 1
fi

echo ">> Initiating Emergency Rollback..."

# 1. Remove Drop-in Enforcement
rm -f /etc/ssh/sshd_config.d/01-bernstein-stack.conf

# 2. Restore every backed-up file from its EARLIEST backup.
# Backups are named <file>.bak.<timestamp>; the earliest timestamp is
# the state before the first enforcement run.
restore_earliest() {
    local target="$1"
    shopt -s nullglob
    local backups=("${target}".bak.*)
    shopt -u nullglob
    if [[ ${#backups[@]} -gt 0 ]]; then
        echo ">> Restoring ${target} from ${backups[0]}"
        cp "${backups[0]}" "${target}"
        return 0
    fi
    return 1
}

# Main configuration (RHEL decoupling may have edited it)
restore_earliest /etc/ssh/sshd_config || true

# Any drop-in the RHEL decoupling edited (e.g. 50-redhat.conf)
shopt -s nullglob
DROPIN_BACKUPS=(/etc/ssh/sshd_config.d/*.bak.*)
shopt -u nullglob
for backup in "${DROPIN_BACKUPS[@]}"; do
    restore_earliest "${backup%%.bak.*}" || true
done

# 3. Validate and Restart
if sshd -t; then
    echo ">> Syntax Validated."
    if systemctl list-unit-files ssh.service >/dev/null 2>&1; then
        systemctl restart ssh
    else
        systemctl restart sshd
    fi
    echo ">> Rollback Complete."
else
    echo ">> FATAL: Syntax error after rollback. Check logs manually." >&2
    exit 1
fi
```

After rollback, verify with section 7.2 that the effective
configuration no longer shows the stack values, and confirm a normal
login works before closing the console session.

## 10. Success Criteria

From the client, run the negotiation test from section 7.3. The
deployment passes only when **all** of the following hold:

- [ ] `sshd -t` exits 0 with no output
- [ ] `sshd -T` shows the effective values listed in section 7.2
- [ ] A new key-only login succeeds while the old session is still
  open, and password authentication is refused
- [ ] The verbose negotiation output matches the passing output below

Passing output:

```text
debug1: kex: algorithm: sntrup761x25519-sha512@openssh.com
debug1: kex: host key algorithm: ssh-ed25519
debug1: kex: server->client cipher: chacha20-poly1305@openssh.com MAC: <implicit> compression: none
debug1: kex: client->server cipher: chacha20-poly1305@openssh.com MAC: <implicit> compression: none
```

Reading the result:

- `kex: algorithm: curve25519-sha256` on a current client is a
  **fail**, not a pass: it means the post-quantum half never engaged.
  The one legitimate exception is a client older than OpenSSH 8.5,
  which cannot offer the hybrid at all — record that as a
  client-upgrade finding and re-test from a current client.
- `MAC: <implicit>` is correct and expected. ChaCha20-Poly1305 is an
  AEAD cipher; there is no separate MAC to negotiate (section 2.1).
- Any host key algorithm other than `ssh-ed25519` means the `HostKey`
  restriction did not take effect; check section 7.2 before anything
  else.

## 11. Relationship to the Shipped Scripts

This guide is the documented standard. Three shipped scripts touch
the same territory; this section records exactly how each one relates
to the guide, so a reader of the code is never surprised by the doc,
or the reverse.

### 11.1 secure_server_init Standard Variant

`secure_server_init-v1.4.sh` installs the stack as part of a full
server provisioning run. Its Bernstein block is the source of this
guide's corrected `KexAlgorithms` line. It differs from the guide's
drop-in in the following ways:

| Aspect | This guide | secure_server_init-v1.4.sh |
| --- | --- | --- |
| Drop-in filename | `01-bernstein-stack.conf` | `01-hardening.conf` |
| Root login | `prohibit-password` | `no` |
| Auth tries / grace | 4 / 30s | 3 / 20s, plus `MaxSessions 3` |
| User allowlist | none | `AllowUsers michael ansible` |
| Ciphers | ChaCha20-Poly1305 only | adds `aes256-gcm@openssh.com` |
| MACs | SHA2-256 EtM, then SHA2-256 | SHA2-512 EtM, then SHA2-256 EtM |
| Forwarding | three individual directives | `DisableForwarding yes` |
| Host key creation | generated if missing | referenced, not created |
| Extra settings | none | port, address family, keepalives, logging |

Two of those differences deserve emphasis:

- Earlier versions of the script (standard v1.3 and before, and the
  conservative and legacy variants alongside it) wrote the drop-in
  as `99-hardening.conf`. That name is safe on Debian-family
  systems, where no vendor drop-in competes with it, but on RHEL it
  was a real hazard: `50-redhat.conf` is obtained first
  (section 2.2), so the crypto-policy lists overrode the
  `99-hardening.conf` values for the keywords the policy sets, and
  the init script performed no decoupling. Fixed in PR #189
  (2026-12-05): standard v1.4, conservative v1.3, and legacy v1.2
  all write `01-hardening.conf`, obtained before `50-redhat.conf`,
  so the script's algorithm lists now win on RHEL exactly as this
  guide's `01-` procedure intends. The precedence was proven
  against a real sshd at fix time: under the `99-` name the policy
  list won; under the `01-` name the script's sntrup761 list won.
- The init script's `AllowUsers` line and root-login `no` are
  fleet-policy choices for Michael's servers, stricter than this
  guide's portable defaults. Neither is wrong; know which posture a
  given host is supposed to carry before "fixing" either one.

### 11.2 secure_server_init Conservative Variant

`secure_server_init_conservative-v1.1.sh` is the deliberate
classical-only variant. Its crypto block is the v1 guide's drop-in
exactly — Curve25519 key exchange with no post-quantum component,
ChaCha20-Poly1305 only, SHA2-256 MACs — and its own summary output
says so: "KexAlgorithms: curve25519-sha256 (no post-quantum)". Its
authentication posture matches this guide (root
`prohibit-password`, `MaxAuthTries 4`, `LoginGraceTime 30`). Use it
only where the hybrid is genuinely unavailable (OpenSSH older than
8.5) or explicitly out of policy, and record the exception: every
session to such a host carries the harvest-now-decrypt-later exposure
described in section 1.

### 11.3 ssh_setup_new_box

`ssh_setup_new_box-v1.3.sh` is a client-side provisioning script: it
installs keychain, generates an Ed25519 keypair if none exists, and
arranges for the key to be loaded into the agent at login. It sets no
server configuration and no algorithm lists, so there is nothing in
it to reconcile with the stack. One divergence from section 4: it
generates the keypair without `-a 100`. If a key it creates will be
used against hardened hosts, re-wrap it afterwards with
`ssh-keygen -p -a 100 -f ~/.ssh/id_ed25519` (the keypair itself does
not change).

## Appendix A. Algorithm Availability by OpenSSH Version

The drop-in in section 5 requires OpenSSH 8.5 or newer on the server:
below that, `sntrup761x25519-sha512@openssh.com` is an unknown
algorithm name and sshd refuses to start. Check with `ssh -V` before
deploying, and confirm any algorithm with `ssh -Q kex` (and
`ssh -Q cipher`, `ssh -Q mac`, `ssh -Q key`) on the actual host —
those lists are the ground truth for that build, including vendor
backports.

| OpenSSH | sntrup761 hybrid | ML-KEM hybrid | Notes |
| --- | --- | --- | --- |
| Older than 8.5 | not available | not available | Do not deploy this guide; use the conservative variant (section 11.2) |
| 8.5 to 8.9 | available, `@openssh.com` name only | not available | Present in the supported list but below the classical curves in the default preference order, so it is never negotiated unless listed first — which is what this guide's drop-in does |
| 9.0 to 9.8 | default key exchange | not available | Still only under the `@openssh.com` name |
| 9.9 | supported | `mlkem768x25519-sha256` added | The short name `sntrup761x25519-sha512` also appears from this version |
| 10.0 and later | supported | default key exchange | ML-KEM hybrid preferred by default; sntrup761 remains available |

Spot check performed during this consolidation: the OpenSSH 9.6p1
build on the author's workstation lists exactly
`sntrup761x25519-sha512@openssh.com` in `ssh -Q kex` and no ML-KEM
entry, matching the table.

Signatures: current OpenSSH has begun experimental work on
post-quantum authentication (the `mldsa44-ed25519` composite key type
appears in ssh-keygen(1)). It is not part of this stack: key exchange
is the harvest-now-decrypt-later surface, authentication is not
(section 1).

## Appendix B. Sources

Primary sources consulted for this edition:

- sshd_config(5), OpenSSH manual — first-obtained-value rule,
  `Include` semantics, drop-in processing order.
  <https://manpages.opensuse.org/Tumbleweed/openssh-server/sshd_config.5.en.html>
- ssh-keygen(1), OpenBSD manual — the `-a` KDF rounds option
  (bcrypt_pbkdf; current default 32).
  <https://man.openbsd.org/ssh-keygen>
- ComplianceAsCode rule `sshd_include_crypto_policy` — on RHEL 9 the
  crypto-policy include lives in
  `/etc/ssh/sshd_config.d/50-redhat.conf`.
  <https://github.com/ComplianceAsCode/content/blob/master/linux_os/guide/services/ssh/ssh_server/sshd_include_crypto_policy/rule.yml>
- Red Hat documentation on system-wide cryptographic policies and
  sshd drop-in naming (use a prefix below 50 so site policy is read
  before `50-redhat.conf`).
- OpenSSH release history for the key-exchange timeline in
  Appendix A (sntrup761 in 8.5, default 9.0–9.9; ML-KEM added in 9.9,
  default from 10.0).
- The shipped scripts themselves: `secure_server_init-v1.4.sh`,
  `secure_server_init_conservative-v1.1.sh`, and
  `ssh_setup_new_box-v1.3.sh`.
- Local verification: `ssh -Q kex`, `ssh -Q cipher`, `ssh -Q mac`,
  and `ssh -Q key` output from OpenSSH 9.6p1 for every algorithm
  spelling used in this guide.
