# MOTD playbooks

Two playbooks that own what a Pi fleet host shows at login: the
message of the day itself, and the fastfetch summary under it.
Both target the `pi_all` group and run with privilege escalation.

```bash
ansible-playbook -i inventory.ini update_hosts_and_motd.yml
ansible-playbook -i inventory.ini fastfetch_motd.yml
```

## update_hosts_and_motd.yml

Writes `/etc/hosts` and `/etc/motd` on every `pi_all` host:

- Backs both files up first, to `/etc/hosts.backup` and
  `/etc/motd.backup` on the target.
- Writes the cluster `/etc/hosts`: the localhost and IPv6
  boilerplate plus the fleet block (pi0 to pi4 and neo1 at
  192.168.0.100 to 192.168.0.105).
- Writes the banner `/etc/motd` naming the same hosts and
  addresses.
- Validates by printing each file back when it changed.

The hosts content is fixed in the playbook; a fleet address
change is an edit here, not a variable.

## fastfetch_motd.yml

Makes fastfetch the login summary on every `pi_all` host:

- Installs the `fastfetch` package.
- Writes `/etc/profile.d/fastfetch.sh`, which runs fastfetch
  for interactive login shells.
- Removes the legacy `/etc/profile.d/nfetch.sh` if present.
- Writes `/etc/profile.d/00-motd.sh`, which prints `/etc/motd`
  above fastfetch once per session, for local interactive
  shells only (not SSH sessions).
- Appends the same once-per-session greeting block to
  `/etc/bashrc` for non-login terminals, guarded by a grep
  check so re-runs do not duplicate it.
