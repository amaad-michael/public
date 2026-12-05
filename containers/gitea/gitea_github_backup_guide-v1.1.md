# Gitea as the Home Backup of the GitHub Repos

Version: 1.1
Date: 2026-10-17
Scope: Michael's self-hosted Gitea (1.26.4) at home, used as a pull-mirror
backup of the GitHub repositories. Companion to the repo documentation:
`containers/gitea/README.md` (container stack) and
`scripts/provisioning/README.md` (bare-metal install) in the public repo.

## Table of Contents

- [The model](#the-model)
- [Access](#access)
- [Prerequisites](#prerequisites)
- [Step 1: GitHub token for the private repos (one time)](#step-1-github-token-for-the-private-repos-one-time)
- [Step 2: Create each mirror](#step-2-create-each-mirror)
- [Step 3: Set the sync interval](#step-3-set-the-sync-interval)
- [Step 4: Verify each mirror](#step-4-verify-each-mirror)
- [Using the backup (GitHub is gone or unreachable)](#using-the-backup-github-is-gone-or-unreachable)
- [Backing up Gitea itself](#backing-up-gitea-itself)
- [Troubleshooting](#troubleshooting)

## The model

GitHub stays the primary. Gitea holds read-only pull mirrors: each mirror
is created once from the GitHub repo, then Gitea re-fetches it on a timer,
so the full history (every branch, tag, and commit) survives a GitHub
outage, lockout, or deletion. Day-to-day work never happens in the
mirrors; nothing is ever pushed to them.

What the ongoing sync carries is git data only. The GitHub migration form
also offers one-time imports (wiki, issues, releases) at creation time;
those are a snapshot taken once, not a sync, and this guide does not rely
on them.

## Access

Use whichever form of the instance is running; the steps in Gitea are
identical.

| Form | Web UI | Git over SSH |
| --- | --- | --- |
| Bare metal (install_gitea.sh) | http://gitea-host:3000 | ssh://git@gitea-host:2222 |
| Container stack (containers/gitea) | http://gitea-host:3003 | ssh://git@gitea-host:2222 |

`gitea-host` is the LAN name or address of the box running Gitea.
Sign in as the admin user (`michael`).

## Prerequisites

1. The instance is up and passes its canary (create a test repo, clone it
   over SSH on port 2222, push a commit, see it in the UI). Both the
   stack README and the provisioning README carry the canary steps.
1. For public repos, nothing else. Public mirrors need no credentials.
1. For private repos, a GitHub personal access token first (next
   section).

## Step 1: GitHub token for the private repos (one time)

Do this only if private repos are being mirrored.

1. On GitHub: Settings, Developer settings, Personal access tokens,
   Fine-grained tokens, Generate new token.
1. Repository access: select only the private repos Gitea will mirror.
1. Permissions: Contents read-only. Metadata read-only is added
   automatically. Nothing else; the token never needs write access.
1. Generate it and store it in Proton Pass. Do not write it into any
   file in any repo. Gitea keeps the credential in its own database so
   it can keep syncing.
1. Pick the longest expiry offered and note the date in Proton Pass.
   When the token expires, the private mirrors stop syncing until the
   credential is replaced in each mirror's settings.

## Step 2: Create each mirror

Repeat once per repo. In the Gitea web UI:

1. Top right, the **+** (Create) menu, **New Migration**.
1. Choose **GitHub** as the service.
1. Repository URL: the full GitHub URL, for example
   `https://github.com/amaad-michael/public`.
1. Owner and name: migrate it under your own account (`michael`) and
   keep the repo's real name.
1. For a private repo, fill in the authentication fields with your
   GitHub username and the token from Step 1 as the password.
1. Check **This repository will be a mirror**.
1. Click **Migrate Repository**. The first sync runs as part of the
   migration; a finished mirror shows the GitHub history and carries a
   mirror notice on its home page.

The repos worth surviving, per the stack README:

| GitHub repo | Why | Suggested interval |
| --- | --- | --- |
| amaad-michael/public | The homelab repo; changes with nearly every PR | 1h |
| amaad-michael/michaeltatum.xyz | The resume site | 1h |
| harborsonar/hs_web | The HarborSonar site | 1h |
| Any private repo under either account | Same treatment | 8h default, or 1h if active |

## Step 3: Set the sync interval

The built-in default interval is 8h (app.ini `[mirror]`
`DEFAULT_INTERVAL`; the minimum any repo may use is 10m,
`MIN_INTERVAL`). Per repo:

1. Open the mirror, then **Settings**, **Repository**, the **Mirror
   Settings** section.
1. Set **Mirror Interval** to `1h` for the repos that change often.
1. Save. To sync immediately instead of waiting, click **Synchronize
   Now** in the same section.

## Step 4: Verify each mirror

A mirror is only a backup once its refs match GitHub's. From any
machine on the LAN:

```bash
cd ~
git ls-remote https://github.com/amaad-michael/public.git
git ls-remote ssh://git@gitea-host:2222/michael/public.git
```

The branch and tag lines, including `HEAD` and `refs/heads/main`, must
agree exactly between the two outputs. Repeat the pair for each mirrored
repo, swapping the owner and name. If a line differs, open the mirror's
Mirror Settings, click Synchronize Now, and compare again.

## Using the backup (GitHub is gone or unreachable)

The mirror is a complete clone, so recovery is clone and push:

1. Clone from Gitea: `git clone ssh://git@gitea-host:2222/michael/public.git`
   (or use `git clone --mirror` for a bare copy with every ref).
1. Work in the clone normally. It has every branch and tag GitHub had
   at the last sync.
1. When a new home exists (a fresh GitHub account, another host, or
   Gitea promoted to primary), add it as a remote and push. If Gitea
   becomes the primary, create fresh non-mirror repos there and push
   the clones into them; the mirrors themselves stay read-only.

## Backing up Gitea itself

The mirrors are only as safe as the instance holding them.

- Container stack: repositories and the SQLite database live in the
  `gitea_data` volume. A portable snapshot is
  `docker compose exec gitea gitea dump`, run from the stack folder,
  which writes a self-contained archive inside the container's data
  area; copy it out and keep it with the other backups.
- Bare metal: `gitea dump` stages into `/var/lib/gitea/dump/` (the SD
  variant's layout), and the tighten scripts keep that directory in
  place.
- Keep the dump on the same rotation as the rest of the home backups,
  not only on the Gitea host.

## Troubleshooting

- A mirror stopped updating: open its Mirror Settings. Gitea shows the
  last sync result there; an authentication failure on a private repo
  almost always means the GitHub token expired or was revoked. Replace
  the credential in the mirror's settings and click Synchronize Now.
- `Synchronize Now` seems to do nothing: syncs run in the background
  queue. Give it a minute, then re-run the Step 4 comparison.
- A repo created without the mirror checkbox is a one-time copy and
  will never update. Delete it and redo Step 2 with the box checked.
- Web UI loads but SSH clone fails: the built-in SSH server is on port
  2222 in both forms. Clone URLs must carry the port
  (`ssh://git@gitea-host:2222/...`); the default port 22 reaches the
  host's own sshd, not Gitea.

Sources: Gitea documentation, Mirror Repository
(docs.gitea.com/usage/repository/repo-mirror/) and Configuration Cheat
Sheet, `[mirror]` section (DEFAULT_INTERVAL 8h, MIN_INTERVAL 10m);
Michael's public repo, containers/gitea/README.md and
scripts/provisioning/README.md.
