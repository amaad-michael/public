# TelltaleDNS

A single-container DNS resolver that can replace the Pi-hole + Unbound
pair: filtering, local records, recursive resolution, and DNSSEC
validation in one process, with a query log that names the list and
rule behind every block. It is not deployed anywhere yet. The trial
runs in stages (bench, Mode B, Mode A, then the fleet), and each stage
has its own gate; see the testing path before touching a live host.

## 📦 Contents

- [📦 Files](#-files)
- [The two modes](#the-two-modes)
- [⚙️ The .env file (required)](#-the-env-file-required)
- [🌐 Networking and ports](#-networking-and-ports)
- [Volumes and persistence](#volumes-and-persistence)
- [DNSSEC](#dnssec)
- [First start](#first-start)
- [✅ Verify](#-verify)
- [🔄 Upgrade and rollback](#-upgrade-and-rollback)
- [🔒 Hardening posture](#-hardening-posture)

## 📦 Files

- `docker-compose.yml`: the single service, host networking, and one
  named volume.
- `telltale.toml`: the Mode A config (the shipped default),
  bind-mounted read-only into the container at
  `/etc/telltale/telltale.toml`.
- `telltale-modeb.toml`: the Mode B config. Same file except for the
  upstream and the DNSSEC mode; see its header.
- `telltale_env.example`: template for the host-side `.env` (the one
  image pin).

## The two modes

- **Mode A** (`telltale.toml`): full replacement. TelltaleDNS recurses
  from the root servers itself (`recursive://`, QNAME minimisation on)
  and validates DNSSEC in this container. No second container sits
  behind it.
- **Mode B** (`telltale-modeb.toml`): the trial shape. TelltaleDNS is
  the LAN-facing layer and the Pi-hole stack's Unbound container stays
  as its upstream at `172.20.0.3:5335`; validation stays in Unbound.
  The Pi-hole container itself is stopped (TelltaleDNS takes port 53),
  but that stack's compose file and volumes are untouched.

To run Mode B, copy the alternate config over the mounted one on the
host and recreate the container:

```bash
cp telltale-modeb.toml telltale.toml
docker compose up -d
```

Mode A is the same swap in reverse. Validate any config edit before
deploying it; unknown keys are errors, not warnings:

```bash
docker compose run --rm telltale config check /etc/telltale/telltale.toml
```

## ⚙️ The .env file (required)

Compose refuses to start until the one value is set in a `.env` file
beside the compose file. The image reference carries a fail-closed
guard (`${TELLTALE_TAG:?...}`), so there is no `:latest` fallback on
the DNS plane.

```bash
cp telltale_env.example .env
chmod 600 .env
```

- `TELLTALE_TAG`: pinned tag for `ghcr.io/paimonsoror/telltale`. The
  image is GHCR-only; check the current release at
  <https://github.com/paimonsoror/telltaledns/releases> (0.9.0 was
  current when this stack was written).

The `.env` is covered by the repo `.gitignore`. Never commit it.

## 🌐 Networking and ports

The service uses host networking; there is no `ports:` block and no
bridge network. Host networking is the project's documented
requirement for real client IP/MAC attribution: behind a bridge, every
query appears to come from the gateway, and per-device statistics and
rules stop working.

| Listener | Port | Notes |
| --- | --- | --- |
| DNS | 53/udp, 53/tcp | The LAN-facing service |
| Web UI and API | 8053/tcp | Also serves the healthcheck's readiness probe |
| Metrics | 9153/tcp | Prometheus metrics, plus `/healthz` and `/readyz` |

Because the container owns the host's port 53, nothing else may hold
it: check for a systemd-resolved stub listener before the first start
(`sudo ss -Hultpn 'sport = :53'` should print nothing).

In Mode B the upstream is reachable as-is: the host routes to the
Pi-hole stack's bridge network, and Unbound's 5335 is its listen port
inside its own container, not a host publish. Do not publish Unbound
on the host to make this work.

## Volumes and persistence

- `telltale_data` at `/var/lib/telltale`: the only writable path in
  the container. It holds the compiled blocklist snapshots, the query
  log, `state.db` (users and sessions), and watchdog dumps.
- `./telltale.toml` is bind-mounted read-only; the config itself is
  committed and reviewed like the rest of this repo.

Query-log retention is set deliberately in the config: 7 days and a
2 GiB cap, whichever comes first. The log writes continuously; on an
SD-card host that bound is what keeps the volume from filling the
card.

## DNSSEC

Validation happens once, at the recursive layer, exactly as in the
Pi-hole stack. In Mode A that layer is this container, so
`telltale.toml` sets `[dnssec] mode = "validate"` explicitly; the
project default is `off`, and leaving it unset would silently drop
the validation Unbound provides today. Bogus answers get SERVFAIL
(EDE 6), as the fleet's dnssec-failed.org probe expects. In Mode B
validation stays in Unbound and the config sets `mode = "off"`, for
the same reason the Pi-hole stack sets `FTLCONF_dns_dnssec=false` on
its front layer: double validation causes spurious SERVFAILs.

One caution from the project's own docs: in validate mode a cold
start can serve briefly before validation is fully armed. The verify
battery below is therefore run again after a restart, not only on
first start.

## First start

The first start prints a one-time setup token in the container log;
use it to create the first admin account in the web UI on port 8053.
If the token is missed, mint another:

```bash
docker compose exec telltale telltale auth setup-token
```

Blocklists: the shipped config carries one list (HaGeZi Pro). The
fleet's actual Pi-hole lists are imported during the trial's bench
stage with the project's importer, not by hand:

```bash
docker compose exec telltale telltale import pihole
```

## ✅ Verify

The container healthcheck runs the binary's own probe,
`telltale health --url http://127.0.0.1:8053/readyz`. The image is
FROM scratch — one static binary, no shell and no dig — so a dig-based
check cannot run inside it; run the battery from the host instead:

```bash
dig @127.0.0.1 pi.hole
dig @127.0.0.1 example.com
dig @127.0.0.1 dnssec-failed.org
```

Expected: `pi.hole` answers with the configured local record,
`example.com` returns NOERROR, and in Mode A `dnssec-failed.org`
returns SERVFAIL. Run the whole battery again after a container
restart (see the cold-start caution under DNSSEC). To see why a name
was blocked, ask the resolver; the answer names the list and the rule:

```bash
docker compose exec telltale telltale explain ads.example.com
```

## 🔄 Upgrade and rollback

Upgrade by editing `TELLTALE_TAG` in `.env` to the new release tag,
then `docker compose pull` and `docker compose up -d`. Rollback is
the same operation in reverse. State persists in the named volume
either way.

Rollback to the Pi-hole pair is a stack swap, not a restore: stop
this stack and start the Pi-hole stack again. Its compose file,
config, and `pihole_etc` volume were never modified by either mode.

## 🧳 Also: a travel DNS stack

Even if this stack never replaces the fleet's Pi-hole pairs, the
same folder earns its keep on the travel laptop. It is one small
container (the project's own figures: a ~13 MiB image, ~14 MiB of
RAM idle), so the machine's blocklists, local records, and
explanation log travel with it, and DNS on the road is your own
rather than whatever the local network hands out.

On untrusted networks (hotel, airport, conference), prefer an
encrypted upstream over local recursion: plain port 53 is commonly
intercepted there, and recursing from such a network exposes every
query to it. A travel variant of the Mode B config, pointed at a
trusted DoT/DoH upstream instead of the home Unbound, is the right
shape for that. One wrinkle: captive portals. A self-contained
resolver can fight the portal sign-in page, so pause the stack
until the portal lets the machine through, then start it.

## 🔒 Hardening posture

The container runs with `cap_drop: ALL`, `no-new-privileges: true`,
and a read-only root filesystem; the only added capability is
`NET_BIND_SERVICE`, and the only writable path is the state volume.
It runs as root (`0:0`) because the runtime does not pass added
capabilities to non-root users, so the image's unprivileged user
cannot bind port 53; the compose file documents the alternative
(unprivileged user plus a host sysctl) and its volume-ownership
consequence. Resource limits are 0.5 CPU and 256M; the memory figure
follows the project's sizing guidance, which advises at least 256 MiB
once list sets pass about a million names, because compiling a list
snapshot peaks well above steady state. On hosts booted with
`cgroup_disable=memory`, Docker Compose discards the memory limit
with a warning (observed on the Pi-hole rollout); the stack still
runs.

The project's watchdog restarts the listener if the node stops
answering and leaves a dump under `/var/lib/telltale/watchdog`; a
restart in the logs with a fresh dump beside it is that mechanism
working, not a crash to chase first.
