#!/usr/bin/env python3
"""
gen_health_report-v1.1.py — monthly environmental health report generator.

v1.1 fixes (2026-12-04): chart titles and table headers now honor --days
instead of always saying 30; a host with no balloon samples reports "n/a"
for Max ballooned instead of a misleading "0.0 MB".

Reads the JSONL spool files produced by guest_health_collect-v1.1.sh and emits a
Markdown report with Mermaid xychart-beta graphs, per the report template:

    1. CPU usage %      — trailing 30 days, daily averages, one line per host
    2. Memory RAM usage % — trailing 30 days, daily averages, one line per host
    3. Filesystem storage usage % — trailing 30 days, daily averages, one
       chart per host with one line per partition (all mounts)

Plus a compact hypervisor-pressure appendix (avg CPU steal %, avg ballooned
MB, avg disk await ms, vmtools status) — the guest-visible environment-health
proxy, since host hardware telemetry is not collectible without vCenter access.

Usage:
    gen-health-report.py --input-dir /path/to/spool --output report-2026-09.md
    gen-health-report.py --input-dir ./spool --output report.md --days 30

Stdlib only. Nothing leaves the estate.
"""

import argparse
import glob
import json
import os
import statistics
import sys
from collections import defaultdict
from datetime import datetime, timedelta, timezone


def parse_args():
    p = argparse.ArgumentParser(
        description="Generate VM health report (Markdown + Mermaid)."
    )
    p.add_argument(
        "--input-dir",
        required=True,
        help="Directory with <host>-YYYYMMDD.jsonl spool files",
    )
    p.add_argument("--output", required=True, help="Output Markdown file")
    p.add_argument(
        "--days", type=int, default=30, help="Trailing days to chart (default 30)"
    )
    p.add_argument("--title", default=None, help="Report title override")
    return p.parse_args()


def load_samples(input_dir):
    """Yield (host, date_str, sample_dict) for every JSON line found."""
    files = sorted(glob.glob(os.path.join(input_dir, "*.jsonl")))
    if not files:
        print(f"ERROR: no *.jsonl files in {input_dir}", file=sys.stderr)
        sys.exit(1)
    for path in files:
        with open(path) as fh:
            for lineno, line in enumerate(fh, 1):
                line = line.strip()
                if not line:
                    continue
                try:
                    s = json.loads(line)
                except json.JSONDecodeError:
                    print(f"WARN: {path}:{lineno}: bad JSON, skipped", file=sys.stderr)
                    continue
                host = s.get("host", "unknown")
                ts = s.get("ts_utc", "")
                date_str = ts[:10] if len(ts) >= 10 else "unknown"
                yield host, date_str, s


def daily_avg(values):
    vals = [v for v in values if v is not None]
    return round(statistics.fmean(vals), 1) if vals else None


def main():
    args = parse_args()

    # host -> date -> {cpu:[], mem_pct:[], mounts:{mtn:[pct]}, steal:[], balloon:[], await:[]}
    data = defaultdict(
        lambda: defaultdict(
            lambda: {
                "cpu": [],
                "mem_pct": [],
                "mounts": defaultdict(list),
                "steal": [],
                "balloon": [],
                "await": [],
            }
        )
    )
    latest_ts = ""

    for host, date_str, s in load_samples(args.input_dir):
        d = data[host][date_str]
        ts = s.get("ts_utc", "")
        if ts > latest_ts:
            latest_ts = ts

        cpu = s.get("cpu") or {}
        if cpu.get("usage_pct") is not None:
            d["cpu"].append(cpu["usage_pct"])
        if cpu.get("steal_pct") is not None:
            d["steal"].append(cpu["steal_pct"])

        mem = s.get("memory") or {}
        total = mem.get("total_kb") or 0
        used = mem.get("used_kb")
        if total and used is not None:
            d["mem_pct"].append(used / total * 100)
        if mem.get("balloon_kb") is not None:
            d["balloon"].append(mem["balloon_kb"] / 1024.0)  # -> MB

        for disk in s.get("disks") or []:
            mnt = disk.get("mount")
            if mnt and disk.get("used_pct") is not None:
                d["mounts"][mnt].append(disk["used_pct"])
            if disk.get("await_ms") not in (None, "null"):
                try:
                    d["await"].append(float(disk["await_ms"]))
                except (TypeError, ValueError):
                    pass

    if not latest_ts:
        print("ERROR: no usable samples found", file=sys.stderr)
        sys.exit(1)

    end = datetime.strptime(latest_ts[:10], "%Y-%m-%d").date()
    days = [end - timedelta(days=i) for i in range(args.days - 1, -1, -1)]
    day_strs = [d.isoformat() for d in days]
    x_labels = [d.strftime("%b %d") for d in days]

    hosts = sorted(data.keys())

    # Aggregate: host -> metric -> [daily values aligned to `days`];
    # filesystems: host -> mount -> {date_str: daily_avg}
    series = {h: {"cpu": [], "mem": []} for h in hosts}
    fs_daily = {h: defaultdict(dict) for h in hosts}
    fs_series = {h: {} for h in hosts}
    pressure = {}
    for h in hosts:
        steals, balloons, awaits = [], [], []
        for ds in day_strs:
            d = data[h].get(ds)
            if d is None:
                series[h]["cpu"].append(None)
                series[h]["mem"].append(None)
                continue
            series[h]["cpu"].append(daily_avg(d["cpu"]))
            series[h]["mem"].append(daily_avg(d["mem_pct"]))
            for m, vals in d["mounts"].items():
                fs_daily[h][m][ds] = daily_avg(vals)
            steals.extend(d["steal"])
            balloons.extend(d["balloon"])
            awaits.extend(d["await"])
        # align every mount's series to the full day window (None = no data)
        for m in sorted(fs_daily[h]):
            fs_series[h][m] = [fs_daily[h][m].get(ds) for ds in day_strs]
        pressure[h] = {
            "steal_avg": round(statistics.fmean(steals), 2) if steals else None,
            "steal_max": round(max(steals), 2) if steals else None,
            # None (not 0.0) when no balloon samples exist: "0.0 MB" would
            # read as "no ballooning observed" on a host that never reported
            "balloon_max_mb": round(max(balloons), 1) if balloons else None,
            "await_avg": round(statistics.fmean(awaits), 1) if awaits else None,
        }

    def chart(title, ylabel, key, ymax=100):
        lines = [
            "```mermaid",
            "xychart-beta",
            f'    title "{title}"',
            '    x-axis ["' + '", "'.join(x_labels) + '"]',
            f'    y-axis "{ylabel}" 0 --> {ymax}',
        ]
        for h in hosts:
            vals = [str(v if v is not None else 0) for v in series[h][key]]
            lines.append(f'    line [{", ".join(vals)}]')
        lines.append("```")
        # xychart-beta has no series legend; map series order to hosts explicitly
        lines.append("")
        lines.append(
            "Series order: "
            + ", ".join(f"Series {i+1} = {h}" for i, h in enumerate(hosts))
        )
        return "\n".join(lines)

    def summary_table(key, unit="%"):
        rows = [
            f"| Host | {args.days}-day avg | {args.days}-day max | Latest |",
            "|------|------------|------------|--------|",
        ]
        for h in hosts:
            vals = [v for v in series[h][key] if v is not None]
            if not vals:
                rows.append(f"| {h} | no data | no data | no data |")
                continue
            avg = round(statistics.fmean(vals), 1)
            mx = round(max(vals), 1)
            rows.append(f"| {h} | {avg}{unit} | {mx}{unit} | {vals[-1]}{unit} |")
        return "\n".join(rows)

    title = args.title or (
        f"Work VM Environmental Health Report — {days[0].strftime('%b %d')} to "
        f"{days[-1].strftime('%b %d, %Y')}"
    )
    generated = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC")

    md = []
    md.append(f"# {title}")
    md.append("")
    md.append(
        f"_Generated {generated} · {len(hosts)} host(s) · trailing {args.days} days · "
        "guest-collected (no vCenter access; host hardware telemetry out of scope)_"
    )
    md.append("")
    md.append("## 1. CPU Usage")
    md.append("")
    md.append(
        chart(f"CPU Usage % — trailing {args.days} days (daily avg)", "Percent", "cpu")
    )
    md.append("")
    md.append(summary_table("cpu"))
    md.append("")
    md.append("## 2. Memory (RAM) Usage")
    md.append("")
    md.append(
        chart(
            f"Memory Usage % — trailing {args.days} days (daily avg)", "Percent", "mem"
        )
    )
    md.append("")
    md.append(summary_table("mem"))
    md.append("")
    md.append("## 3. Filesystem Storage Usage (all partitions)")
    md.append("")
    for h in hosts:
        if not fs_series[h]:
            md.append(f"### {h}")
            md.append("")
            md.append("No filesystem data.")
            md.append("")
            continue
        md.append(f"### {h}")
        md.append("")
        clines = [
            "```mermaid",
            "xychart-beta",
            f'    title "Filesystem Usage % — {h} — trailing {args.days} days (daily avg)"',
            '    x-axis ["' + '", "'.join(x_labels) + '"]',
            '    y-axis "Percent" 0 --> 100',
        ]
        for m in sorted(fs_series[h]):
            vals = [str(v if v is not None else 0) for v in fs_series[h][m]]
            clines.append(f'    line [{", ".join(vals)}]')
        clines.append("```")
        clines.append("")
        clines.append(
            "Series order: "
            + ", ".join(
                f"Series {i+1} = {m}" for i, m in enumerate(sorted(fs_series[h]))
            )
        )
        md.append("\n".join(clines))
        md.append("")
    md.append(
        f"| Host | Partition | {args.days}-day avg | {args.days}-day max | Latest |"
    )
    md.append("|------|-----------|------------|------------|--------|")
    for h in hosts:
        for m in sorted(fs_series[h]):
            vals = [v for v in fs_series[h][m] if v is not None]
            if not vals:
                md.append(f"| {h} | {m} | no data | no data | no data |")
                continue
            avg = round(statistics.fmean(vals), 1)
            mx = round(max(vals), 1)
            md.append(f"| {h} | {m} | {avg}% | {mx}% | {vals[-1]}% |")
    md.append("")
    md.append("## Appendix: Hypervisor-Pressure Signals")
    md.append("")
    md.append(
        "Guest-visible proxy for host/hypervisor health (true hardware telemetry "
        "requires vCenter access). Sustained steal % or growing ballooning merit "
        "a conversation with the VMware admins."
    )
    md.append("")
    md.append("| Host | Avg steal % | Max steal % | Max ballooned | Avg disk await |")
    md.append("|------|-------------|-------------|---------------|----------------|")
    for h in hosts:
        p = pressure[h]
        sa = f"{p['steal_avg']}%" if p["steal_avg"] is not None else "n/a"
        sm = f"{p['steal_max']}%" if p["steal_max"] is not None else "n/a"
        aw = f"{p['await_avg']} ms" if p["await_avg"] is not None else "n/a"
        bm = f"{p['balloon_max_mb']} MB" if p["balloon_max_mb"] is not None else "n/a"
        md.append(f"| {h} | {sa} | {sm} | {bm} | {aw} |")
    md.append("")

    with open(args.output, "w") as fh:
        fh.write("\n".join(md))
    print(f"Wrote {args.output} ({len(hosts)} hosts, {args.days} days)")


if __name__ == "__main__":
    main()
