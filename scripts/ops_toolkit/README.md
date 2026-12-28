# Ops Toolkit (Bash + systemd timers)

This toolkit provides ready-to-use Bash scripts and systemd timers for routine Linux administration tasks that lend themselves well to shell automation.

## 📦 Included jobs

- Weekly System Resource Health Check (`sys_health.sh`)
- Daily Backup Verification (weekly restore test) (`backup_verify.sh`)
- Monthly Log Rotation & Cleanup (`log_clean.sh`)
- Monthly SSL Certificate Expiry Review (`cert_expiry_audit.sh`)
- Weekly Service Uptime Review (`service_uptime.sh`)
- Weekly Temp & Junk File Cleanup (`tmp_clean.sh`)

## 🖥️ Launcher (optional)

`launcher.sh` is a menu front end for the six jobs above: on a terminal it opens an arrow-key panel over the job list, and off a terminal it prints the same list as a numbered text menu and reads the choice as a line. Choosing a job runs it in the foreground and the launcher exits with the job's exit status. The jobs locate `common.sh` and `/etc/ops/ops.conf` themselves, so the launcher works from any directory; none of the six jobs takes command-line arguments (all tuning is in `/etc/ops/ops.conf`), and any arguments given to the launcher are forwarded to the chosen job unchanged. The jobs themselves are unchanged.

## 📋 Requirements

- systemd (timers and services)
- Common utilities: `bash`, `awk`, `grep`, `sed`, `find`, `gzip`, `tar`, `logrotate`, `openssl`, `vmstat` (from `procps`), `timeout` (from GNU coreutils)
- Network access from the server to SSL endpoints for certificate checks

## 🛠️ Install (as root)

Run from this folder (scripts/ops_toolkit/):

```bash

# Copy scripts

install -d /usr/local/sbin
install -m 0755 *.sh /usr/local/sbin/

# Config and lists

install -d /etc/ops
[ -f /etc/ops/ops.conf ] || install -m 0644 ops.conf /etc/ops/ops.conf
[ -f /etc/ops/services.txt ] || install -m 0644 lists/services.txt /etc/ops/services.txt
[ -f /etc/ops/ssl_endpoints.txt ] || install -m 0644 lists/ssl_endpoints.txt /etc/ops/ssl_endpoints.txt

# Prepare log and state dirs

install -d -m 0755 /var/log/ops
install -d -m 0755 /var/lib/ops-toolkit

# systemd units

install -m 0644 systemd/*.service /etc/systemd/system/
install -m 0644 systemd/*.timer /etc/systemd/system/

# Enable timers

systemctl daemon-reload
systemctl enable --now sys_health.timer
systemctl enable --now backup_verify.timer
systemctl enable --now log_clean.timer
systemctl enable --now cert_expiry_audit.timer
systemctl enable --now service_uptime.timer
systemctl enable --now tmp_clean.timer

```

## 🛠️ Uninstall (as root)

```bash
systemctl disable --now sys_health.timer backup_verify.timer log_clean.timer \
  cert_expiry_audit.timer service_uptime.timer tmp_clean.timer
systemctl daemon-reload
rm -f /etc/systemd/system/{sys_health,backup_verify,log_clean,cert_expiry_audit,service_uptime,tmp_clean}.{service,timer}
rm -f /usr/local/sbin/{sys_health.sh,backup_verify.sh,log_clean.sh,cert_expiry_audit.sh,service_uptime.sh,tmp_clean.sh,common.sh,launcher.sh}

# Optional: keep /etc/ops for your customizations

```

## ⚙️ Configuration

Main config file: `/etc/ops/ops.conf`. Defaults are sensible; override as needed.

See `lists/services.txt` and `lists/ssl_endpoints.txt` for starter lists.

## Notes

- Scripts exit non-zero if acceptance criteria are not met; timers will show failures in `systemctl list-timers` and `journalctl -u <service>`.
- CSV outputs under `/var/log/ops` can be ingested later for trend analysis.
