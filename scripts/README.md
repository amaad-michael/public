# scripts

Utility scripts for the homelab, grouped by job. Each folder's README is the usage guide for the scripts in that folder — except `backups/`, whose guide is the tool guide linked below.

- [backups](backups/backup_integrity_tool_guide-v1.1.md): SHA-256
  manifest integrity for backup directories
  (`backup_integrity_tool-v1.sh`), plus
  `dev_server_backup_sanitized-v1.0.sh`, a sanitized nightly
  dev-server backup: one mysqldump per database and one tar per
  web root, gzip -9, with the database password read from the
  environment.
- [gaming](gaming/README.md): lsfg-vk installer, Lossless Scaling frame
  generation on Nobara Linux.
- [gpu_bench](gpu_bench/README.md): multi-backend GPU benchmark and
  stress harness (FurMark, OCCT, Superposition, GravityMark, glmark2,
  vkmark) with live amdgpu telemetry and an HTML dashboard generator.
- [git](git/README.md): new-box git configuration and a commit-and-push
  helper.
- [linux_admin_toolkit](linux_admin_toolkit/README.md): 27 everyday
  admin tasks, each as a local Bash script and a fleet Ansible
  playbook (task 27's playbook is the consolidated
  `ansible/playbooks/cockpit/cockpit_setup.yml`).
- [llm](llm/README.md): bare-metal LLM installers for the GPU box,
  the OptiPlex, and the NanoPi pool, a llama-ui container deploy, and
  the Open Terminal file service.
- [monitoring](monitoring/README.md): local and remote cron checkers,
  the monitoring-stack deploy wrapper, the SMART harvest for
  the fleet, the Extended Observability Stack controller, the
  journal-persistence audit, and the guest_health VM health kit.
- [network](network/README.md): firewall audit and host firewall
  setup, plus the nmap scan set (ad hoc, hourly, monthly, vuln).
- [ops_toolkit](ops_toolkit/README.md): six Bash jobs with systemd
  timers: system health, backup verification, log cleanup, certificate
  expiry, service uptime, temp cleanup.
- [pihole](pihole/README.md): Pi-hole + Unbound DNS test suite, log
  cleanup, and blocklist initialization.
- [provisioning](provisioning/README.md): Gitea, Jenkins, LAMP, and
  Proxmox installers, the Gitea post-setup tightening scripts, the
  LUKS Vault Guardian, and the neo1 observability kit (native
  systemd form).
- [teardown](teardown/stack_teardown-v1.0.sh): the two teardown
  engines: the generic compose engine, which reads a stack's removal
  plan from its own rendered compose config, and the manifest-driven
  native engine (manifests in `teardown/manifests/`).
- [security](security/README.md): the secure-server-init hardening
  family, SSH access tooling, and repo-public-check.
- [workstation](workstation/README.md): Nobara setup, the GPU box
  and OptiPlex update scripts, and the laptop role-prep pair.

Also at this level: `run_maintenance.sh`, the wrapper that
runs the maintenance playbooks (see
[ansible/README.md](../ansible/README.md)) and logs to
`scripts/logs/maintenance.log`; and `fleet_reboot.sh`, the bash
form of the reboot playbooks (see
[ansible/playbooks/reboots](../ansible/playbooks/reboots/README.md)),
which reboots the fleet one host at a time over SSH with the
playbooks' pre-check (default mode; `--simple` drops it),
  600-second return wait, and `whoami`
confirmation.
