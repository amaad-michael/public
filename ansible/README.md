# ansible

Ansible content for the homelab fleet: pi0 to pi4 plus neo1, in the
`hosts` inventory (groups `pi_all`, `pi_debian`, `pi_rhel`, `pi_dns`,
`pi_monitoring`, `pi_lamp`, plus the LLM host groups `llm_servers`,
`llm_debian`, `llm_fedora`; `ansible_user` is michael). `ansible.cfg`
points at that inventory by default. Collection requirements are in
`requirements.yml` (community.docker, community.general, ansible.posix):

```bash
ansible-galaxy collection install -r ansible/requirements.yml
```

Playbooks are grouped by job under `playbooks/`. Most groups have a README that is the usage guide for its playbooks (motd and workstation are the exceptions — see their entries below):

- [accounts](playbooks/accounts/README.md): credential cycling and
  account removal. The fleet password_cycle kit has its own guide at
  [password_cycle](playbooks/accounts/password_cycle/README.md).
- [audits](playbooks/audits/README.md): read-only fleet audits
  (the cron audit; the firewall audit lives under firewall/),
  assembled into timestamped reports on the controller.
- [backups](playbooks/backups/README.md): backup integrity —
  generates and verifies the same SHA-256 manifests as the bash tool.
- [cleanup](playbooks/cleanup/README.md): log cleanup, update
  disabling, and the uninstall playbooks (Jenkins, Pi-hole). These
  remove things; read the guide first.
- [cockpit](playbooks/cockpit/README.md): Cockpit install and the
  console firewall port (PCP deliberately not installed — see the
  group guide).
- [firewall](playbooks/firewall/README.md): the firewalld playbooks
  and which hosts each one targets.
- [gitea](playbooks/gitea/README.md): the primary-host Gitea install
  and tighten playbook, mirroring `scripts/provisioning/install_gitea.sh`
  and its tighten script (not the mirror container).
- [healthchecks](playbooks/healthchecks/README.md): the fleet health
  checks and the SMART harvest.
- [lamp](playbooks/lamp/README.md): the LAMP stack (Apache, PHP-FPM,
  MariaDB) on the Debian and RHEL families — the Ansible form of the
  two `scripts/provisioning/lamp_install_*.sh` installers.
- [jenkins](playbooks/jenkins/README.md): the Jenkins LTS install
  playbook, mirroring `scripts/provisioning/install_jenkins_rocky.sh`.
- [llm](playbooks/llm/README.md): the NanoPi inference fleet (server
  and load balancer), plus the two full deployment guides,
  [gpu_box_llm_setup-v2.3.md](playbooks/llm/gpu_box_llm_setup-v2.3.md)
  and [optiplex_llm-v2.4.md](playbooks/llm/optiplex_llm-v2.4.md).
- [maintenance](playbooks/maintenance/README.md): fleet upkeep
  and patching: installs, rollouts, and recurring maintenance that
  do not belong to a single service (today: the node_exporter fleet
  rollout), plus maintenance patching for the fleet, Nobara, and
  the Pi-hole hosts, driven by `scripts/run_maintenance.sh`.
- [monitoring](playbooks/monitoring/README.md): the deploy playbook
  for the Extended Observability Stack (formerly the standby
  monitoring stack) in `containers/monitoring/`
  (a wrapper around its compose project, not a re-implementation).
- [observability](playbooks/observability/README.md): the neo1
  observability stack (Prometheus, Alertmanager, blackbox_exporter,
  node_exporter, ntfy, on-demand Grafana) — the Ansible form of the
  native kit in `scripts/provisioning/neo1-observability_native/`.
- [ops_toolkit](playbooks/ops_toolkit/README.md): installs the Ops
  Toolkit's six job scripts, its configuration, and its systemd
  timer/service pairs onto a target host.
- [motd](playbooks/motd/): login banners (fastfetch on login), plus
  the hosts file and MOTD updater. Small enough to read directly;
  no group guide.
- [pihole](playbooks/pihole/README.md): Pi-hole + Unbound, attended
  and automated variants.
- [proxmox](playbooks/proxmox/README.md): Proxmox VE install,
  hardening, and template builds on a bare Debian host.
- [reboots](playbooks/reboots/README.md): simple and complex fleet
  reboot playbooks.
- [security](playbooks/security/README.md): the secure-server-init
  hardening baseline as a single playbook, plus the SSH access
  toolkit form.
- [vuln](playbooks/vuln/README.md): the scanner node setup and the
  Nmap scan playbook.
- [workstation](playbooks/workstation/): the Nobara first-boot
  setup (`nobara_first_boot.yml`, the Ansible form of the bash
  first-boot script); its usage header is the guide. Recurring
  Nobara patching lives in the maintenance group
  (`maintenance_nobara.yml`).

---
Copyright (c) Michael Tatum.
