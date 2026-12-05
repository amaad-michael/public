# GPU Stress Test & Monitoring Guide

## PowerColor Hellhound RX 9060 XT 16GB — Spectral White Edition

This guide centralizes your automated testing toolkit and MangoHud configuration for validating the Hellhound after first boot. Everything here is built around a 45-minute FurMark run as the primary stress workload.

---

## Section 1: Automated Toolkit

### 1a. Bash Script — Quick Manual Launch

Forces the GPU into high-performance mode before test start, monitors thermals live, and restores automatic power management cleanly on exit.

> **When to use:** One-off manual runs directly from a terminal session.

```bash
#!/bin/bash
# GPU Performance Validator — RX 9060 XT
set -euo pipefail

CARD_PATH="/sys/class/drm/card0/device/power_dpm_force_performance_level"

cleanup() {
    echo ""
    echo "Restoring automatic power management..."
    echo "auto" | sudo tee "$CARD_PATH" > /dev/null
    echo "Done."
}
trap cleanup INT TERM EXIT

echo "==> Forcing GPU to high-performance mode..."
echo "high" | sudo tee "$CARD_PATH" > /dev/null

echo "==> Launching FurMark..."
furmark --fullscreen &

echo "==> Monitoring thermals (Ctrl+C to stop and restore power state)..."
watch -n 1 "sensors | grep -A 3 'amdgpu'"
```

**Key behaviors:**

- `trap` on `INT`, `TERM`, and `EXIT` ensures power state is always restored, even if the script crashes.
- `set -euo pipefail` prevents silent failures.
- FurMark is backgrounded so `watch` runs in the foreground for live output.

---

### 1b. Ansible Playbook — Idempotent Automation Version

Installs dependencies, locks in the MangoHud config, and primes the GPU — all in one idempotent run. Safe to re-run as many times as needed.

> **When to use:** Repeatable deployment across reinstalls or new machines in your home lab.

```yaml
---
- name: GPU Stress Test — Prep and Configure
  hosts: localhost
  become: true

  vars:
    mangohud_conf_path: "/home/{{ ansible_user_id }}/.config/MangoHud/MangoHud.conf"

  tasks:
    - name: Ensure required packages are installed
      dnf:
        name:
          - mangohud
          - lm_sensors
          - furmark
        state: present

    - name: Ensure MangoHud config directory exists
      file:
        path: "/home/{{ ansible_user_id }}/.config/MangoHud"
        state: directory
        owner: "{{ ansible_user_id }}"
        mode: "0755"

    - name: Deploy MangoHud config
      copy:
        dest: "{{ mangohud_conf_path }}"
        owner: "{{ ansible_user_id }}"
        mode: "0644"
        content: |
          vram
          gpu_temp
          gpu_junction_temp
          gpu_core_clock
          fps

    - name: Lock GPU into high-performance mode
      copy:
        content: "high"
        dest: /sys/class/drm/card0/device/power_dpm_force_performance_level

    - name: Ready — run the test
      debug:
        msg: >
          GPU is locked in high-performance mode.
          Run 'mangohud furmark --fullscreen' to begin your 45-minute test.
          Remember to restore power management after: echo 'auto' | sudo tee
          /sys/class/drm/card0/device/power_dpm_force_performance_level
```

> ⚠️ **Note:** The Ansible playbook does not restore `power_dpm_force_performance_level` to `auto` on its own. Run the restore command manually after the test, or use the bash script instead if you want automatic cleanup.

---

## Section 2: MangoHud Overlay

MangoHud renders a real-time GPU vitals overlay directly on top of your test workload — no alt-tabbing required.

**Launch command:**

```bash
mangohud furmark --fullscreen
```

**Hotkeys:**

| Hotkey | Action |
|---|---|
| `Right Shift + F12` | Toggle overlay on/off |
| `Right Shift + F2` | Start / stop CSV log of all metrics |

**What to watch on the Hellhound:**

| Metric | What you're checking |
|---|---|
| **VRAM** | Confirm the full 16 GB is accessible and being utilized |
| **GPU Core Temp** | Target: plateau under 75°C during sustained load |
| **Junction Temp (Hotspot)** | Should run 15–25°C above core temp — expected behavior |
| **Core Clock** | Verify sustained boost up to 3311 MHz without thermal throttling |
| **FPS** | Consistency check — drops signal throttling or instability |

> The junction (hotspot) sensor measures the hottest point on the die. A delta of 15–25°C above core temp is normal on RDNA 4. Concern starts if the gap widens significantly mid-test.

---

## Section 3: Success Criteria — 45-Minute Test

The Hellhound passes its burn-in if all three conditions are met by end of run:

1. **Thermal Saturation** — Temperatures plateau and hold steady. Core stays under ~75°C. No runaway climb after the initial ramp.
1. **Visual Stability** — Zero flickering, no black screen events, no artifacts ("fuzz") on the FurMark donut throughout the full 45 minutes.
1. **Acoustics** — The triple-fan array should be noticeably quieter than a dual-fan card at equivalent thermals. If it's loud, verify fans are ramping as expected and not stuck.

---

## Section 4: Post-Test Cleanup

Always restore automatic power management after the test:

```bash
echo "auto" | sudo tee /sys/class/drm/card0/device/power_dpm_force_performance_level
```

To pull MangoHud logs for later analysis (if you used `Right Shift + F2`):

```bash
ls ~/.local/share/MangoHud/
```

Logs are saved as `.csv` — easy to drop into a spreadsheet or compare runs side by side.

---

Hardware: PowerColor Hellhound Radeon RX 9060 XT 16GB GDDR6 · Target OS: Fedora (dnf) · Monitoring: MangoHud + lm-sensors
