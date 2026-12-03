#!/usr/bin/env bash
# btrfs-scrub-setup-v1.0.sh
#
# Sets up a monthly Btrfs scrub timer for every Btrfs filesystem on this host.
#
# A scrub walks every block of a Btrfs filesystem and verifies its checksum,
# so silent corruption on the drive is caught early instead of surfacing as
# lost data. Scrubbing is per filesystem, not per mountpoint: this script
# deduplicates subvolume mounts that share one device and schedules exactly
# one scrub per filesystem.
#
# Where the distribution ships btrfs-scrub@.timer (Fedora/Nobara do), the
# script enables that unit per filesystem. Where it does not, the script
# installs its own fallback service/timer pair under the unit directory.
#
# Usage:
#   sudo ./btrfs-scrub-setup-v1.0.sh [--day N] [--dry-run]
#   ./btrfs-scrub-setup-v1.0.sh --status
#
#   --day N    Scrub on day N of each month (1-28) instead of the default
#              monthly schedule. Stagger hosts by giving each its own day.
#   --dry-run  Print every change that would be made; change nothing.
#   --status   Print the scrub status of every Btrfs filesystem; set up
#              nothing.
#
# The script is idempotent: re-running it re-applies the same state.
# Environment override for testing: BTRFS_SCRUB_UNIT_DIR (default
# /etc/systemd/system).

set -euo pipefail

DRY_RUN=0
STATUS_ONLY=0
DAY=""
UNIT_DIR="${BTRFS_SCRUB_UNIT_DIR:-/etc/systemd/system}"

usage() {
    echo "Usage: $0 [--day N] [--dry-run] [--status]"
}

while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) DRY_RUN=1 ;;
        --status) STATUS_ONLY=1 ;;
        --day)
            shift
            DAY="${1:-}"
            if [ -z "$DAY" ]; then
                echo "ERROR: --day needs a value (1-28)" >&2
                exit 2
            fi
            ;;
        -h|--help) usage; exit 0 ;;
        *)
            echo "ERROR: unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
    shift
done

if [ -n "$DAY" ]; then
    case "$DAY" in
        *[!0-9]*)
            echo "ERROR: --day must be a number from 1 to 28" >&2
            exit 2
            ;;
    esac
    if [ "$DAY" -lt 1 ] || [ "$DAY" -gt 28 ]; then
        echo "ERROR: --day must be a number from 1 to 28" >&2
        exit 2
    fi
fi

run() {
    if [ "$DRY_RUN" -eq 1 ]; then
        echo "DRY-RUN: $*"
    else
        echo "RUN: $*"
        "$@"
    fi
}

write_file() {
    local path="$1"
    if [ "$DRY_RUN" -eq 1 ]; then
        echo "DRY-RUN: write $path"
        cat
    else
        echo "WRITE: $path"
        cat > "$path"
    fi
}

if ! command -v findmnt >/dev/null 2>&1; then
    echo "ERROR: findmnt not found; cannot survey filesystems" >&2
    exit 2
fi

# Discover Btrfs filesystems: one scrub target per source device.
declare -A BYDEV=()
while IFS= read -r tgt; do
    [ -n "$tgt" ] || continue
    src="$(findmnt -no SOURCE "$tgt" 2>/dev/null || true)"
    [ -n "$src" ] || src="$tgt"
    if [ -z "${BYDEV[$src]:-}" ]; then
        BYDEV[$src]="$tgt"
    fi
done < <(findmnt -t btrfs -no TARGET)

if [ "${#BYDEV[@]}" -eq 0 ]; then
    echo "No Btrfs filesystems found on this host. Nothing to do."
    exit 0
fi

echo "Btrfs filesystems found: ${#BYDEV[@]}"
for src in "${!BYDEV[@]}"; do
    echo "  device $src (scrub target: ${BYDEV[$src]})"
done

if [ "$STATUS_ONLY" -eq 1 ]; then
    if ! command -v btrfs >/dev/null 2>&1; then
        echo "ERROR: btrfs command not found" >&2
        exit 2
    fi
    for src in "${!BYDEV[@]}"; do
        echo "--- scrub status: ${BYDEV[$src]} ---"
        btrfs scrub status "${BYDEV[$src]}" || true
    done
    exit 0
fi

if [ "$DRY_RUN" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
    echo "ERROR: setting up timers needs root; re-run with sudo (or --dry-run)" >&2
    exit 2
fi

BTRFS_BIN="$(command -v btrfs || true)"
if [ -z "$BTRFS_BIN" ]; then
    echo "ERROR: btrfs command not found; install btrfs-progs first" >&2
    exit 2
fi

SHIPPED=0
if systemctl list-unit-files "btrfs-scrub@.timer" --no-legend 2>/dev/null | grep -q .; then
    SHIPPED=1
fi

if [ -n "$DAY" ]; then
    printf -v DAYPAD "%02d" "$DAY"
    CALENDAR="*-*-${DAYPAD} 03:00:00"
else
    CALENDAR="monthly"
fi

for src in "${!BYDEV[@]}"; do
    tgt="${BYDEV[$src]}"
    esc="$(systemd-escape -p "$tgt")"
    echo "--- filesystem at $tgt (device $src) ---"
    if [ "$SHIPPED" -eq 1 ]; then
        echo "Using the distribution's btrfs-scrub@ units."
        if [ -n "$DAY" ]; then
            dropin_dir="${UNIT_DIR}/btrfs-scrub@${esc}.timer.d"
            run mkdir -p "$dropin_dir"
            write_file "${dropin_dir}/override.conf" <<EOF
[Timer]
OnCalendar=
OnCalendar=${CALENDAR}
EOF
            run systemctl daemon-reload
        fi
        run systemctl enable --now "btrfs-scrub@${esc}.timer"
    else
        echo "No shipped btrfs-scrub@ timer; installing fallback units."
        write_file "${UNIT_DIR}/btrfs-scrub-local@.service" <<EOF
[Unit]
Description=Btrfs scrub on %f
After=local-fs.target

[Service]
Type=oneshot
ExecStart=${BTRFS_BIN} scrub start -B %f
Nice=19
IOSchedulingClass=idle
EOF
        write_file "${UNIT_DIR}/btrfs-scrub-local@.timer" <<EOF
[Unit]
Description=Monthly Btrfs scrub on %f

[Timer]
OnCalendar=${CALENDAR}
RandomizedDelaySec=6h
Persistent=true
Unit=btrfs-scrub-local@%i.service

[Install]
WantedBy=timers.target
EOF
        run systemctl daemon-reload
        run systemctl enable --now "btrfs-scrub-local@${esc}.timer"
    fi
done

echo
echo "Done. Verify with:"
echo "  systemctl list-timers --all | grep -i scrub"
echo "  $0 --status"
