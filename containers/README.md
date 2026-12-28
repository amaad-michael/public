# containers

Docker Compose stacks, one folder per project. Each project README
covers its own setup and verification; this page collects the one
pattern they share: files that live only on the deployment host.

## 📦 Host-side files (never committed)

Some stacks read configuration or secrets from files that exist only
on the host. A fresh clone will not have them, and the affected
services will not start until they exist. Keep every `.env` at
chmod 600. The pattern per project:

- **monitoring**: three configs the compose mounts, created on the
  host and git-ignored by name (ntfy.conf, headscale.conf,
  policy.hujson), plus a `.env` copied from `.env.example` holding GRAFANA_ADMIN_PASSWORD, with the TRAEFIK_AUTH_HASH line the template already carries filled in (generation: see the monitoring README). Compose refuses to start Grafana until the password variable is set.
- **pihole**: a `.env` copied from `pi_dns_env.example`, holding the
  image pins (PIHOLE_TAG, UNBOUND_TAG) and PIHOLE_API_PASSWORD.
  Compose refuses to render until both tags are pinned.
- **telltale**: a `.env` copied from `telltale_env.example`, holding
  the one image pin (TELLTALE_TAG). Compose refuses to start until
  the tag is pinned. The config itself is committed (`telltale.toml`,
  with the Mode B alternate `telltale-modeb.toml` alongside) and
  bind-mounted read-only; state lives in the `telltale_data` volume.
- **gitea**: a `.env` copied from `gitea_env.example`, holding
  GITEA_SECRET_KEY and GITEA_INTERNAL_TOKEN, plus GITEA_DOMAIN and
  GITEA_ROOT_URL. Compose refuses to start until both secrets are set.
- **jenkins**: no `.env` and no host-side secrets. The stack holds no
  credentials of its own; the first-run setup wizard generates the
  initial admin password inside the container.
- **lamp**: a `.env` copied from `lamp_env.example`, holding
  MYSQL_ROOT_PASSWORD, MYSQL_DATABASE, MYSQL_USER, and
  MYSQL_PASSWORD. Compose refuses to start until the credentials are
  set.
- **llm**: a `.env` copied from `llm_env.example`, holding
  LLM_MODELS_DIR and the two model filenames (LLM_HEAVY_MODEL,
  LLM_LIGHT_MODEL), plus sizing and port options. Compose refuses to
  render while a model filename is unset.
- **gpu_llm**: a `.env` copied from `.env.example`. Four values are
  required (RENDER_GID, VIDEO_GID, WEBUI_SECRET_KEY, SEARXNG_SECRET)
  and compose refuses to render without them; the model list, ports,
  and keep-alive are optional overrides in the same file.
- **optiplex_llm**: no `.env` required. Every setting has a shipped
  default; `.env.example` documents the optional overrides.
- **cockpit**: no `.env` and no secrets by design. The stack holds no
  credentials; authentication happens at login, with each user's own
  account on the target host.
- **neo1-observability_docker**: a `.env` copied from `.env.example`
  (image pins pre-filled with the verified tags; set
  GRAFANA_ADMIN_PASSWORD), plus a `secrets/` directory created on the
  host holding `ntfy.token` and the backup SSH keys under `secrets/ssh/`.
  Compose refuses to start until the pins and the Grafana password are
  set.
- **scanner**: no `.env`. The image is built locally from the
  Dockerfile and run on demand.
- **health_smart**: no `.env` and no secrets. The collector mounts
  the repo's health scripts read-only from the checkout and writes
  reports to `./reports/` on the host; it needs host-device access
  (privileged, `/dev`, `pid: host`) — see its README.
- **backup_integrity**: no `.env` and no secrets. The image is built
  locally and run on demand against a data directory
  (`BACKUP_INTEGRITY_DIR`, default `./data`).
- **cron_audit**: no `.env` and no secrets. The image is built locally;
  the host's cron configuration is mounted read-only at `/host`.
- **firewall_audit**: no `.env` and no secrets. The image is built
  locally and runs with host networking (`network_mode: host`,
  CAP_NET_ADMIN) against the host's firewall, with its configuration
  directories mounted read-only.
- **ops_toolkit**: no `.env` and no secrets. The image is built locally;
  configuration ships in the image and output persists in named
  volumes (`ops_log`, `ops_state`).
- **open_terminal**: a `.env` copied from
  `open_terminal_env.example`, holding OPEN_TERMINAL_API_KEY (the
  key the bash form generates at
  `/var/lib/open-terminal/api_key.txt`; reuse that value when
  switching forms) and optionally OPEN_TERMINAL_WORKSPACE. Compose
  refuses to start until the API key is set.

## 🐳 Running these stacks on Rocky with Podman

> **Status: TESTED (2026-12-01).** This section was exercised
> on pi3 (Rocky Linux 10.3, Podman 6.1.4, podman-compose 1.5.0
> from EPEL, crun) using the lamp stack as the shakedown
> vehicle, run rootful. What was proven, what failed, and what
> is still open are recorded under "Shakedown results
> (2026-12-01)" below. Statements outside that subsection that
> are still framed as expectations remain unverified.

Rocky does not ship Docker; its native container engine is
Podman. These stacks can in principle run under it, with the
following known considerations.

### Shakedown results (2026-12-01)

Verified on pi3 against the lamp stack, from the host's own
output at each step:

- **Required-variable interpolation (`${VAR:?}`): works as
  designed.** With an `.env` copied from the example but not
  filled in, podman-compose aborts at parse time
  (`RuntimeError: set MYSQL_PASSWORD in .env`) and creates
  nothing.
- **Image builds: work as-is.** The lamp php image (a `build:`
  section on a php:8.3-fpm base) builds cleanly under Podman.
- **Unqualified image names do not reach Docker Hub on the
  run path.** Rocky's unqualified-search-registries list puts
  registry.access.redhat.com first, and a pull of a Docker Hub
  library image under its short name (mariadb:10.11,
  httpd:2.4) fails there with "Repo not found" instead of
  falling through. Pull fully qualified names
  (docker.io/library/...) once before the first `up`, or
  qualify the names in the compose file. The build path did
  fall through to docker.io for the php base image; the run
  path did not.
- **Memory limits and reservations cannot start on a
  Raspberry Pi kernel.** The Pi kernel boots with
  `cgroup_disable=memory`, so the cgroup v2 memory controller
  does not exist. crun refuses to start any container whose
  generated OCI spec contains a memory object — a
  `deploy.resources` memory limit or reservation, at any
  value, including 0 (a compose override that zeroes the
  values leaves the object in the spec; the entries have to
  be absent). Plain, in-pod, and CPU-only containers carry no
  memory object and start normally. Docker Compose on the
  same kernel posture discards the limits with a warning
  instead (observed on the pihole rollout, 2026-11-11). On
  such a host, run these stacks from a compose copy with the
  memory entries deleted.
- **`depends_on: service_healthy` has an indefinite failure
  mode.** When a dependency is never created or fails to
  start, podman-compose 1.5.0 waits in its dependency check
  with no timeout and no failure propagation; the run has to
  be interrupted manually (observed three times). The success
  path was exercised later the same day, once the fix set
  below was in place: `podman-compose up` started the db,
  waited for its healthy state, then started php and web in
  order and returned (see the closing note below).
- **podman-compose appends `healthcheck.test` across `-f`
  files instead of replacing it.** A healthcheck supplied in
  a second compose file concatenates onto the original test
  rather than overriding it (proven by `podman inspect` of
  the created container). Docker Compose replaces. Any
  healthcheck adjustment for podman-compose must be edited
  into the single compose file in place.
- **The db healthcheck fails as shipped under the stack's
  `cap_drop: ALL`.** The image's `healthcheck.sh --connect
  --innodb_initialized` reads its credentials from
  `/var/lib/mysql/.my-healthcheck.cnf`, a file the entrypoint
  creates mode 600 owned by mysql. Podman runs the healthcheck
  as root; with all capabilities dropped, root has no DAC
  override and cannot read the file, so the check fails before
  it talks to the server — 16 consecutive failures with
  "Could not open required defaults file" while the server log
  shows "ready for connections." The check passes when run as
  the mysql user, and as root through `gosu mysql`. The
  working adjustment is to run the check as mysql (for
  example, `test: ["CMD", "gosu", "mysql", "healthcheck.sh",
  "--connect", "--innodb_initialized"]`). The `--su-mysql`
  flag form fails identically in this image.
- **The MariaDB entrypoint cannot restart against a
  populated datadir under `cap_drop: ALL`.** On every start
  after the first, the entrypoint's root phase walks the
  datadir (a `find` plus ownership repair); the datadir's
  directories are `drwx------` owned by mysql, and root
  without capabilities cannot traverse them — the container
  fails with "Permission denied" on each database directory
  and restart-loops (214 restarts observed). Proven by A/B
  on pi3: the same walk with default capabilities completes
  cleanly; with `--cap-drop ALL` it reproduces the failure
  verbatim. The first start works only because the datadir
  is empty. The fix is a DAC_OVERRIDE add-back for the db
  service, which the entrypoint's own operations require
  (it also creates files inside those mysql-owned
  directories, which read-only traversal rights would not
  cover).
- **php and web need SETUID/SETGID add-backs (deduced
  during the shakedown; execution-proven by the
  confirmation run).**
  Both services run a master
  process that drops to www-data workers; under
  `cap_drop: ALL` with no add-back, the setuid call has no
  privilege behind it. The db service already carries these
  add-backs for its own privilege drops; php and web ship
  without them. The fix set adds them to both, and in the
  confirmation run both services came up healthy under
  `cap_drop: ALL` with the add-backs in place.
- **SELinux: both legs cleared.** The lamp named volume
  carries the shared `container_file_t:s0` label,
  compatible with the container's MCS categories, and the
  audit log shows no AVC denials — SELinux did not cause
  the restart failure above. The bind mounts were exercised
  in the confirmation run: with the fix set's labels (the
  httpd config mounts `:ro,Z`, the shared `./html` mount
  `:ro,z`), web and php ran healthy under SELinux Enforcing
  and served the canary.
- **The fix set is landed, and the stack is confirmed
  running under Podman on pi3.** The lamp fixes (fully
  qualified image names, memory entries deleted, the gosu
  healthcheck edited into the file, DAC_OVERRIDE for db,
  SETUID/SETGID for php and web, the SELinux labels above)
  were first verified in a sandbox rig running the images'
  own files: MariaDB 10.11.20 via its real entrypoint,
  php-fpm 8.3.37 with the Dockerfile's extensions, httpd on
  the stack's own configs — the canary page returned
  "LAMP OK" (HTTP 200), all three compose healthchecks
  passed verbatim, and a database restart against the
  populated datadir came back healthy with the canary still
  green. The leg no sandbox could execute — a real
  `podman-compose up` of the patched file on pi3 — ran on
  2026-12-01 after the fixes landed: the command walked the
  `service_healthy` chain and returned, all three services
  reported Up and (healthy), the canary answered "LAMP OK"
  on the published port, and a `podman restart` of the db
  container against the populated datadir returned to
  healthy with the canary still green.

### Prerequisites

- **podman**: in the base Rocky repositories.
- **podman-compose**: in EPEL. It reimplements the Compose spec
  for Podman; the stacks are written against Docker Compose, so
  its fidelity is the main open question (see the watch items
  below).
- **podman-docker** (optional): a shim that provides the
  `docker` command name on top of Podman, useful because this
  repo's tooling calls `docker` (see the tooling caveat below).

### Run rootful

The stacks were written for rootful Docker. Run them rootful
under Podman as well. Rootless Podman is a fine tool, but it
networks differently (unprivileged ports, user-mode
networking), and these compose files were not written or
tested for that mode.

### SELinux and bind mounts (the main expected friction)

Rocky enforces SELinux. Most compose files here bind-mount
host files or directories into the containers (config files,
site content, scripts). Those mounts were written for
Debian-family Docker hosts, where nothing labels them, and
SELinux will deny the container access until the content is
relabeled.

- Append `:Z` to a bind mount to have its content relabeled
  privately for that container, or `:z` to share the label
  between containers. Which one is right depends on whether
  anything else needs the same content; when in doubt, prefer
  `:Z` on content only that stack uses.
- Named volumes need no action: Podman labels them
  automatically.

Stacks whose compose files bind-mount host paths, from a
survey of every `containers/*/docker-compose.yml` on
2026-10-31: backup_integrity, cockpit, cron_audit,
firewall_audit, gitea, gpu_llm, health_smart, lamp, llm,
monitoring, neo1-observability_docker, open_terminal,
optiplex_llm, pihole, telltale. Stacks that use only named volumes and
have no bind mounts to relabel: jenkins, ops_toolkit, scanner.

Some bind mounts are special cases worth a second look before
relabeling: cron_audit mounts the host's `/etc` and
`/var/spool/cron`, firewall_audit mounts `/etc/firewalld`,
and neo1-observability_docker mounts the host root filesystem
read-only. Relabeling shared system directories affects the
host, not just the container; these three need an explicit
decision during the shakedown rather than a mechanical `:Z`.

### Compose-fidelity watch items

podman-compose covers most of the Compose spec, but the
following features used in this repo are the ones to test
first, because they are historically the least uniformly
implemented. Each was an expectation to verify during the
shakedown; the ones exercised on 2026-12-01 are annotated
inline, and the rest remain expectations, not known failures:

- `depends_on` with `condition: service_healthy` (gpu_llm,
  lamp, llm, pihole) — failure mode verified 2026-12-01 (see
  Shakedown results); success path unverified at that writing
- healthchecks (cockpit, gitea, gpu_llm, jenkins, lamp, llm,
  monitoring, neo1-observability_docker, open_terminal,
  optiplex_llm, pihole, telltale)
- required-variable interpolation, `${VAR:?}` (gitea,
  gpu_llm, lamp, llm, monitoring, neo1-observability_docker,
  open_terminal, pihole, telltale) — verified 2026-12-01
- `build:` sections (backup_integrity, cron_audit,
  firewall_audit, health_smart, lamp,
  neo1-observability_docker, ops_toolkit, scanner) —
  verified for lamp 2026-12-01
- the Docker API socket: monitoring's Traefik service mounts
  `/var/run/docker.sock` and reads container state from it.
  Under Podman the equivalent is the Podman API socket, at a
  different path and with its own compatibility surface; that
  wiring is untested.

### Tooling caveat

This repo's lifecycle tooling (the stack controllers and the
teardown engine) invokes `docker compose`, and the teardown
engine parses `docker compose config` JSON output to build
its removal plan. Under the podman-docker shim the simple
verbs translate, but state reporting and the JSON render
under Podman are unverified. Until the shakedown proves
otherwise, treat controller status and verification output
on a Podman host as unreliable, and read the engine's plan
output carefully before confirming any teardown there.
