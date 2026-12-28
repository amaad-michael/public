# gitea — self-hosted git server (cold-spare form)

A single-container Gitea: the cold-spare form of the native
deployment. The pull mirrors of the GitHub repos live on the native
instance; this container is kept proven and stopped, ready to start
if the primary host dies, and holds no mirrors. It is the container
form of `scripts/provisioning/install_gitea.sh` — same
version pin (1.26.4), same in-container ports (3000 web, 2222 built-in
SSH), same SQLite posture, hardened the same way (cap_drop ALL,
no-new-privileges, resource limits).

## 🛠️ Setup

1. Copy `gitea_env.example` to `.env`, generate the two secrets with
   the commands in that file, set `GITEA_DOMAIN` / `GITEA_ROOT_URL` to
   the host's LAN name, and `chmod 600 .env`. Compose refuses to start
   until both secrets are set.
1. Start the stack: `docker compose up -d`. The web installer is
   disabled by design (INSTALL_LOCK), so nothing is exposed
   half-configured.
1. Create the first admin (no registration, no web sign-up):

   `docker compose exec gitea gitea admin user create --username
   michael --password '<generated-password>' --email
   '<your-email>' --admin`

   Generate the password in Proton Pass (32 characters) and store it
   there.
1. Verify before trusting it: open the web UI on port 3003, check
   `/api/healthz`, then run the canary in the Verification section.

Gitea's own settings ship as `app.ini` in this folder, bind-mounted
into the container at `/data/gitea/conf/app.ini`. The mount is
writable on purpose: at startup the image writes the `.env` secrets
into that file, and Gitea saves its generated JWT secret there — a
read-only mount or a read-only rootfs stops the stack cold (the
image's s6 supervision also needs a writable `/etc/s6`). Both were
shipped defects until 2026-12-01, proven on pi1.

### Podman on Rocky (the pi-class hosts)

On the Rocky hosts `docker` is Podman's emulation shim and the
stacks run rootful (`sudo podman-compose up -d`); rootless Podman's
network sandbox cannot start containers there. Three host-side
adjustments, all proven on pi1 on 2026-12-01:

- Pull the image fully qualified (`docker.io/gitea/gitea:1.26.4`) —
  Rocky's unqualified search order tries the Red Hat registry first
  and fails.
- The `app.ini` bind needs the SELinux label and the container's
  ownership: the shipped compose already mounts it with `:Z`;
  on the host, `chown 1000:1000 app.ini` (the container's git
  user is uid 1000; the host user usually is not).
- The shipped compose carries no memory limit: on hosts booted
  with `cgroup_disable=memory` (the Pi fleet) the runtime refuses
  any memory setting at all, so the limit was removed from the
  repo copy entirely (the CPU limit stays).

## Mirrors

Not on this instance, by decision (2026-12-01): the pull mirrors
live on the native deployment, and this container is the cold
spare. The stack is capable of holding mirrors — if you deploy a
copy as a mirror host, the steps are these.

In the web UI: **+ → New Migration**, paste a GitHub repo URL, and
check **This repository will be a mirror**. Do this for each repo under
github.com/amaad-michael and github.com/harborsonar worth surviving
(public, michaeltatum.xyz, hs_web, and the private ones). For private
repos, authenticate with a GitHub personal access token scoped
read-only to those repos; keep the token in Proton Pass, not in any
file here. Set the mirror sync interval to 1 hour on the repos that
change often; the default is fine for the rest. Mirrors are read-only
copies — day-to-day work still happens on GitHub.

## ✅ Verification (canary)

Mirror the tighten scripts' canary discipline:

1. Create an empty repo in the UI.
1. Add your SSH key under your account settings.
1. Clone it over the built-in SSH server:
   `git clone ssh://git@<host>:2222/michael/<repo>.git`
1. Commit, push, and confirm the commit appears in the UI.

If all four steps pass under the hardened profile, the stack is ready
to serve as the cold spare.

## 💾 Backups

Everything lives in the `gitea_data` volume (repositories, SQLite
database, avatars). For a portable snapshot:
`docker compose exec gitea gitea dump` writes a self-contained archive
inside the container's data area; copy it out and keep it with the
other backups.

## Guides

- `gitea_github_backup_guide-v1.1.md` — Backing Gitea up to GitHub.
