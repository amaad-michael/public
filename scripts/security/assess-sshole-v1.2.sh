#!/bin/sh
# assess-sshole-v1.2.sh
#
# v1.2: upstream_fixed() now parses the patch level from the version
# token alone. The v1.1 parse ran its sed over the whole banner, whose
# greedy match landed on the "p" in the ", OpenSSL ..." suffix and read
# every 10.6p2 banner as p0 — a patched host judged unpatched. Found by
# the pre-publication battery of 2026-12-03 (leg S5).
#
# Assess one host for CVE-2026-123158 ("sshole"), the OpenSSH password
# authentication bypass disclosed 2026-11-05. Sources: the Alpine Linux
# advisory of 2026-11-05 and the OpenSSH 10.6p2 release notes.
#
# READ THIS BEFORE A REAL RUN
# ---------------------------
# This script is READ-ONLY. It runs no exploit, attempts no login, and
# changes nothing: it reads the OS release files, the installed openssh
# package version, the effective sshd configuration, and /etc/shadow,
# then prints a verdict. Run it on each host you want assessed (as root
# for a complete result; see below).
#
# The flaw: when sshd is built without PAM it checks passwords itself
# with crypt(). On musl libc, crypt() returns the string "*" as an error
# for a password longer than 256 bytes, and "*" is exactly the stored
# password field of every account with no password set. A remote
# attacker who can reach the SSH port can therefore log in to any such
# account with one long password, provided the machine also has at
# least one account with a $5$ or $6$ password hash (whose salt sshd
# borrows). Any one of the following breaks the chain and the host is
# NOT AFFECTED: glibc instead of musl, PAM in use, PasswordAuthentication
# no, no "*" accounts, no $5$/$6$ hash accounts, or a patched package.
#
# One refinement from the advisory: root ships as root:* on Alpine, but
# the default PermitRootLogin (prohibit-password) blocks password login
# as root, so a '*' root is not counted as reachable unless the
# effective PermitRootLogin is yes.
#
# Exit codes: 0 = NOT AFFECTED, 1 = VULNERABLE, 2 = INDETERMINATE
# (a check could not run; run as root to complete it).
#
# Without root, /etc/shadow is unreadable, so the two account checks
# report NOT CHECKED and the verdict is INDETERMINATE unless another
# condition already clears the host.
#
# The verdict covers the INSTALLED package. If the package was upgraded
# but sshd was never restarted, the running daemon is still the old one
# (the advisory is explicit: upgrading alone does not replace it).
#
# Testing hooks: OS_RELEASE, ALPINE_RELEASE, SHADOW_FILE and SSHD_CONFIG
# environment variables override the file paths the script reads.

set -u

OS_RELEASE="${OS_RELEASE:-/etc/os-release}"
ALPINE_RELEASE="${ALPINE_RELEASE:-/etc/alpine-release}"
SHADOW_FILE="${SHADOW_FILE:-/etc/shadow}"
SSHD_CONFIG="${SSHD_CONFIG:-/etc/ssh/sshd_config}"

CVE="CVE-2026-123158"
UNCHECKED=0

say() { printf '%s\n' "$*"; }
met() { say "  MET        $1"; }
notmet() { say "  not met    $1"; }
notchecked() { say "  NOT CHECKED $1"; UNCHECKED=1; }

# Fixed openssh package version for an Alpine branch, per the advisory.
fixed_for_branch() {
  case "$1" in
    edge) say "10.6_p2-r0" ;;
    3.24) say "10.3_p1-r2" ;;
    3.23) say "10.2_p1-r1" ;;
    3.22) say "10.0_p1-r11" ;;
    3.21) say "9.9_p2-r1" ;;
    3.20) say "9.7_p1-r6" ;;
    3.19) say "9.6_p1-r3" ;;
    3.18) say "9.3_p2-r4" ;;
    3.17) say "9.1_p1-r7" ;;
    3.16) say "9.0_p1-r6" ;;
    *) say "" ;;
  esac
}

# Is upstream OpenSSH version $1 at least 10.6p2? (echoes yes/no)
upstream_fixed() {
  _v=$(printf '%s' "$1" | sed 's/^OpenSSH_//')
  _v=$(printf '%s' "$_v" | cut -d' ' -f1 | cut -d, -f1)
  _maj=${_v%%.*}
  _rest=${_v#*.}
  _min=${_rest%%[p.]*}
  _p=$(printf '%s' "$_v" | sed -n 's/.*p\([0-9]*\)$/\1/p')
  [ -z "$_p" ] && _p=0
  if [ "$_maj" -gt 10 ]; then say yes; return; fi
  if [ "$_maj" -lt 10 ]; then say no; return; fi
  if [ "$_min" -gt 6 ]; then say yes; return; fi
  if [ "$_min" -lt 6 ]; then say no; return; fi
  if [ "$_p" -ge 2 ]; then say yes; else say no; fi
}

say "sshole assessment ($CVE): password bypass in sshd on musl without PAM"
say

# --- Step 1: is sshd installed at all? --------------------------------
say "Step 1 of 6: sshd present"
SSHD_BIN=$(command -v sshd 2>/dev/null || true)
[ -z "$SSHD_BIN" ] && [ -x /usr/sbin/sshd ] && SSHD_BIN=/usr/sbin/sshd
if [ -z "$SSHD_BIN" ]; then
  notmet "no sshd binary found; nothing is listening with this flaw"
  say
  say "Verdict: NOT AFFECTED (no sshd installed)"
  exit 0
fi
met "sshd found at $SSHD_BIN"
SSH_VERSION=$(ssh -V 2>&1 | head -n 1)
say "  version banner: $SSH_VERSION"
say

# --- Step 2: musl libc? ------------------------------------------------
say "Step 2 of 6: musl libc (glibc systems are not affected)"
LIBC="unknown"
if [ -e /lib/ld-musl-x86_64.so.1 ] || [ -e /lib/ld-musl-aarch64.so.1 ] \
  || ls /lib/ld-musl-*.so.1 >/dev/null 2>&1; then
  LIBC="musl"
elif ldd --version 2>&1 | head -n 1 | grep -qi musl; then
  LIBC="musl"
elif ldd --version 2>&1 | head -n 1 | grep -qi 'glibc\|gnu libc'; then
  LIBC="glibc"
elif [ -f "$OS_RELEASE" ] && grep -q '^ID=alpine' "$OS_RELEASE"; then
  LIBC="musl"
fi
case "$LIBC" in
  musl) met "this system uses musl libc" ;;
  glibc)
    notmet "this system uses glibc; the flaw needs musl"
    say
    say "Verdict: NOT AFFECTED (glibc)"
    exit 0
    ;;
  *) notchecked "could not determine the C library" ;;
esac
say

# --- Step 3: patched package? ------------------------------------------
say "Step 3 of 6: patched openssh package"
PATCHED="unknown"
if command -v apk >/dev/null 2>&1; then
  PKG=$(apk info -v openssh-server 2>/dev/null | head -n 1)
  [ -z "$PKG" ] && PKG=$(apk info -v openssh 2>/dev/null | head -n 1)
  INSTALLED=${PKG##*-}
  case "$PKG" in
    openssh-server-*|openssh-*) INSTALLED=$(printf '%s' "$PKG" | sed 's/^openssh-server-//; s/^openssh-//') ;;
  esac
  BRANCH=""
  if [ -f "$ALPINE_RELEASE" ]; then
    BRANCH=$(cut -d. -f1,2 "$ALPINE_RELEASE")
  fi
  FIXED=$(fixed_for_branch "$BRANCH")
  say "  installed package: ${PKG:-unknown}, Alpine branch: ${BRANCH:-unknown}, fixed at: ${FIXED:-unknown}"
  if [ -n "$FIXED" ] && [ -n "$PKG" ]; then
    CMP=$(apk version -t "$INSTALLED" "$FIXED")
    if [ "$CMP" != "<" ]; then PATCHED="yes"; else PATCHED="no"; fi
  fi
else
  if [ "$(upstream_fixed "$SSH_VERSION")" = "yes" ]; then
    PATCHED="yes"
  else
    PATCHED="no"
  fi
  say "  no apk; judged on the upstream version in the banner (a vendor backport would not show here)"
fi
case "$PATCHED" in
  yes)
    met "installed openssh carries the fix"
    say
    say "Verdict: NOT AFFECTED (patched package installed)"
    say "Note: if sshd was not restarted after the upgrade, the running daemon is still the old one. Restart it."
    exit 0
    ;;
  no) notmet "installed openssh predates the fix" ;;
  *) notchecked "could not judge the installed package against the fix" ;;
esac
say

# --- Step 4: PAM out of the path? --------------------------------------
say "Step 4 of 6: sshd checks passwords itself (no PAM)"
USEPAM=""
if [ "$(id -u)" = "0" ]; then
  USEPAM=$("$SSHD_BIN" -T 2>/dev/null | awk 'tolower($1)=="usepam" {print tolower($2)}')
fi
if [ -n "$USEPAM" ]; then
  say "  effective configuration (sshd -T): usepam $USEPAM"
else
  if ldd "$SSHD_BIN" 2>/dev/null | grep -q libpam; then
    if [ -f "$SSHD_CONFIG" ] && grep -qiE '^[[:space:]]*UsePAM[[:space:]]+no' "$SSHD_CONFIG"; then
      USEPAM="no"
      say "  sshd is built with PAM but the config sets UsePAM no"
    else
      USEPAM="yes"
      say "  sshd links libpam and no UsePAM no was found; PAM is in the path"
    fi
  else
    USEPAM="no"
    say "  sshd does not link libpam; it was built without PAM"
  fi
fi
if [ "$USEPAM" = "no" ]; then
  met "PAM is not used for password checks"
else
  notmet "PAM checks the passwords; the flaw needs sshd's own crypt() path"
  say
  say "Verdict: NOT AFFECTED (PAM in use)"
  exit 0
fi
say

# --- Step 5: password authentication on? -------------------------------
say "Step 5 of 6: password authentication enabled"
PWAUTH=""
if [ "$(id -u)" = "0" ]; then
  PWAUTH=$("$SSHD_BIN" -T 2>/dev/null | awk 'tolower($1)=="passwordauthentication" {print tolower($2)}')
fi
if [ -z "$PWAUTH" ]; then
  if [ -f "$SSHD_CONFIG" ] && grep -qiE '^[[:space:]]*PasswordAuthentication[[:space:]]+no' "$SSHD_CONFIG"; then
    PWAUTH="no"
    say "  config file sets PasswordAuthentication no"
  else
    PWAUTH="yes"
    say "  no disabling setting found; the OpenSSH default is yes"
  fi
else
  say "  effective configuration (sshd -T): passwordauthentication $PWAUTH"
fi
if [ "$PWAUTH" = "yes" ]; then
  met "password logins are accepted"
else
  notmet "password logins are off; the bypass has no door"
  say
  say "Verdict: NOT AFFECTED (PasswordAuthentication no)"
  exit 0
fi
say

# --- Step 6: the account conditions ------------------------------------
say "Step 6 of 6: accounts in $SHADOW_FILE"

# Effective PermitRootLogin: sshd -T when root, else the config file,
# else the OpenSSH default (prohibit-password).
PRL=""
if [ "$(id -u)" = "0" ]; then
  PRL=$("$SSHD_BIN" -T 2>/dev/null | awk 'tolower($1)=="permitrootlogin" {print tolower($2)}')
fi
if [ -z "$PRL" ] && [ -f "$SSHD_CONFIG" ]; then
  PRL=$(awk 'tolower($1)=="permitrootlogin" {print tolower($2); exit}' "$SSHD_CONFIG")
fi
[ -z "$PRL" ] && PRL="prohibit-password"
say "  effective PermitRootLogin: $PRL"

STAR_COUNT=-1
HASH_COUNT=-1
EFF_STAR_COUNT=-1
if [ -f "$SHADOW_FILE" ] && [ -r "$SHADOW_FILE" ]; then
  STAR_COUNT=$(awk -F: '$2=="*" {c++} END {print c+0}' "$SHADOW_FILE" 2>/dev/null)
  HASH_COUNT=$(awk -F: '$2 ~ /^\$[56]\$/ {c++} END {print c+0}' "$SHADOW_FILE" 2>/dev/null)
  case "$STAR_COUNT" in ''|*[!0-9]*) STAR_COUNT=-1 ;; esac
  case "$HASH_COUNT" in ''|*[!0-9]*) HASH_COUNT=-1 ;; esac
fi
if [ "$STAR_COUNT" -lt 0 ] || [ "$HASH_COUNT" -lt 0 ]; then
  notchecked "$SHADOW_FILE could not be read as the shadow file (run as root); the account conditions are unknown"
  STAR_COUNT=-1
  HASH_COUNT=-1
else
  STAR_LIST=$(awk -F: '$2=="*" {print $1}' "$SHADOW_FILE" | tr '\n' ' ')
  EFF_STAR_COUNT=$STAR_COUNT
  ROOT_STAR=0
  case " $STAR_LIST " in *" root "*) ROOT_STAR=1 ;; esac
  if [ "$STAR_COUNT" -gt 0 ]; then
    met "$STAR_COUNT account(s) with password field '*': $STAR_LIST"
  else
    notmet "no account has password field '*'"
  fi
  if [ "$ROOT_STAR" = "1" ] && [ "$PRL" != "yes" ]; then
    EFF_STAR_COUNT=$((STAR_COUNT - 1))
    say "  note: root is '*' but PermitRootLogin $PRL blocks password login as root, so root is not counted as reachable; $EFF_STAR_COUNT reachable '*' account(s) remain"
  fi
  if [ "$HASH_COUNT" -gt 0 ]; then
    met "$HASH_COUNT account(s) with a \$5\$ or \$6\$ password hash (the borrowed salt)"
  else
    notmet "no account has a \$5\$ or \$6\$ hash; sshd has no salt to borrow"
  fi
fi
say

# --- Verdict -------------------------------------------------------------
if [ "$EFF_STAR_COUNT" = "0" ] || [ "$HASH_COUNT" = "0" ]; then
  say "Verdict: NOT AFFECTED (an account condition is missing)"
  exit 0
fi
if [ "$UNCHECKED" = "1" ]; then
  say "Verdict: INDETERMINATE: every check that could run points to vulnerable, but at least one check could not run. Re-run as root for the full result."
  exit 2
fi
say "Verdict: VULNERABLE to $CVE"
say "Every condition holds: musl, no PAM, password authentication on, an unpatched"
say "openssh, at least one '*' account and at least one \$5\$/\$6\$ hash account."
say "Fix: apk upgrade -U -a, then restart sshd (rc-service sshd restart)."
say "If you cannot upgrade now: set PasswordAuthentication no and restart sshd."
exit 1
