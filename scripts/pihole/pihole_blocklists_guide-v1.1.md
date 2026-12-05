# Pi-hole Blocklists Guide

Version: 1.1 (2026-12-04). Companion to `pihole_init_blocklists.sh` in
this folder and the Pi-hole + Unbound stack in `containers/pihole/`.

Version 1.0 documented the retired `pihole-backup` deployment (an
initdb.d hook in a differently-shaped stack). That deployment is gone;
this edition documents the current stack and its seeding script.

## The lists

Five lists, chosen for balanced coverage on a home LAN:

| Blocklist | Source | Approx. domains | Purpose |
| --- | --- | --- | --- |
| Hagezi Pro Mini | GitHub | ~50K | Ads, tracking, phishing (balanced) |
| Hagezi TIF Mini | GitHub | ~50K | Tracking, fingerprinting (minimal) |
| Hagezi Multi Normal | GitLab | ~139K | Ads, tracking, malware (normal) |
| Hagezi TIF Medium | Codeberg | ~297K | Tracking, fingerprinting (aggressive) |
| OISD Big | OISD | ~208K | Comprehensive (ads, malware, tracking) |

Total estimated coverage: ~440K unique domains after Pi-hole
deduplicates the overlap in gravity.

URLs, exactly as the seeding script inserts them:

```
https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/pro.mini.txt
https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/tif.mini.txt
https://gitlab.com/hagezi/mirror/-/raw/main/dns-blocklists/adblock/multi.txt
https://codeberg.org/hagezi/mirror2/raw/branch/main/dns-blocklists/adblock/tif.medium.txt
https://big.oisd.nl
```

## How seeding works now

The compose stack does not seed blocklists by itself. Two supported
routes, both ending in the same place:

- **At install time:** the install script
  (`scripts/pihole/install_pihole_unbound.sh`) accepts
  `--with-blocklists`, which runs the seeding script inside the
  container after a healthy start.
- **Manually, once after the first start:** run
  `pihole_init_blocklists.sh` inside the running Pi-hole container
  against its `/etc/pihole/gravity.db`. The stack README
  (`containers/pihole/README.md`, "First start and blocklists") carries
  the exact invocation.

What the seeding script does:

- Waits for `gravity.db` to exist (up to 30 attempts).
- Inserts the five lists into the `adlist` table with
  `INSERT OR IGNORE`, so re-running it is safe and changes nothing the
  second time.
- Runs the inserts through `pihole-FTL sqlite3`. The Pi-hole image
  ships no standalone `sqlite3` binary; calling plain `sqlite3`
  inside the container fails. (Learned on neo1, 2026-11-11, when all
  five inserts failed until they were run through the FTL shell.)
- Triggers a gravity update (`pihole -g`) and prints the adlist count
  and the gravity domain count.

Persistence: `gravity.db` lives in the stack's `pihole_etc` volume, so
the seeded lists survive container recreation and image upgrades. An
upgrade that only changes the image tag does not need a re-seed.

## Verify

Inside the container:

```bash
pihole-FTL sqlite3 /etc/pihole/gravity.db \
  "SELECT comment FROM adlist ORDER BY comment;"
pihole-FTL sqlite3 /etc/pihole/gravity.db \
  "SELECT COUNT(*) FROM gravity;"
```

Expected: the five list names, and a gravity count in the ~440K range.

From any LAN machine, against the host's DNS address:

```bash
dig @192.168.0.104 doubleclick.net +short
dig @192.168.0.104 google.com +short
```

A blocked domain returns `0.0.0.0`; a normal domain returns its real
addresses. The same checks appear in the stack's DNS test suite
(`scripts/pihole/dns_test_pihole_unbound_linted.sh`).

In the web UI, the Lists page shows the five lists and their enabled
state.

## Customization

All changes go through the same FTL sqlite3 shell, or the web UI's
Lists page.

Add a list:

```bash
pihole-FTL sqlite3 /etc/pihole/gravity.db \
  "INSERT OR IGNORE INTO adlist (address, enabled, comment) VALUES ('[URL]', 1, '[NAME]');"
```

Disable a list (keeps it seeded, stops it loading):

```bash
pihole-FTL sqlite3 /etc/pihole/gravity.db \
  "UPDATE adlist SET enabled = 0 WHERE comment = 'Hagezi TIF Medium';"
```

Remove a list:

```bash
pihole-FTL sqlite3 /etc/pihole/gravity.db \
  "DELETE FROM adlist WHERE comment = 'Hagezi TIF Medium';"
```

Run `pihole -g` after any change so gravity picks it up.

Per-domain exceptions belong in the web UI (exact allow/deny entries),
not in adlist surgery.

## Sync between hosts

There is no gravity.db copying step anymore. Each DNS host (pi0, pi4,
neo1) seeds its own database by running the same script; because the
script is idempotent and the list set is defined in one place, the
three hosts converge by construction.

## Troubleshooting

- **Gravity update fails or hangs:** check the container logs
  (`docker logs pihole`), disk space on the `pihole_etc` volume, and
  database integrity:
  `pihole-FTL sqlite3 /etc/pihole/gravity.db "PRAGMA integrity_check;"`
- **Lists seeded but nothing blocks:** confirm the lists are enabled
  (the `adlist` query above), run `pihole -g`, then re-test with dig.
  Also confirm the client is actually querying this Pi-hole and not a
  secondary resolver.
- **Too many false positives:** disable Hagezi TIF Medium first (the
  most aggressive list), allow the specific domain in the web UI, and
  re-run gravity.
- **Slow queries:** check the gravity size; if the total passes ~500K
  domains on a Pi-class host, dropping TIF Medium is the first lever.

## Maintenance

- Weekly: glance at the blocked-query percentage (10–30% is the
  healthy band for this list set) and any false positives.
- Monthly: force a gravity update (`pihole -g`) if the scheduled one
  has not run.
- Quarterly: re-check the list URLs; Hagezi mirrors occasionally move.
- Annually: re-evaluate the selection itself against the reference
  table below.

## Reference: the Hagezi tiers

| List | Approx. size | Character |
| --- | --- | --- |
| Pro Mini | ~50K | Ads, tracking, phishing (balanced) |
| Pro Normal | ~150K | Ads, tracking, malware (normal) |
| TIF Mini | ~50K | Tracking, fingerprinting (minimal) |
| TIF Medium | ~297K | Tracking, fingerprinting (aggressive) |
| Multi Normal | ~139K | Ads, malware, tracking, phishing (normal) |

- Balanced selection: Pro Mini + TIF Mini + Multi Normal.
- Aggressive selection: all five (the seeded set).
- Minimal selection: Pro Mini only.
