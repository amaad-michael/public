#!/usr/bin/env bash
#
# guest_health_collect-v1.1.sh — lightweight guest-VM health sampler for the
# monthly environmental health report.
#
# v1.1 fixes (2026-12-04): the steal field was never read (cpu_sample dropped
# /proc/stat $9, so steal_pct was silently always 0.0); the iostat await parse
# targeted a column layout sysstat >= 12 no longer prints (now header-driven,
# interval report only, I/O-weighted r_await/w_await); /dev/mapper sources
# resolve to their dm-N names so await matches on LVM guests; df runs with a
# wide COLUMNS so long device names cannot wrap a record across two lines
# (-P is not an option: GNU df refuses -P together with --output).
#
# Collects guest system health + hypervisor-pressure signals and appends one
# JSON line per run to a daily spool file. Designed for guests in vCenter where
# the operator has no vCenter management access: true host hardware telemetry
# (temps, fans, PSUs, RAID, physical SMART) is NOT collectible from here.
# Hypervisor pressure is inferred from guest-visible signals instead:
#   CPU steal %, memory ballooning, disk await latency, open-vm-tools status.
#
# Metrics per sample:
#   cpu: usage %, load averages, steal %
#   memory: total/used/available, ballooned KB (via vmware-toolbox-cmd)
#   disks: per-filesystem usage %, await ms (via iostat, if sysstat present)
#   network: per-interface rx/tx bytes + errors (cumulative counters)
#   vmtools: open-vm-tools installed/running/version
#
# Suggested cron (every 5 minutes):
#   */5 * * * * /opt/guest-health/guest_health_collect-v1.1.sh >/dev/null 2>&1
#
# Spool layout: $SPOOL_DIR/<hostname>-YYYYMMDD.jsonl  (one JSON object per line)
# At month end, ship the month's *.jsonl files to the report generator.
#
# Dependencies: bash, awk, df, /proc. Optional (graceful without):
#   sysstat (iostat) for disk await, open-vm-tools (vmware-toolbox-cmd) for
#   balloon + tools version.
#
# Work-network details stay private: this script never leaves the estate.
# Nothing is transmitted anywhere; it only writes local spool files.

set -u
# NOTE: no `set -e` — every metric degrades to "unknown" instead of aborting
# the whole sample. A partial sample beats no sample.

SPOOL_DIR="${SPOOL_DIR:-/var/spool/guest-health}"
HOST="$(hostname -s 2>/dev/null || hostname)"
TS_UTC="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
DAY="$(date -u +%Y%m%d)"

mkdir -p "$SPOOL_DIR" 2>/dev/null || {
    echo "ERROR: cannot create spool dir $SPOOL_DIR" >&2
    exit 1
}

json_escape() {
    # minimal JSON string escaping for values we control; control characters
    # are stripped outright (a raw tab/newline would break the JSON line)
    printf '%s' "$1" | tr -d '\000-\037' | sed 's/\\/\\\\/g; s/"/\\"/g'
}

# ---------- CPU: usage % + steal % over a 1s window, plus load averages ----------
cpu_sample() {
    # prints: user nice system idle iowait irq softirq steal (cumulative jiffies)
    # /proc/stat fields: $2=user $3=nice $4=system $5=idle $6=iowait $7=irq
    # $8=softirq $9=steal — all eight are required; dropping $9 silently
    # zeroes the steal signal (the v1.0 defect).
    awk '/^cpu /{print $2, $3, $4, $5, $6, $7, $8, $9}' /proc/stat
}

read -r u1 n1 s1 i1 w1 q1 sq1 st1 < <(cpu_sample)
sleep 1
read -r u2 n2 s2 i2 w2 q2 sq2 st2 < <(cpu_sample)

# total delta and idle delta; usage = 1 - idle/total
tot1=$((u1 + n1 + s1 + i1 + w1 + q1 + sq1 + st1))
tot2=$((u2 + n2 + s2 + i2 + w2 + q2 + sq2 + st2))
totd=$((tot2 - tot1))
idled=$((i2 - i1))
steald=$((st2 - st1))

if [ "$totd" -gt 0 ]; then
    cpu_pct=$(awk -v t="$totd" -v i="$idled" 'BEGIN{printf "%.1f", (1 - i/t) * 100}')
    steal_pct=$(awk -v t="$totd" -v s="$steald" 'BEGIN{printf "%.1f", s/t * 100}')
else
    cpu_pct="null"; steal_pct="null"
fi
read -r load1 load5 load15 _ < /proc/loadavg

# ---------- Memory ----------
mem_total_kb=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
mem_avail_kb=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)
mem_used_kb=$((mem_total_kb - mem_avail_kb))

# ---------- Memory ballooning (hypervisor pressure signal) ----------
balloon_kb="null"
if command -v vmware-toolbox-cmd >/dev/null 2>&1; then
    b=$(vmware-toolbox-cmd stat balloon 2>/dev/null)
    # output like "12345 KB"; strip non-digits
    bnum=$(printf '%s' "$b" | tr -cd '0-9')
    [ -n "$bnum" ] && balloon_kb="$bnum"
fi

# ---------- open-vm-tools status ----------
tools_installed="false"; tools_running="false"; tools_version="null"
if command -v vmware-toolbox-cmd >/dev/null 2>&1; then
    tools_installed="true"
    tools_version="\"$(json_escape "$(vmware-toolbox-cmd -v 2>/dev/null || echo unknown)")\""
fi
if pgrep -x vmtoolsd >/dev/null 2>&1; then
    tools_running="true"
elif [ -x /bin/systemctl ] && systemctl is-active --quiet open-vm-tools 2>/dev/null; then
    tools_running="true"
fi

# ---------- Disks: usage % per real filesystem + await ms ----------
# await comes from iostat (sysstat); without it, await is null but usage remains.
declare -A await_by_dev
if command -v iostat >/dev/null 2>&1; then
    # iostat -x -d 1 2 prints two reports: the FIRST is since-boot averages,
    # the SECOND is the 1-second interval — the interval is the live signal,
    # so only the second report block is parsed. sysstat >= 12 has no single
    # "await" column (it was split into r_await/w_await), so the columns are
    # located by header name and await is the I/O-weighted mean of the two.
    while read -r dev await; do
        [ -n "$dev" ] && await_by_dev["$dev"]="$await"
    done < <(iostat -x -d 1 2 2>/dev/null | awk '
        /^Device/ { blk++; for (i=1;i<=NF;i++) { if ($i=="r/s") rs=i; if ($i=="w/s") ws=i; if ($i=="r_await") ra=i; if ($i=="w_await") wa=i } next }
        blk==2 && NF>3 && rs && $1 !~ /^Device/ {
            r=$rs; w=$ws; tot=r+w;
            if (tot>0) printf "%s %.1f\n", $1, ($ra*r + $wa*w)/tot
        }')
fi

disks_json=""
while read -r src tgt pcent size used; do
    # src like /dev/sda1 -> dev sda1; /dev/mapper/<vg>-<lv> is a symlink to
    # ../dm-N and iostat reports the dm-N name, so resolve it or the await
    # lookup can never match on LVM systems
    dev="$(basename "$src")"
    case "$src" in
        /dev/mapper/*)
            resolved="$(readlink -f "$src" 2>/dev/null || true)"
            case "$resolved" in
                /dev/dm-*) dev="$(basename "$resolved")" ;;
            esac
            ;;
    esac
    await="${await_by_dev[$dev]:-null}"
    [ "$await" != "null" ] && await="\"$await\""
    pnum="$(printf '%s' "$pcent" | tr -cd '0-9')"
    disks_json="${disks_json}{\"device\":\"$(json_escape "$dev")\",\"mount\":\"$(json_escape "$tgt")\",\"used_pct\":${pnum:-null},\"await_ms\":$await},"
done < <(COLUMNS=512 df -B1 --output=source,target,pcent,size,used -x tmpfs -x devtmpfs -x overlay 2>/dev/null | tail -n +2)
disks_json="[${disks_json%,}]"

# ---------- Network: cumulative counters per interface (skip lo) ----------
net_json=""
while read -r line; do
    iface="$(printf '%s' "$line" | awk -F: '{print $1}' | tr -d ' ')"
    [ "$iface" = "lo" ] && continue
    [ -z "$iface" ] && continue
    stats="$(printf '%s' "$line" | awk -F: '{print $2}')"
    # fields: rx_bytes rx_packets rx_errs rx_drop ... tx_bytes tx_packets tx_errs ...
    rx_bytes=$(printf '%s' "$stats" | awk '{print $1}')
    rx_err=$(printf '%s' "$stats" | awk '{print $3}')
    tx_bytes=$(printf '%s' "$stats" | awk '{print $9}')
    tx_err=$(printf '%s' "$stats" | awk '{print $11}')
    net_json="${net_json}{\"iface\":\"$(json_escape "$iface")\",\"rx_bytes\":${rx_bytes:-0},\"rx_err\":${rx_err:-0},\"tx_bytes\":${tx_bytes:-0},\"tx_err\":${tx_err:-0}},"
done < <(grep -E '^[[:space:]]*[a-zA-Z0-9._-]+:' /proc/net/dev)
net_json="[${net_json%,}]"

# ---------- Emit one JSON line ----------
printf '%s\n' \
"{\"host\":\"$(json_escape "$HOST")\",\"ts_utc\":\"$TS_UTC\","\
"\"cpu\":{\"usage_pct\":$cpu_pct,\"steal_pct\":$steal_pct,\"load1\":$load1,\"load5\":$load5,\"load15\":$load15},"\
"\"memory\":{\"total_kb\":$mem_total_kb,\"used_kb\":$mem_used_kb,\"avail_kb\":$mem_avail_kb,\"balloon_kb\":$balloon_kb},"\
"\"disks\":$disks_json,"\
"\"network\":$net_json,"\
"\"vmtools\":{\"installed\":$tools_installed,\"running\":$tools_running,\"version\":$tools_version}}" \
    >> "$SPOOL_DIR/${HOST}-${DAY}.jsonl"
