#!/usr/bin/env bash
# pi3_firewall_setup-v1.0.sh — one-shot firewalld setup for pi3 (192.168.0.103, LAMP + Jenkins)
#
# Run AFTER the pi3 rebuild (pi3 combined runbook, item [f1d54a], Phase 1).
# Source: homelab-master-consolidated v1.8, Firewall Configuration > pi3, checked
# 2026-11-09 against the documented running services (Apache/httpd, MariaDB on
# loopback, Jenkins, Cockpit, node_exporter). Adjudicated corrections vs the doc
# text:
#   - node_exporter (9100) is allowed from neo1 (192.168.0.105), which runs the
#     fleet Prometheus — the doc's 192.168.0.101 source predates the 2026-10-18
#     native observability deployment.
#   - Jenkins (8080) added: homelab-services v1.10 documents the Jenkins web UI
#     at http://192.168.0.103:8080 as a running service, but the doc's rule set
#     has no 8080 rule. LAN-scoped like the other services.
# The outbound chain keeps the doc's default-deny shape (accepts at priority 0,
# DROP at priority 1). Watch item, flagged in the guide: the documented egress
# set has no rule for Gitea on pi1 (3000/2222), so a Jenkins job checking out
# from pi1 would be blocked until that rule is added deliberately.
#
# Usage:
#   sudo ./pi3_firewall_setup-v1.0.sh           apply the rules and reload firewalld
#   sudo ./pi3_firewall_setup-v1.0.sh --check   print every command, change nothing
#
# Safe by construction: refuses to run as non-root, on the wrong host (the target
# IP must be assigned locally), or on a non-RHEL-family system. The running
# config changes only at the final reload. Re-running is safe.

set -euo pipefail

readonly TARGET_IP="192.168.0.103"
readonly HOST_LABEL="pi3"
readonly LAN="192.168.0.0/24"
readonly PROMETHEUS_HOST="192.168.0.105"

DRY_RUN=0
case "${1:-}" in
  "") ;;
  --check) DRY_RUN=1 ;;
  *) echo "usage: $0 [--check]" >&2; exit 2 ;;
esac

run() {
  printf '+ %s\n' "$*"
  if [[ "$DRY_RUN" -eq 0 ]]; then
    "$@"
  fi
}

refuse() { echo "REFUSING: $*" >&2; exit 1; }

[[ "$EUID" -eq 0 ]] || refuse "run as root (sudo)."
command -v firewall-cmd >/dev/null 2>&1 || refuse "firewall-cmd is not installed; this is the firewalld script for RHEL-family hosts."
[[ -r /etc/os-release ]] || refuse "cannot read /etc/os-release."
# shellcheck disable=SC1091
. /etc/os-release
case " ${ID:-} ${ID_LIKE:-} " in
  *" rhel "*|*" fedora "*|*" centos "*) ;;
  *) refuse "this is the RHEL-family (firewalld) script; /etc/os-release reports ID=${ID:-unknown}." ;;
esac
ip -o addr show | grep -qFw "$TARGET_IP" || refuse "this host does not carry $TARGET_IP; this script is only for $HOST_LABEL."

echo "== $HOST_LABEL ($TARGET_IP): firewalld setup =="
run systemctl enable --now firewalld

# Remove the stock zone services; access is re-granted LAN-scoped below.
# (|| true: a service already removed on a re-run is not an error.)
run firewall-cmd --permanent --remove-service=dhcpv6-client || true
run firewall-cmd --permanent --remove-service=cockpit || true
run firewall-cmd --permanent --remove-service=ssh || true

RICH_RULES=(
  "rule family=\"ipv4\" source address=\"$LAN\" service name=\"ssh\" accept"
  "rule family=\"ipv4\" source address=\"$LAN\" service name=\"http\" accept"
  "rule family=\"ipv4\" source address=\"$LAN\" service name=\"https\" accept"
  "rule family=\"ipv4\" port port=\"3306\" protocol=\"tcp\" drop"
  "rule family=\"ipv4\" source address=\"$LAN\" service name=\"cockpit\" accept"
  "rule family=\"ipv4\" source address=\"$PROMETHEUS_HOST\" port port=\"9100\" protocol=\"tcp\" accept"
  "rule family=\"ipv4\" source address=\"$LAN\" port port=\"8080\" protocol=\"tcp\" accept"
)
for rule in "${RICH_RULES[@]}"; do
  run firewall-cmd --permanent --add-rich-rule="$rule"
done

# Outbound direct rules, as documented (default-deny egress).
DIRECT_RULES=(
  "ipv4 filter OUTPUT 0 -p udp --dport 123 -j ACCEPT"
  "ipv4 filter OUTPUT 0 -p tcp --dport 80 -j ACCEPT"
  "ipv4 filter OUTPUT 0 -p tcp --dport 443 -j ACCEPT"
  "ipv4 filter OUTPUT 0 -d 192.168.0.100 -p tcp --dport 53 -j ACCEPT"
  "ipv4 filter OUTPUT 0 -d 192.168.0.100 -p udp --dport 53 -j ACCEPT"
  "ipv4 filter OUTPUT 0 -d 192.168.0.104 -p tcp --dport 53 -j ACCEPT"
  "ipv4 filter OUTPUT 0 -d 192.168.0.104 -p udp --dport 53 -j ACCEPT"
  "ipv4 filter OUTPUT 1 -j DROP"
)
for rule in "${DIRECT_RULES[@]}"; do
  # Intentional word splitting: each entry is a full direct-rule argument list.
  # shellcheck disable=SC2086
  run firewall-cmd --permanent --direct --add-rule $rule
done

run firewall-cmd --reload

if [[ "$DRY_RUN" -eq 0 ]]; then
  echo "== verification =="
  listing="$(firewall-cmd --list-rich-rules)"
  for needle in 'service name="ssh"' 'service name="http"' 'service name="https"' 'service name="cockpit"' 'port port="8080"' 'port port="9100"' 'port port="3306"'; do
    grep -qF "$needle" <<<"$listing" || refuse "verification failed: '$needle' not in firewall-cmd --list-rich-rules."
  done
  echo "OK: all expected rich rules present in firewall-cmd --list-rich-rules."
fi
