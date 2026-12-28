# Workstation playbooks

One playbook: the first-boot setup of a fresh Nobara
workstation, in Ansible form.

```bash
ansible-playbook -i inventory.ini nobara_first_boot.yml
```

## nobara_first_boot.yml

The Ansible form of the bash first-boot script
(`scripts/workstation/new_nobara_setup-v1.2.sh`), reproduced
step for step. It targets the `nobara` host group and runs
with privilege escalation. This is the first-boot job, not
recurring patching (patching lives in
`ansible/playbooks/maintenance/maintenance_nobara.yml`).

The play:

- Part 1 (`gpu` tag): finds the discrete AMD GPU (amdgpu
  driver, AMD vendor, display-class device, so the iGPU is
  skipped) and locks it to high performance by writing `high`
  to its `power_dpm_force_performance_level`, then reads it
  back. The lock is a runtime sysfs setting and does not
  persist across a reboot. The play fails when no discrete
  AMD GPU is found, unless
  `nobara_first_boot_require_gpu` is set to false.
- Part 2 (`update` tag): syncs system packages with
  `nobara-sync` when available, falling back to a dnf update
  when it is missing. Skippable with
  `nobara_first_boot_system_update`.
- Part 2 (`cinnamon` tag): installs the `@cinnamon-desktop`
  group. Skippable with `nobara_first_boot_install_cinnamon`.
- Part 2 (`wallpaper` tag): downloads the placeholder
  wallpaper into `/usr/share/backgrounds/nobara-cinnamon` and
  verifies the file landed; a failed download only warns.
- Part 3 (`always` tag): prints the post-setup instructions
  (log out, pick Cinnamon at the login screen, set themes
  and wallpaper). They are manual steps in both forms.

The bash script's interactive press-Enter prompt has no
Ansible equivalent and none is faked: starting the playbook
run is the operator's confirmation.
