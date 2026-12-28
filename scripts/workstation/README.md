# scripts/workstation

First-boot setup and recurring update scripts for the two workstation
hosts: the Nobara GPU box and the Linux Mint OptiPlex, plus a
role-prep checklist and setup script for a personal Linux laptop.
The Ansible patching counterpart for Nobara lives in
`ansible/playbooks/maintenance/maintenance_nobara.yml`.

## The single new-box workflow

`new_box_prep-v1.5.sh` is the entry point for prepping any new
box or server. It sequences the repo's existing prep scripts
(newest version of each wins); its own steps are the Proton
VPN install and the desktop-environment install:

- `new_box_prep-v1.5.sh laptop [--guided] [--work|--personal] [--desktop=<list>] [--with-gpu] [--dry-run]`:
  git setup, ssh setup, the Proton VPN step, then the laptop
  role prep, then the desktop step. The Proton step installs the Proton VPN app from
  Proton's own repo on the Fedora and Debian families (the
  release package's checksum verified on the Debian side) and
  records the manual WireGuard/OpenVPN route on the RHEL
  family, where Proton publishes no app; signing in stays
  manual. The desktop step installs the operator's chosen
  desktop environments (MATE, Cinnamon, Xfce, Openbox, LXDE)
  as a multi-select: any one, several, all, or none, chosen
  with `--desktop=` or asked on the terminal (a checkbox
  panel in pure bash and ANSI where the terminal can draw
  one, a plain prompt where it cannot). It installs only and
  changes no display manager or default session, so the
  desktop is picked at the login screen's session picker.
  Fedora and Debian/Ubuntu carry all five desktops; the RHEL
  family's configured repos carry none of the five today, so
  there each chosen desktop is reported as a manual item and
  the rest of the selection proceeds. A laptop run
  carries a work or personal designation (`--work` or
  `--personal`, or the runner asks on the terminal), and the
  role prep runs only on a work box; a scripted run must pass
  the flags, because an undesignated or desktop-less run
  stops and runs nothing. With `--guided`, the choices the
  flags leave open are asked as panels on the desktop
  panel's own machinery (the designation, then the desktop
  choice through the desktop panel itself), ending on a
  summary screen that lists every choice and the steps
  that will run, with Run and Cancel; the bare form
  `--guided` with no form named makes the form itself the
  first panel, and cancelling at any panel runs nothing.
  A fully flagged guided run shows only the summary, and
  with no terminal that can draw, guided stops and runs
  nothing unless the flags already determine every choice.
  `--with-gpu`
  appends the GPU tuning step, which skips cleanly on boxes
  without a discrete AMD GPU.
- `new_box_prep-v1.5.sh server [--guided] [--dry-run]` (as root on the
  target): the conservative secure-server-init, then git setup
  for the michael user, then it prints the controller-side
  follow-ons (the fleet password cycle, the node_exporter
  rollout, the first lynis audit).

Every step stays runnable on its own; the runner is only the
order.

## 🛠️ New Nobara setup

One script for the first-boot job: `new_nobara_setup-v1.2.sh`, run
as root on a fresh Nobara install. It:

- Finds the discrete AMD GPU (amdgpu driver, device class 0x030000,
  so the iGPU is skipped) and locks it to high performance by writing
  `high` to its `power_dpm_force_performance_level`. It exits with
  an error if no discrete AMD GPU is found.
- Installs the Cinnamon desktop group and downloads a placeholder
  wallpaper to `/usr/share/backgrounds/nobara-cinnamon`.

The GPU lock is a runtime sysfs setting and does not persist across
a reboot. Revert it by writing `auto` to the same file; the script
prints the exact path.

A single linear, interactive run: GPU tuning first, then a press
Enter prompt, then the desktop part. It updates with `nobara-sync
cli`, falling back to `dnf update -y` if nobara-sync is missing. The
wallpaper downloads at 3840x2160, and a failed download only warns.
It ends with post-setup instructions: log out, pick Cinnamon from
the gear menu on the login screen, then set themes and wallpaper.

For GPU tuning alone, without the setup:

```bash
sudo ./new_nobara_setup-v1.2.sh gpu-high
```

(v1.2: in gpu-high mode a missing discrete GPU is a skip with
exit 0, not an error, so the new-box workflow can offer this
step on every box. A full run still stops without one.)

(The retired `new_nobara_setup_alt-v1.1.sh` variant, whose
`gpu-high` subcommand was folded into the script above, is in
`deprecated/`.)

## Laptop role prep

A checklist and its companion setup script for a personal Linux
laptop that has to walk into a server
environment ready. The checklist is the specification; the script
produces every CLI-able part of it and prints the rest as a manual
list.

### linux_laptop_role_prep_checklist-v2.5.md

The checklist itself: base system, separation of personal and work
lives, the security core, the Linux administrator kit,
the developer environment, communications, the
carry kit, a dry run before day one, and ongoing hygiene. Full-disk
encryption, per-role accounts, SSH keys, and git identities, and a
tested bare-metal restore are the load-bearing items. The setup
script is embedded in section 10, byte-identical to the standalone
file below. Version 2.3 adds the desktop-environment line in
section 1 for the new-box workflow's desktop step (runner
v1.4); version 2.4 adds the guided-launch line in section 1
for the runner's `--guided` option (runner v1.5); version 2.5
removes the coding instructor kit and the role itself, and
renumbers the sections after it.

### laptop_role_prep_setup-v2.1.sh

Run as root (`sudo ./laptop_role_prep_setup-v2.1.sh`). It creates
the per-role user accounts, installs the admin tooling, wires the per-role SSH and git separation, sets the screen
lock, the host firewall, and persistent journaling, adds the fleet /etc/hosts entries, the cluster MOTD, and the fastfetch login setup, and prints whatever still needs hands,
hardware, or a sign-in as a manual list. The toolchain installs on
both package families (apt and dnf) and includes the two vendor
apps from the checklist: Proton Pass (no repository; the newest
Stable release is taken from Proton's version feed and installed
only after its SHA512 checksum verifies) and TickTick (the official
download endpoint, with an `rpm --replacefiles` fallback for the
Proton Pass / TickTick build-id collision on the RPM side). Proton
VPN is not one of them anymore: the new-box workflow's Proton step
installs it on every workstation before the role prep runs.
Docker
on the Debian family, Podman on the RHEL family. Tested on Ubuntu
24.04 and Rocky 10: both distro branches passed two consecutive
live runs during the script's 2026-10-18 build, the second run
converging. Version 1.3 also installs the GitHub CLI (a per-distro
package install, with GitHub's own package repo as the RHEL-family
fallback) and leaves `gh auth login` on the manual list, since
sign-in is never scripted. Version 1.4 fixes the distro detection
the first real-metal laptop run exposed: an exact RHEL-family ID
decides first (Rocky declares fedora in ID_LIKE), and a derivative
under its own ID is judged by its declared lineage, so Nobara is
Fedora-family rather than RHEL-family. Account creation and the
group-membership adds now check their results and warn on failure
instead of reporting success unconditionally.
Version 1.5 also writes the cluster MOTD alongside the hosts
entries: the motd playbook's static /etc/motd (banner plus the
fleet subnet block), with the playbook's backup of any
pre-existing /etc/motd and a checked write that warns on failure
instead of claiming success.
Version 1.6 corrects the distro detection again, on the travel
laptop's real /etc/os-release: Nobara's ID_LIKE is "rhel centos
fedora", byte-identical to Rocky 10's, so the ID_LIKE lineage
fallback version 1.4 added still read Nobara as RHEL-family.
ID_LIKE declares ancestry, not package lineage, and cannot
separate the families (RHEL itself ships ID_LIKE="fedora"); the
exact ID now decides alone, against the closed RHEL set (rhel,
rocky, almalinux, centos).
Version 1.7 fixes the sequencing of the work account's group
adds: the docker and libvirt adds sat in their install sections,
hundreds of lines before the account is created, so a fresh
machine's first run failed both and only a re-run converged.
They now run immediately after the accounts are created, next to
the sudo-group add, under their original gates, and a failure is
reported as the real failure it is. The repository-clone warning
no longer guesses at a cause; it states the failure and lists
the usual causes instead.
Version 1.8 makes the terminal greeting the default config: the
cluster MOTD prints above fastfetch in the first terminal of a
session, via /etc/profile.d/00-motd.sh ahead of fastfetch.sh for
login shells and the same guarded block in /etc/bashrc for
non-login terminals, once per session. The matching checklist
is version 2.0.
Version 1.9 retires the script's own Proton VPN install: the
new-box workflow's Proton step (new-box-prep v1.3) now installs
Proton VPN on every workstation ahead of the role prep, so the
pins live in one place and personal boxes get it too. A
standalone run of this script no longer installs Proton VPN.
The matching checklist is version 2.1.
Version 2.0 aligns the sudo report with the standing design:
your users are NOPASSWD by design, so a NOPASSWD entry in
sudoers is reported as the intended configuration instead of a
warning, and its absence is reported as a plain fact. It also
completes the desktop application set from the software list on
both families (Firefox, Tilix, htop, GtkHash, PyChess,
FileZilla, the Transmission GTK client, Remmina, rkhunter,
Lynis, Cockpit, and luckyBackup; the RHEL family gets manual
items for gtkhash, pychess, and luckyBackup, which it does not
package, and for remmina, which EPEL 10 packages but cannot
install today because its libappindicator-gtk3 dependency
requires libdbusmenu libraries no RHEL-family repo provides,
and Brave and LibreFox are manual items on every
family because neither is in the distro repos and this script
adds no vendor repos), and it enables the Cockpit socket where
Cockpit is installed. The matching checklist is version 2.2.

### role_prep_preflight.snippet.sh

An optional pre-flight settings review for the setup script
above: a sourceable snippet (not a standalone script) defining
one function, `role_prep_preflight`, which shows the
Configuration block's nine settings (the two user names, the
four git identity values, the INSTALL_VIRT and GRANT_SUDO_WORK
toggles, and the public repo URL) on a terminal panel and lets
the operator edit or toggle them before the run starts, writing
the reviewed values back into the same variables the script
reads. It changes nothing by itself and the setup script never
calls it: the maintainer sources this file from the setup
script, or pastes the marked block into a copy of it, after the
Configuration block, and calls the function there. The
snippet's header carries the exact embed instructions and the
return contract (0 proceeds; 1 is a cancel with the settings
restored; 130 is an interrupt, also restored, and the calling
shell is never killed). With no terminal the function returns
at once and the run proceeds with the settings as configured.

## update_gpu_box.sh

Recurring update pass for the Nobara GPU box. Run as root: it writes
`/var/log/gpu-box-update.log` and drives dnf, systemctl, and Docker.

1. OS update with `nobara-sync --no-reboot -y`. On a
   dependency-conflict exit it falls back to
   `dnf distro-sync --refresh`; other failures abort the run.
1. Repository key packages (`nobara-repos`, `nobara-gpg-keys`,
   `fedora-repos`).
1. Ollama reinstall from the version-pinned release tarballs
   (`OLLAMA_VERSION`), verified against the release's published
   `sha256sum.txt` before extraction — the official installer script
   is no longer executed — reproducing the installer's user, groups,
   and systemd unit, then an Ollama service restart.
1. Image pulls: SearXNG `:latest` and Open WebUI `v0.5.20`.
1. Recreation of the SearXNG and Open WebUI containers.
1. Pulls of the five models.
1. Port and API verification.

Set `DRY_RUN=true` to log every action without executing it. The
script requires the GPU box setup to have run first; it aborts if
`/etc/searxng` does not exist. One divergence to know about: the
recreated containers use this script's older conventions (host
networking for SearXNG, the `RAG_WEB_SEARCH_*` environment names for
Open WebUI), while `scripts/llm/gpu_box_llm_setup-v1.9.sh` now uses
bridge networking with a loopback publish for SearXNG and the
`ENABLE_WEB_SEARCH` / `WEB_SEARCH_*` names.

## update_optiplex.sh

Recurring update pass for the OptiPlex, in the older home-directory
layout. Run as root (log: `/var/log/optiplex-update.log`).

1. `apt-get update` and `apt-get upgrade`.
1. A clean rebuild of the llama.cpp checkout at `~/projects/llama.cpp`
   (under the invoking user's home; `PROJECTS_DIR` and `MODELS_DIR`
   override the roots): pull, delete the build directory, rebuild,
   restart the `llama-server` service, and wait for it to be active.
1. Model status. The model (a Meta-Llama-3.1-8B GGUF in `~/models`)
   is not updated by the script; it prints that a model change is a
   manual step.
1. Port 8080 and chat API verification.

`DRY_RUN=true` logs the actions without executing them. Note the
scope limit: this script's paths and build flags match the older
home-directory setup, not `scripts/llm/optiplex_llm_setup-v2.1.sh`,
which installs to `/opt/llama.cpp` and builds with `GGML_NATIVE`.
Use this updater only on a host set up the home-directory way.

## fedora_desktop_swap-v1.3.sh

A desktop environment replacement tool for Fedora-family systems
(Fedora, Nobara). It detects every desktop environment and
standalone window manager in its 15-entry registry, and, in a
single run from a TTY, installs a protected desktop and LightDM,
removing nothing by default (removal of unprotected desktops is
opt-in, via `--remove-unprotected`, alias `--purge-unprotected`); a
graphical-session gate stops it from running inside
the session it would remove. Five desktops are protected and never
removed: MATE, Xfce, Cinnamon, LXDE, and Openbox. It takes no
scripted snapshots; read the script's header before a real run.

## find_ebooks_by_topic-v1.0.sh

A Humble Bundle library harvester. It searches the ebook files in
`~/Downloads/HumbleBundle` (PDF, EPUB, MOBI, and AZW3) by filename
for topics given as arguments (several per run, quoted phrases
allowed) or at an interactive prompt, and copies the distinct
matches into one folder per topic on the Desktop,
`~/Desktop/<Topic>-Books`, with all spaces hyphenated. The same
file appearing in several bundles is copied once (same name and
size counts as the same book); a different book with the same
filename is kept under a `-2` suffix. Originals are never touched,
re-runs are idempotent, and `--plan` previews a run without
copying.

## Nobara project guidance for new-box setups

What the Nobara project's own new-user guide prescribes, recorded
here because the scripts above automate parts of it
(`https://wiki.nobaraproject.org/en/new-user-guide-general-guidelines`):

- Install media: Ventoy or Fedora Media Writer; BalenaEtcher is
  not recommended. Secure Boot is supported: enroll both MOK keys
  from the ANACONDA volume (`1_ENROLL_NOBARA_EAC_KEY.der`, then
  `2_ENROLL_NOBARA_SECUREBOOT_KEY.der`) on first boot. Key
  enrollment from USB only works when the stick was written by
  Fedora Media Writer or Rufus in DD mode, not Ventoy.
- Nobara requires separate `/boot` and `/boot/efi` partitions:
  GRUB cannot access btrfs subvolumes, so `/boot` cannot nest
  inside the btrfs root.
- First steps run through the Welcome app: the Nobara System
  Updater first, answering YES to the media codec prompt
  (H264/H265/x264/x265 and ffmpeg support), then the Driver
  Manager. The updater's CLI form is `nobara-sync`;
  `nobara-sync --all` also updates flatpaks, which the GUI
  updater does not touch.
- Updates are meant to go through the updater rather than plain
  dnf: the updater applies package version quirks and
  corrections, media codec checks, and detailed logging that dnf
  does not. One divergence to know about:
  `maintenance_nobara.yml` runs a full dnf upgrade and
  autoremove after its nobara-sync pass, which is the pattern
  the guide steers away from. The fix is built (the
  nobara-dnf-alignment package removes that dnf pass, and
  the bare dnf upgrade in the laptop role-prep script with
  it); until that package lands, this note describes the
  tree as shipped.
- Software beyond the base system goes in as Flatpaks, installed
  under User only; installing under both System and User scopes
  duplicates the flatpak runtimes. The maintenance playbook
  updates both scopes where they exist. Blender, Kdenlive, and
  OBS Studio are the exceptions: install those natively for
  ROCm/CUDA and VAAPI/NVENC support. Discord Canary (flatpak)
  is the build with screen capture.
- COPR repositories are strongly discouraged: their packages
  strand across Fedora version upgrades and block the update.
  Terra repositories are enabled by default and considered safe.
- Driver Manager notes: Nvidia Pascal (10-series) and older are
  not supported by the current Nvidia driver. ASUS hardware
  gets an `asusctl` option (fan control, ROG center). For AMD,
  `rocm-meta` and `mesa-vulkan-drivers-git` are optional, not
  required. The Xbox wireless dongle needs the `xone` driver.

## Ansible counterpart

`ansible/playbooks/workstation/nobara_first_boot.yml` is the
Ansible form of the first-boot setup above
(`new_nobara_setup-v1.2.sh`): the same discrete-AMD-GPU detection
and high-performance lock, the nobara-sync update with the dnf
fallback, the Cinnamon desktop group install, and the placeholder
wallpaper. Its usage header is the guide.

`ansible/playbooks/maintenance/maintenance_nobara.yml` patches Nobara
desktops through Ansible instead of by hand (target group `nobara`,
`become: true`):

```bash
ansible-playbook -i inventory.ini maintenance_nobara.yml
ansible-playbook -i inventory.ini maintenance_nobara.yml --tags flatpak
```

It runs `nobara-sync --no-reboot`, a full dnf upgrade and
autoremove, system and per-user Flatpak updates, and a snap refresh.
Firmware is check-only: it prints a notification if updates are
available rather than applying them. It never reboots; if the
running kernel differs from the installed one it prints a
reboot-required notice. Tags (`nobara_sync`, `dnf`, `flatpak`,
`snap`, `firmware`, `reboot_check`) run individual parts. Each run
logs to `/var/log/ansible-patch/nobara_patch_<date>.log` on the
target.

On hosts where the GPU box setup has run (`/etc/searxng` exists),
the playbook also performs the LLM-stack refresh from
`update_gpu_box.sh` steps 3-7, in the same order and with the same
safeguards (tag `llm`): the Ollama reinstall from the
version-pinned release tarballs (verified against the release's
`sha256sum.txt`; here the `ollama_version` variable), the
SearXNG `:latest` and Open
WebUI `v0.5.20` image pulls, recreation of both containers with the
updater's exact volume, environment, and capability sets, pulls of
the five models (a failed model warns and never aborts the run),
and port/API verification (warnings only). One deliberate
difference: the bash updater aborts when `/etc/searxng` is missing,
while the playbook skips the refresh on such hosts, because it
serves the whole `nobara` group; set `llm_refresh_enabled=false`
to skip it explicitly. Container removal is existence-based (the
updater removes only running containers, so a stopped container
would make its `docker run` fail; the playbook removes a stopped
container too and proceeds).

## Btrfs scrub setup

`btrfs-scrub-setup-v1.0.sh` sets up a monthly Btrfs scrub timer for
every Btrfs filesystem on the host, one scrub per filesystem
(subvolume mounts sharing a device are deduplicated). Where the
distribution ships `btrfs-scrub@.timer` (Fedora/Nobara do) it
enables that unit per filesystem, with an optional `--day N`
drop-in to stagger hosts; where it does not, the script installs
its own fallback service/timer pair. `--dry-run` prints every
change without making one, `--status` reports each filesystem's
scrub state, and re-running is idempotent.
