#!/usr/bin/env bash
# assess-phpaftershell-v1.0.sh — phpAfterShell (CVE-2026-126714) host assessment
#
# WHAT THIS CHECKS
# On 2026-11-19 PHP shipped a security release fixing 17 advisories, seven
# of them critical. The headline flaw, phpAfterShell (CVE-2026-126714,
# CVSS 9.2), sits in PHP's default file-based session handler: if a session
# write is interrupted at the right moment, the session file can be left
# spliced, and a later session_start() deserializes attacker-shaped data.
# The published unauthenticated path reaches the session write through the
# session upload-progress feature before the application's code runs.
# The same builds also fix CVE-2026-115560 (session serializer mismatch
# RCE) and CVE-2026-129289 (PHP-FPM request smuggling); the version check
# below covers all three, and the FPM note covers what a host scan cannot
# decide about the third.
#
# EXPOSURE (phpAfterShell published path) requires ALL of:
#   1. A PHP version in the affected range:
#        8.2 before 8.2.36, 8.3 before 8.3.37, 8.4 before 8.4.28,
#        8.5 before 8.5.13. (8.6.0 and later include the fixes.
#        8.1 and older are end-of-life; see the EOL note in the verdict.)
#   2. session.save_handler = files (the default) for a web SAPI.
#   3. session.upload_progress.enabled = 1 (the default) for that SAPI.
# Applications storing sessions in Redis or a database are not affected by
# this flaw. Interrupting the write also has other shaping routes (large
# user-controlled strings stored in the session), so an affected version
# needs the patch even when the upload-progress path is closed.
#
# DISTRO CAVEAT: distribution packages (Debian, Rocky, Remi) may carry
# these fixes as backports under the same upstream version number. When
# this script reports an affected version on a distro package, confirm
# with the package changelog (apt changelog, dnf updateinfo, the distro
# security tracker) before treating the verdict as final.
#
# CONTAINERS: this script assesses PHP installed on the host it runs on.
# For container images, compare the image tag against the fixed builds
# (php:8.2.36, php:8.3.37, php:8.4.28, php:8.5.13) instead.
#
# The script is READ-ONLY. It runs each php binary with -v, reads php.ini
# files, and prints a verdict. Exit code: 0 = not affected,
# 1 = exposed or patch action needed, 2 = usage/input error.
#
# USAGE
#   ./assess-phpaftershell-v1.0.sh [--php /path/to/php] [--ini /path/to/php.ini]
#   With no --php, every php and php-fpm binary on PATH plus the usual
#   system locations (/usr/bin/php*, /usr/sbin/php-fpm*) is assessed.
#   --ini forces one php.ini as the configuration source (useful for a
#   container or FPM pool config). PHP_ASSESS_ETC overrides the /etc root
#   used for php.ini discovery (a testing seam; unset it in normal use).
set -u

PHP_OVERRIDE=""
INI_OVERRIDE=""
ETC=${PHP_ASSESS_ETC:-/etc}

while [ $# -gt 0 ]; do
  case "$1" in
    --php)
      [ $# -ge 2 ] || { echo "ERROR: --php needs a path" >&2; exit 2; }
      PHP_OVERRIDE=$2; shift 2 ;;
    --ini)
      [ $# -ge 2 ] || { echo "ERROR: --ini needs a file" >&2; exit 2; }
      INI_OVERRIDE=$2; shift 2 ;;
    -h|--help)
      awk 'NR==1{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "$0"; exit 0 ;;
    *) echo "ERROR: unknown argument: $1" >&2; exit 2 ;;
  esac
done

if [ -n "$PHP_OVERRIDE" ] && [ ! -x "$PHP_OVERRIDE" ]; then
  echo "ERROR: --php path is not an executable file: $PHP_OVERRIDE" >&2; exit 2
fi
if [ -n "$INI_OVERRIDE" ] && [ ! -f "$INI_OVERRIDE" ]; then
  echo "ERROR: --ini path is not a file: $INI_OVERRIDE" >&2; exit 2
fi

echo "=== phpAfterShell assessment (CVE-2026-126714) ==="
echo "Host: $(hostname)   Date: $(date '+%Y-%m-%d %H:%M:%S %Z')"
echo

# --- version helpers ---
ver_ge() { # ver_ge A B -> 0 if A >= B (numeric X.Y.Z compare)
  local a1 a2 a3 b1 b2 b3
  IFS=. read -r a1 a2 a3 <<< "$1"
  IFS=. read -r b1 b2 b3 <<< "$2"
  a3=${a3:-0}; b3=${b3:-0}
  if [ "$a1" -ne "$b1" ]; then [ "$a1" -gt "$b1" ]; return; fi
  if [ "$a2" -ne "$b2" ]; then [ "$a2" -gt "$b2" ]; return; fi
  [ "$a3" -ge "$b3" ]
}

branch_status() { # echoes FIXED, AFFECTED, EOL or UNKNOWN for a version
  local ver=$1 branch fixed
  branch=$(printf '%s' "$ver" | cut -d. -f1,2)
  case "$branch" in
    8.2) fixed=8.2.36 ;;
    8.3) fixed=8.3.37 ;;
    8.4) fixed=8.4.28 ;;
    8.5) fixed=8.5.13 ;;
    8.6|8.7|8.8|8.9) echo FIXED; return ;;
    5.*|7.*|8.0|8.1) echo EOL; return ;;
    *) echo UNKNOWN; return ;;
  esac
  if ver_ge "$ver" "$fixed"; then echo FIXED; else echo AFFECTED; fi
}

fixed_for() { case "$1" in 8.2) echo 8.2.36 ;; 8.3) echo 8.3.37 ;; 8.4) echo 8.4.28 ;; 8.5) echo 8.5.13 ;; esac }

# --- ini helpers ---
ini_value() { # ini_value FILE KEY -> last uncommented assignment's value, trimmed
  [ -f "$1" ] || return 0
  grep -E "^[[:space:]]*$2[[:space:]]*=" "$1" | tail -n 1 | sed -E 's/^[^=]*=[[:space:]]*//; s/[[:space:]]*$//; s/^"//; s/"$//'
}
ini_bool() { # ini_bool FILE KEY DEFAULT -> 1 or 0
  local v
  v=$(ini_value "$1" "$2")
  [ -z "$v" ] && v=$3
  case "$(printf '%s' "$v" | tr '[:upper:]' '[:lower:]')" in
    1|on|true|yes) echo 1 ;;
    *) echo 0 ;;
  esac
}
ini_handler() { # ini_handler FILE -> session.save_handler or the default
  local v
  v=$(ini_value "$1" session.save_handler)
  [ -z "$v" ] && v=files
  printf '%s' "$v" | tr '[:upper:]' '[:lower:]'
}

# --- collect php binaries ---
declare -a PHPS=()
if [ -n "$PHP_OVERRIDE" ]; then
  PHPS+=("$PHP_OVERRIDE")
else
  p=$(command -v php || true); [ -n "$p" ] && PHPS+=("$p")
  p=$(command -v php-fpm || true); [ -n "$p" ] && PHPS+=("$p")
  for b in /usr/bin/php /usr/bin/php[0-9]* /usr/local/bin/php /usr/sbin/php-fpm* /usr/bin/php-fpm*; do
    [ -x "$b" ] && PHPS+=("$b")
  done
fi
if [ ${#PHPS[@]} -gt 1 ]; then
  declare -a UNIQ=()
  declare -A SEEN=()
  for b in "${PHPS[@]}"; do
    k=$(readlink -f "$b" 2>/dev/null || printf '%s' "$b")
    if [ -z "${SEEN[$k]:-}" ]; then SEEN[$k]=1; UNIQ+=("$b"); fi
  done
  PHPS=("${UNIQ[@]}")
fi

if [ ${#PHPS[@]} -eq 0 ]; then
  echo "Check 1 (PHP): no php binary found in any assessed location — no PHP exposure on this host."
  echo
  echo "VERDICT: NOT AFFECTED"
  exit 0
fi

ANY_EXPOSED=0
ANY_ACTION=0
FPM_PRESENT=0

for B in "${PHPS[@]}"; do
  case "$B" in *fpm*) FPM_PRESENT=1 ;; esac
  [ -x "$B" ] || { echo "skip (not executable): $B"; continue; }
  RAW=$("$B" -v 2>/dev/null | head -n 1)
  VER=$(printf '%s' "$RAW" | sed -n 's/^PHP \([0-9][0-9.]*\).*/\1/p')
  echo "--- $B"
  if [ -z "$VER" ]; then
    echo "    version: UNRECOGNIZED (first line: ${RAW:-<no output>}) — cannot assess this binary"
    continue
  fi
  BRANCH=$(printf '%s' "$VER" | cut -d. -f1,2)
  STATUS=$(branch_status "$VER")
  echo "    version: PHP $VER"
  case "$STATUS" in
    FIXED)    echo "    release check: FIXED — at or past $(fixed_for "$BRANCH") (or a branch carrying the fixes)" ;;
    AFFECTED) echo "    release check: AFFECTED — fixed in $(fixed_for "$BRANCH")" ;;
    EOL)      echo "    release check: END-OF-LIFE branch — no fixes are published for it" ;;
    UNKNOWN)  echo "    release check: UNKNOWN — branch $BRANCH is not in the advisory table" ;;
  esac
  if [ "$STATUS" = FIXED ] || [ "$STATUS" = UNKNOWN ]; then
    echo
    continue
  fi

  # configuration sources for this install
  declare -a SRC_LABEL=() SRC_FILE=()
  if [ -n "$INI_OVERRIDE" ]; then
    SRC_LABEL+=("--ini override"); SRC_FILE+=("$INI_OVERRIDE")
  else
    for sapi in fpm apache2 cgi; do
      f="$ETC/php/$BRANCH/$sapi/php.ini"
      if [ -f "$f" ]; then SRC_LABEL+=("$sapi"); SRC_FILE+=("$f"); fi
    done
    if [ ${#SRC_FILE[@]} -eq 0 ] && [ -f "$ETC/php.ini" ]; then
      SRC_LABEL+=("global php.ini"); SRC_FILE+=("$ETC/php.ini")
    fi
  fi

  EXPOSED_HERE=0
  if [ ${#SRC_FILE[@]} -eq 0 ]; then
    if [ -f "$ETC/php/$BRANCH/cli/php.ini" ]; then
      echo "    config: no web-SAPI php.ini found (a CLI php.ini exists but does not govern web SAPIs)"
      echo "            — built-in defaults apply to web SAPIs (save_handler=files, upload_progress=on)"
    else
      echo "    config: no php.ini found — built-in defaults apply (save_handler=files, upload_progress=on)"
    fi
    if [ "$STATUS" = AFFECTED ]; then EXPOSED_HERE=1; fi
  else
    for i in "${!SRC_FILE[@]}"; do
      H=$(ini_handler "${SRC_FILE[$i]}")
      U=$(ini_bool "${SRC_FILE[$i]}" session.upload_progress.enabled 1)
      echo "    config [${SRC_LABEL[$i]}] ${SRC_FILE[$i]}: save_handler=$H upload_progress.enabled=$U"
      if [ "$STATUS" = AFFECTED ] && [ "$H" = files ] && [ "$U" = 1 ]; then EXPOSED_HERE=1; fi
    done
  fi
  unset SRC_LABEL SRC_FILE

  if [ "$STATUS" = AFFECTED ]; then
    ANY_ACTION=1
    if [ "$EXPOSED_HERE" = 1 ]; then
      ANY_EXPOSED=1
      echo "    phpAfterShell: EXPOSED — affected version with file sessions and upload progress on"
    else
      echo "    phpAfterShell: published path not open (handler or upload progress differs), patch still required"
    fi
  else
    ANY_ACTION=1
    echo "    phpAfterShell: this branch predates the advisory's affected list, but it is unsupported;"
    echo "                   the rest of the 2026-11-19 release is unfixed on it. Treat as action needed."
  fi
  echo
done

if [ "$FPM_PRESENT" = 1 ]; then
  echo "Note: PHP-FPM is present. CVE-2026-129289 (request smuggling, fixed by the same builds)"
  echo "      also needs the front end to reuse FastCGI connections, which a host scan cannot"
  echo "      decide. The version fix above covers it; do not read silence here as clearance."
  echo
fi

echo "Note: the version check also covers CVE-2026-115560 (session serializer mismatch RCE),"
echo "      fixed in the same builds."
if [ "$ANY_EXPOSED" = 1 ] || [ "$ANY_ACTION" = 1 ]; then
  echo "      If this is a distribution package, confirm the backport in the package changelog"
  echo "      before treating an AFFECTED line as final (see DISTRO CAVEAT in --help)."
fi
echo

if [ "$ANY_EXPOSED" = 1 ]; then
  echo "VERDICT: EXPOSED — patch to the fixed build for your branch now, or set"
  echo "         session.upload_progress.enabled = 0 and restart the PHP workers as a stopgap."
  exit 1
elif [ "$ANY_ACTION" = 1 ]; then
  echo "VERDICT: ACTION NEEDED — a PHP install here needs the 2026-11-19 security builds"
  echo "         (8.2.36 / 8.3.37 / 8.4.28 / 8.5.13), even though the published path is not open."
  exit 1
else
  echo "VERDICT: NOT AFFECTED"
  exit 0
fi
