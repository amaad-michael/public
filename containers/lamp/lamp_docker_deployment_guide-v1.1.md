# LAMP Docker Deployment Guide

Version: 1.1 (2026-12-04). Companion to the stack README in this folder
(`containers/lamp/README.md`), which is the short form; this guide is
the full deployment walkthrough.

Version 1.0 documented a per-node Ansible deployment (separate compose
files for pi2 and pi3, deployed by a playbook) that was never this
stack's shape. This edition documents the stack as it ships here.

## What the stack is

Three services on a private bridge network (`lamp-net`), hardened in
the house style (cap_drop ALL with named adds, no-new-privileges,
read-only root filesystems, tmpfs where the processes write, resource
limits, healthchecks on all three):

| Service | Image | Role | Reachable at |
| --- | --- | --- | --- |
| `web` | httpd:2.4 | Apache front end | host port 8083 (the only published port) |
| `php` | lamp-php:8.3-fpm (built from `php/Dockerfile`) | PHP-FPM 8.3 with mysqli + pdo_mysql | FastCGI 9000, `lamp-net` only |
| `db` | mariadb:10.11 | MariaDB, full-life stream | 3306, `lamp-net` only, never published |

Port 8083 is deliberate: the monitoring stack already publishes
8080/8081/8082 and the Pi-hole stack 80/443 when stacks share a host,
so 8083 is the next free slot.

Both `web` and `php` mount `./html` read-only at `/var/www/html`. The
shared path is what makes the SCRIPT_FILENAME httpd passes match the
file PHP-FPM reads; do not mount different host paths into the two
services.

State: everything persistent lives in the `lamp_db` volume. The
docroot is the `html/` subdirectory of this repo directory.

Versions follow the Rocky bare-metal installer
(`scripts/provisioning/lamp_install_rocky10.sh`): httpd 2.4, PHP 8.3,
MariaDB 10.11. The Debian installer builds the same shape with its
distro defaults (PHP 8.4, MariaDB 11.8); this stack matches the Rocky
pins, not the Debian ones.

## Prerequisites

- Docker with the compose plugin, or Podman with podman-compose.
- On Rocky with Podman, the bind mounts (`./html`, the httpd configs)
  need SELinux relabeling; the compose file already carries `:Z`/`:z`
  on those mounts. See "Running these stacks on Rocky with Podman" in
  the containers README for the full picture (the 2026-12-01 pi3
  shakedown used this stack as its vehicle).
- This folder, from a checkout of the repo.

## Step 1: Configure credentials

```bash
cp lamp_env.example .env
```

Set `MYSQL_ROOT_PASSWORD`, `MYSQL_USER`, and `MYSQL_PASSWORD` in
`.env` (the database name defaults to `lamp`; override with
`MYSQL_DATABASE`). Generate both passwords at 32 characters (Proton
Pass, or `openssl rand -hex 16`), then:

```bash
chmod 600 .env
```

Compose refuses to start until the three required values are set —
that refusal is the stack working as designed, not an error to work
around. The root password is break-glass for the database only; the
application connects as `MYSQL_USER`.

One consequence to know before first start: the database initializes
from `.env` on the FIRST start only. Changing `.env` afterwards does
not change the already-initialized database.

## Step 2: Deploy

```bash
docker compose up -d --build
```

The `--build` builds the `php` image (official php:8.3-fpm plus the
mysqli and pdo_mysql drivers — the stock image ships mysqlnd with no
driver, which is the gap the bare-metal installers close with the
php-mysqlnd package).

Start order is health-gated: `db` must be healthy before `php`
starts, and `php` healthy before `web`.

## Step 3: Verify (the canary)

The shipped `html/index.php` is the proof page. It prints the PHP
version, connects to MariaDB as the app user, and runs
`SELECT VERSION()`:

```bash
curl -s http://localhost:8083/
```

A healthy stack answers with three lines ending in `LAMP OK` (PHP
version, MariaDB 10.11.x version, LAMP OK). Any failure prints
`MariaDB FAIL` with the connection error and returns HTTP 500.

```bash
docker compose ps
```

The web healthcheck requests the same page, so `ps` shows the whole
chain's health, not just httpd's.

## Step 4: Put real content in

Replace `html/index.php` with the real site. Both `web` and `php` see
the same `./html` directory, so no rebuild is needed for content
changes; a browser refresh is enough. (The canary page is worth
keeping somewhere before replacing it — it is the fastest end-to-end
check this stack has.)

## Managing the stack

```bash
docker compose ps                 # status and health
docker compose logs -f web        # follow a service's logs
docker compose restart php        # restart one service
docker compose down               # stop (keeps the lamp_db volume)
docker compose up -d              # start again
```

Shell access for debugging:

```bash
docker compose exec web bash
docker compose exec php bash
docker compose exec db mariadb -u root -p
```

## Backups

For a portable logical backup of the database:

```bash
docker compose exec db mariadb-dump -u root -p lamp > lamp.sql
```

(adjust the database name if `.env` sets a different one). The
docroot is backed up with the repo. The `lamp_db` volume itself can
additionally be archived with any volume-backup tooling; the logical
dump is the portable form.

To reset the stack to a truly clean first start — destroying the
database — `docker compose down -v` removes the volume. That is the
only way `.env` credential changes take effect on an
already-initialized database, and it is destructive by definition.

## Updating

```bash
docker compose pull
docker compose up -d --build
```

One watch item: `httpd/httpd.conf` is the httpd:2.4 image's own
default config with a five-line diff (proxy and proxy_fcgi modules
enabled, DocumentRoot moved to /var/www/html, an Include of
`httpd/lamp.conf`, which carries the PHP handler). Because it tracks
the image default, re-check that diff when the 2.4 image moves.

## Troubleshooting

- **Compose refuses to start, naming a variable:** one of
  `MYSQL_ROOT_PASSWORD`, `MYSQL_USER`, `MYSQL_PASSWORD` is unset in
  `.env`. Set it; do not bypass the guard.
- **The canary prints `MariaDB FAIL`:** if the stack just started,
  give `db` time to initialize and watch `docker compose ps` for
  healthy. If the database volume was initialized earlier with
  different credentials, the current `.env` no longer matches it —
  either restore the original values or reset with `down -v` and lose
  the data deliberately.
- **Permission denied on the bind mounts (Rocky/Podman):** SELinux.
  Confirm the mounts carry their `:Z`/`:z` flags in the compose file
  and recreate the containers; see the containers README's Podman
  section.
- **Host port 8083 already in use:** something else on the host
  publishes it. Find it with `docker compose ps` across stacks or
  `ss -ltnp`; do not renumber this stack casually — 8083 was chosen
  against the other stacks' published ports.
- **A service shows unhealthy:** read its logs first
  (`docker compose logs <service>`). The healthchecks chain, so a
  `db` failure surfaces as `php` and `web` never becoming healthy —
  start at the bottom of the chain.

## Security posture, in one place

- Only `web` publishes a port; the database is never published.
- cap_drop ALL everywhere; the adds are the minimum each process
  needs (NET_BIND_SERVICE and SETUID/SETGID for httpd, CHOWN and
  DAC_OVERRIDE added for MariaDB's data-volume work).
- Read-only root filesystems, with tmpfs for the paths the processes
  legitimately write.
- Credentials exist only in the host-side `.env` (mode 600, never
  committed).
