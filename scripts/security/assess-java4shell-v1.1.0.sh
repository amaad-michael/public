#!/usr/bin/env bash
# assess-java4shell-v1.1.0.sh — Java4Shell (CVE-2026-114938) host assessment
# v1.1.0 (2026-11-19): added --scan DIR — assesses every java binary in the
# standard */bin/java layout under DIR, across all subfolders, so a tree of
# applications with bundled runtimes (an /app folder, say) is one command
# instead of a find piped into per-binary --java runs. A scan that hits
# unreadable directories prints a coverage WARNING rather than silently
# assessing a partial tree. Duplicate paths to one physical runtime are
# de-duplicated by resolved path and assessed once.
# v1.0.1 (2026-11-19): a --java path that is not executable is now an input
# error (exit 2). v1.0 skipped it and still printed VERDICT: NOT EXPOSED,
# so a typo'd path produced a clean bill of health for a runtime that was
# never assessed. Found by the 2026-11-19 behavioral battery (27 assertions).
#
# READ THIS BEFORE A REAL RUN
#   This script is READ-ONLY. It runs `java -version` on the binaries it
#   finds, reads /proc/cpuinfo (or a file you point it at), and prints a
#   verdict. It changes nothing on the host.
#
# WHAT IT CHECKS (Checks 1 and 2 of the assessment guide)
#   Check 1 — Java version: affected ranges are
#       17.0.6 <= v < 17.0.21.1
#       21.x   < 21.0.13.1
#       25.x   < 25.0.5.1
#       27.x   < 27.0.1.1
#     Standard Java 8 and 11 are not affected. (The Java SE 8 Performance
#     Pack 8u511b33-perf IS affected; this script flags any 8u build whose
#     version string carries "-perf" for manual confirmation.)
#   Check 2 — CPU: x86-64 only, and all four flags must be present in the
#     flags the JVM can see: avx512f, avx512bw, avx512vbmi, bmi2.
#     ARM64 never runs the vulnerable decoder. Run this INSIDE any VM or
#     container in question — a hypervisor that masks AVX-512 makes the
#     guest safe, and only the guest's own cpuinfo settles it.
#
# WHAT IT DOES NOT CHECK
#   Check 3 — Reachability: whether attacker-supplied Base64 actually
#   reaches the standard decoder pre-auth (Basic auth headers, SAML,
#   CSRF/session tokens). That is an application question; the script
#   prints a reminder, never a verdict on it.
#
# USAGE
#   ./assess-java4shell-v1.1.0.sh [--java /path/to/java] [--scan DIR] [--cpuinfo FILE]
#   --scan DIR assesses every java binary in the standard */bin/java layout
#   under DIR, across all subfolders (files and symlinks). --java and --scan
#   may be combined; each given source is assessed. With neither, every
#   `java` on PATH plus /usr/lib/jvm/*/bin/java is assessed. Exit code:
#   0 = no exposed runtime found, 1 = at least one runtime meets
#   Checks 1+2, 2 = usage/input error.
set -u

CPUINFO=/proc/cpuinfo
JAVA_OVERRIDE=""
SCAN_DIR=""

while [ $# -gt 0 ]; do
  case "$1" in
    --java)
      [ $# -ge 2 ] || { echo "ERROR: --java needs a path" >&2; exit 2; }
      JAVA_OVERRIDE=$2; shift 2 ;;
    --scan)
      [ $# -ge 2 ] || { echo "ERROR: --scan needs a directory" >&2; exit 2; }
      SCAN_DIR=$2; shift 2 ;;
    --cpuinfo)
      [ $# -ge 2 ] || { echo "ERROR: --cpuinfo needs a file" >&2; exit 2; }
      CPUINFO=$2; shift 2 ;;
    -h|--help)
      awk 'NR==1{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "$0"; exit 0 ;;
    *)
      echo "ERROR: unknown argument: $1" >&2; exit 2 ;;
  esac
done

[ -r "$CPUINFO" ] || { echo "ERROR: cannot read cpuinfo file: $CPUINFO" >&2; exit 2; }
if [ -n "$JAVA_OVERRIDE" ] && [ ! -x "$JAVA_OVERRIDE" ]; then
  echo "ERROR: --java path is not an executable file: $JAVA_OVERRIDE" >&2; exit 2
fi
if [ -n "$SCAN_DIR" ] && [ ! -d "$SCAN_DIR" ]; then
  echo "ERROR: --scan path is not a directory: $SCAN_DIR" >&2; exit 2
fi

# --- version comparison: dotted numeric, returns 0 if $1 >= $2 ---
ver_ge() {
  local IFS=. a b i n x y
  read -ra a <<< "$1"; read -ra b <<< "$2"
  n=${#a[@]}; [ ${#b[@]} -gt "$n" ] && n=${#b[@]}
  for ((i=0; i<n; i++)); do
    x=${a[i]:-0}; y=${b[i]:-0}
    x=${x%%[^0-9]*}; y=${y%%[^0-9]*}
    [ -z "$x" ] && x=0; [ -z "$y" ] && y=0
    if [ "$x" -gt "$y" ]; then return 0; fi
    if [ "$x" -lt "$y" ]; then return 1; fi
  done
  return 0
}

# --- Check 2: CPU ---
ARCH=$(uname -m)
FLAGS_LINE=$(grep -m1 -E '^(flags|Features)' "$CPUINFO" || true)
CPU_OK=0
MISSING_FLAGS=""
if [ "$ARCH" = "x86_64" ] || [ "$ARCH" = "amd64" ]; then
  for f in avx512f avx512bw avx512vbmi bmi2; do
    if ! printf '%s' " $FLAGS_LINE " | grep -qw "$f"; then
      MISSING_FLAGS="$MISSING_FLAGS $f"
    fi
  done
  [ -z "$MISSING_FLAGS" ] && CPU_OK=1
fi

echo "=== Java4Shell (CVE-2026-114938) host assessment ==="
echo "Host: $(hostname)   Arch: $ARCH   Date: $(date '+%Y-%m-%d %H:%M %Z')"
if [ "$CPU_OK" -eq 1 ]; then
  echo "Check 2 (CPU): POSITIVE — x86-64 with avx512f avx512bw avx512vbmi bmi2 all present"
else
  if [ "$ARCH" != "x86_64" ] && [ "$ARCH" != "amd64" ]; then
    echo "Check 2 (CPU): NEGATIVE — architecture $ARCH never runs the vulnerable decoder"
  else
    echo "Check 2 (CPU): NEGATIVE — missing flags:$MISSING_FLAGS"
  fi
fi
echo

# --- collect java binaries ---
declare -a JAVAS=()
if [ -n "$JAVA_OVERRIDE" ]; then
  JAVAS+=("$JAVA_OVERRIDE")
fi
if [ -n "$SCAN_DIR" ]; then
  FIND_ERR=$(mktemp)
  while IFS= read -r -d '' j; do
    JAVAS+=("$j")
  done < <(find "$SCAN_DIR" \( -type f -o -type l \) -name java -path '*/bin/java' -print0 2>"$FIND_ERR" | sort -z)
  if [ -s "$FIND_ERR" ]; then
    echo "WARNING: the scan of $SCAN_DIR reported errors; coverage may be incomplete."
    echo "         Re-run with sudo for full coverage. First errors:"
    head -n 3 "$FIND_ERR" | sed 's/^/         /'
    echo
  fi
  rm -f "$FIND_ERR"
fi
if [ -z "$JAVA_OVERRIDE" ] && [ -z "$SCAN_DIR" ]; then
  p=$(command -v java || true); [ -n "$p" ] && JAVAS+=("$p")
  for j in /usr/lib/jvm/*/bin/java; do
    [ -x "$j" ] && JAVAS+=("$j")
  done
fi
# de-duplicate by resolved path: one physical runtime is assessed once
if [ ${#JAVAS[@]} -gt 1 ]; then
  declare -a UNIQ=()
  declare -A SEEN=()
  for j in "${JAVAS[@]}"; do
    k=$(readlink -f "$j" 2>/dev/null || printf '%s' "$j")
    if [ -z "${SEEN[$k]:-}" ]; then SEEN[$k]=1; UNIQ+=("$j"); fi
  done
  JAVAS=("${UNIQ[@]}")
fi

if [ ${#JAVAS[@]} -eq 0 ]; then
  echo "Check 1 (Java): no java binary found in any assessed location — no JVM exposure on this host."
  echo "VERDICT: NOT EXPOSED (no Java runtime found)"
  exit 0
fi

EXPOSED=0
for j in "${JAVAS[@]}"; do
  [ -x "$j" ] || { echo "skip (not executable): $j"; continue; }
  RAW=$("$j" -version 2>&1 | head -n 1)
  VER=$(printf '%s' "$RAW" | grep -oE '"[0-9][^"]*"' | head -n 1 | tr -d '"')
  [ -z "$VER" ] && VER=$(printf '%s' "$RAW" | grep -oE '[0-9]+\.[0-9]+[0-9._]*' | head -n 1)
  echo "--- $j"
  echo "    version line: $RAW"
  AFFECTED="unknown"
  NOTE=""
  case "$VER" in
    1.8.*|8.*)
      if printf '%s' "$RAW" | grep -qi 'perf'; then
        AFFECTED="manual"; NOTE="Java 8 Performance Pack is affected — confirm build against 8u511b33-perf"
      else
        AFFECTED="no"; NOTE="standard Java 8 is not affected"
      fi ;;
    1.11.*|11.*) AFFECTED="no"; NOTE="Java 11 is not affected" ;;
    17.*)
      if ver_ge "$VER" "17.0.21.1"; then AFFECTED="no"; NOTE="at or past fixed build 17.0.21.1"
      elif ver_ge "$VER" "17.0.6"; then AFFECTED="yes"; NOTE="in affected range 17.0.6 to <17.0.21.1"
      else AFFECTED="no"; NOTE="before 17.0.6, vulnerable intrinsics not present"; fi ;;
    21.*)
      if ver_ge "$VER" "21.0.13.1"; then AFFECTED="no"; NOTE="at or past fixed build 21.0.13.1"
      else AFFECTED="yes"; NOTE="affected, fixed in 21.0.13.1"; fi ;;
    25.*)
      if ver_ge "$VER" "25.0.5.1"; then AFFECTED="no"; NOTE="at or past fixed build 25.0.5.1"
      else AFFECTED="yes"; NOTE="affected, fixed in 25.0.5.1"; fi ;;
    27.*)
      if ver_ge "$VER" "27.0.1.1"; then AFFECTED="no"; NOTE="at or past fixed build 27.0.1.1"
      else AFFECTED="yes"; NOTE="affected, fixed in 27.0.1.1"; fi ;;
    *) AFFECTED="unknown"; NOTE="unrecognized version — check manually against the guide" ;;
  esac
  echo "    Check 1 (Java): $AFFECTED — $NOTE"
  if [ "$AFFECTED" = "yes" ] && [ "$CPU_OK" -eq 1 ]; then
    echo "    => Checks 1+2 POSITIVE for this runtime"
    EXPOSED=1
  fi
done

echo
if [ "$EXPOSED" -eq 1 ]; then
  echo "VERDICT: EXPOSED on Checks 1+2 — patch to a fixed build, or start the JVM with -XX:-UseBASE64Intrinsics until patched."
  echo "         Check 3 (reachability) is still yours to call: does attacker Base64 reach the decoder pre-auth?"
  exit 1
fi
echo "VERDICT: NOT EXPOSED on Checks 1+2 (no runtime met both the affected-version and CPU conditions)."
echo "         Note: products that bundle their own JRE (Jenkins, Jira, ...) must be assessed against the bundled runtime's path."
exit 0
