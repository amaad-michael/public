# scripts/monitoring

Two standalone cron checkers, one deploy wrapper, one lifecycle
controller, one SMART harvester, and one guest-VM health kit
(`guest_health/`, for VMs whose hypervisor the operator cannot
manage). The checkers collect cron
configuration (one host at a time, or the whole fleet over SSH)
and change nothing on the hosts they inspect. The harvester
collects drive-health data and writes only its report files; the
deploy wrapper and the controller are the scripts here that
change state, and only on the host they run on (the controller's
Ansible deploy form acts on its target host). Backup manifest
integrity lives in `scripts/backups`: see the last section.

## deploy_monitoring_stack.sh

Bash deploy wrapper for the cluster's Extended Observability Stack
(formerly called the standby monitoring stack) in
`containers/monitoring/` (Prometheus, Grafana, Alertmanager, Traefik,
ntfy, step-ca, Headscale, Vaultwarden, Uptime Kuma). The stack is
Docker-native by design; this is the local-run form of its
deployment, and the Ansible form is
`ansible/playbooks/monitoring/deploy_monitoring.yml`.

```bash
./deploy_monitoring_stack.sh              # validate, pull, up, verify
./deploy_monitoring_stack.sh --dry-run    # validate and render only
```

- Gates, in order, each failing loudly before anything starts:
  Docker with the Compose v2 plugin present, `.env` present (a
  mode other than 600 draws a warning, not a stop), no
  `REPLACE_ME` placeholder left, and a
  non-empty `GRAFANA_ADMIN_PASSWORD` value, the three
  host-local configs (`ntfy.conf`, `headscale.conf`,
  `policy.hujson`) present, and `docker compose config` renders.
- Then: `docker compose pull` (unless `--skip-pull`), `docker
  compose up -d`, and a health loop that requires every service to
  report `(healthy)` within `--wait` seconds (default 120).
- `--project-dir DIR` deploys a checkout elsewhere; by default the
  project is `containers/monitoring/` relative to this script.

## extended_observability_control-v1.0.sh

Lifecycle controller for the Extended Observability Stack in
`containers/monitoring/` (the 9-service Docker stack formerly
called the standby monitoring stack; functional `standby-`
identifiers did not change). One entry point owns the stack end
to end, in the shape of the neo1 observability control script:

```bash
./extended_observability_control-v1.0.sh deploy [--form container|bash|ansible]
./extended_observability_control-v1.0.sh verify | status | up | down | restart
./extended_observability_control-v1.0.sh uninstall [--purge]
```

- The runtime state is the compose project; the three forms are
  deploy routes into it. `deploy` defaults to the controller's own
  container form (same gates as the wrapper below, then pull, up,
  verify); `--form bash` delegates to
  `deploy_monitoring_stack.sh` and `--form ansible` to
  `ansible/playbooks/monitoring/deploy_monitoring.yml` (`--host`
  required). All other verbs act on the project whichever form
  deployed it.
- The compose project name defaults to `standby` on every call
  (overridable with `--project-name` or `EOS_PROJECT_NAME`; the
  stack's docs name the data volumes `standby_<volume>`;
  neither shipped deploy route set a name, so their volumes
  silently took the checkout directory's name). `status` warns if
  it finds containers under that default name.
- Secrets follow `containers/monitoring/SECRETS_MANAGEMENT.md`:
  `.env` values are never printed, gates check presence only, and
  rendered compose data is limited to service, volume, and image
  names (a full `docker compose config` render interpolates the
  Grafana admin password into its output).
- `down` and `uninstall` preserve all 8 named volumes, `.env`,
  and the host-local configs; `uninstall --purge` removes the
  volumes too, after a typed confirmation (the word is
  `observability`) and a closing verification pass.

## smart_harvest.sh

The bash form of the SMART harvest: the Ansible form is
`ansible/playbooks/healthchecks/smart_harvest-v1.0.yml` and the
Docker form is `containers/health_smart/`. It collects SMART data
from every physical disk on the host it runs on and writes one
JSON report per host (`./smart-data/<host>.json` by default), with
the same fields as the Ansible form: per-drive device, rc, SMART
support, overall health, model, serial number, temperature, and
power-on hours, plus the full smartctl JSON.

```bash
sudo ./smart_harvest.sh                          # auto-discover via lsblk
sudo ./smart_harvest.sh /dev/sda                 # pinned drive list
sudo ./smart_harvest.sh --keep-history --extra-args "-d sat"
```

- Needs smartmontools and python3 on the host; both are checked up
  front and a missing one fails loudly before anything runs.
- Collection is read-only (`smartctl --json --all`, 60 second
  timeout per drive). Drives without SMART support are captured as
  unsupported rather than failing the run, and re-running
  overwrites the same report file — it never duplicates data.
- `--output-dir DIR` changes where reports land;
  `--keep-history` also keeps a dated copy under
  `<output-dir>/history/`.

## local_cron_checker.sh

Run on the host it audits. It collects, in one file:

- User crontabs for every account with UID 1000 or higher and a bash
  or sh login shell (`crontab -u <user> -l`)
- `/etc/crontab`
- Every file in `/etc/cron.d/`
- Listings of `/etc/cron.hourly`, `/etc/cron.daily`,
  `/etc/cron.weekly`, and `/etc/cron.monthly`

Output: `/var/log/cron_audit/local_cronjobs_YYYYMMDD_HHMMSS.log`,
created with mode 600. Reading other users' crontabs and writing
under `/var/log` require root.

## remote_cron_checker.sh

Run from one host; it SSHes to the six fleet addresses
(192.168.0.100 to 105, pi0 to pi4 and neo1) and collects the same
material from each into a single file,
`/var/log/cron_audit/cronjobs_full_YYYYMMDD_HHMMSS.log`, with one
section per host. A host that fails the 10-second SSH check is logged
as an error and skipped. One difference from the local checker: the
remote version collects crontabs for all users with UID 1000 or
higher, without the login-shell filter.

Both checkers suit an on-demand or scheduled audit. Every run writes
a new timestamped file; nothing is overwritten, so the directory
becomes the audit history.

## audit_journal_persistence.sh

Read-only audit of systemd-journald persistence across the fleet
(pi0, pi1, pi2, pi3, pi4, neo1). For each node it reports the
effective `Storage=` value, whether `/var/log/journal` exists,
how many boots the on-disk journal knows about, and disk usage,
and prints a PERSISTENT / VOLATILE / UNREACHABLE / ERROR verdict
per node. With `--write-fixes DIR` it also generates one
idempotent fix script per volatile node (drop-in
`Storage=persistent`, tmpfiles creation of `/var/log/journal`,
journald restart, verification). Run it from pi1, where the
fleet hostnames resolve; `--local` audits the host it runs on.
It changes nothing on any node it inspects.

## guest_health/

A two-part kit for sampling health inside a VMware guest when no
vCenter access is available. The collector,
`guest_health_collect-v1.1.sh`, runs on
each guest every five minutes and appends one JSON line per run to a
daily spool file (guest CPU/memory/filesystem/network plus the
guest-visible hypervisor-pressure signals — CPU steal %, memory
ballooning, disk await, open-vm-tools status), and
`gen_health_report-v1.1.py` turns a month of spool files into a
Markdown report with trailing-30-day Mermaid charts and a
hypervisor-pressure appendix. Both degrade gracefully when optional
tools are absent: a partial sample beats no sample. The kit's own
README carries the deploy steps.

## Backup manifest integrity

This folder no longer carries its own backup checker: the repo's
single SHA-256 manifest tool is
[`scripts/backups/backup_integrity_tool-v1.sh`](../backups/backup_integrity_tool-v1.sh)
(guide: [`backup_integrity_tool_guide-v1.1.md`](../backups/backup_integrity_tool_guide-v1.1.md)).
The former `local_backups_checker.sh` was removed on 2026-10-22
because the two tools wrote incompatible manifests that could not
verify each other's output. Note that any `backup.manifest` files
the old tool produced cannot be verified by the surviving tool;
regenerate manifests with the backups tool.
