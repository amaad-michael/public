# Work VM Environmental Health — collector

## What this is

`guest_health_collect-v1.1.sh` runs on each work VM (guest-only; no vCenter
access needed) and appends one JSON line per run to a daily spool file. It
captures:

- **Guest system health:** CPU %, load averages, memory used/available,
  per-filesystem disk usage %, per-interface network counters
- **Hypervisor-pressure signals** (the environment-health proxy, since true
  host telemetry — temps, fans, PSUs, RAID, physical SMART — is not visible
  from a guest): **CPU steal %**, **memory balloon KB**, **disk await ms**,
  **open-vm-tools installed/running/version**

Missing optional tools degrade gracefully: no `iostat` → `await_ms` is null;
no `vmware-toolbox-cmd` → `balloon_kb` is null, tools reported not installed.
A partial sample is always better than no sample.

## Deploy

On each VM (as root):

```bash
mkdir -p /opt/guest-health
# copy guest_health_collect-v1.1.sh here, chmod +x
```

Cron — every 5 minutes:

```bash
*/5 * * * * /opt/guest-health/guest_health_collect-v1.1.sh >/dev/null 2>&1
```

Spool: `/var/spool/guest-health/<hostname>-YYYYMMDD.jsonl` (override with
`SPOOL_DIR=` env). At month end, gather the month's `*.jsonl` files for the
report generator.

## Report generator

The **report generator** (`gen_health_report-v1.1.py`, stdlib only) is built
per the report template: trailing-30-day Mermaid xychart graphs for CPU
usage %, Memory RAM usage %, and filesystem storage usage % — one line per
host for CPU/RAM, one chart per host with one line per partition (all
mounts) for storage — each with an avg/max/latest summary table, plus a
hypervisor-pressure appendix (steal %, ballooning, disk await). Tested with
synthetic spool data — output verified.

```bash
gen_health_report-v1.1.py --input-dir /var/spool/guest-health --output report-2026-09.md
```

## Changes in v1.1 (2026-12-04)

- Collector: CPU steal % was silently always 0.0 — the sampler never read
  the steal field from `/proc/stat`. Fixed; steal and usage % are real now.
- Collector: disk await parsing was written against a pre-12 sysstat column
  layout and read the wrong column on current sysstat. Now header-driven,
  uses the interval report only, and computes the I/O-weighted mean of
  `r_await`/`w_await`.
- Collector: `/dev/mapper/*` filesystem sources resolve to their `dm-N`
  names, so the await lookup can match on LVM guests.
- Collector: `df` runs with a wide `COLUMNS` so long device names cannot
  wrap a record across two lines; JSON string values are stripped of
  control characters.
- Generator: chart titles and table headers honor `--days` instead of
  always saying 30; a host with no balloon samples reports `n/a` for Max
  ballooned instead of a misleading `0.0 MB`.
