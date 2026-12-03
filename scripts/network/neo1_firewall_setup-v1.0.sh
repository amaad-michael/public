#!/usr/bin/env bash
# neo1_firewall_setup-v1.0.sh — one-shot UFW firewall setup for neo1 (192.168.0.105, observability)
#
# Source: homelab-master-consolidated v1.8, Firewall Configuration > neo1 (the set
# deployed with the native observability kit on 2026-10-18), checked 2026-11-09
# against the documented running services (Prometheus, Grafana, Alertmanager and
# Blackbox Exporter loopback-only, ntfy, node_exporter, warm-spare Pi-hole + Unbound).
# One deliberate completion vs the as-deployed set: DNS (53) from the LAN is added —
# neo1 is the warm-spare DNS host, and board item [ecbaae]'s required-services list
# names DNS on the neo1 warm spare; a spare that cannot take DNS queries until its
# firewall is edited mid-failover is not a spare. step-ca (9000) is NOT included:
# it belongs to the Extended Observability Stack, which is documented but not
# deployed.
#
# Usage:
#   sudo ./neo1_firewall_setup-v1.0.sh           apply the rules and enable UFW
#   sudo ./neo1_firewall_setup-v1.0.sh --check   print every command, change nothing
#
# Safe by construction: refuses to run as non-root, on the wrong host (the target
# IP must be assigned locally), or on a non-Debian-family system. SSH is allowed
# before anything else and UFW is enabled last. Re-running is safe (idempotent).

set -euo pipefail

readonly TARGET_IP="192.168.0.105"
readonly HOST_LABEL="neo1"
readonly LAN="192.168.0.0/24"
readonly IFACE="eth0"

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
command -v ufw >/dev/null 2>&1 || refuse "ufw is not installed. Install it first: apt update && apt install -y ufw"
[[ -r /etc/os-release ]] || refuse "cannot read /etc/os-release."
# shellcheck disable=SC1091
. /etc/os-release
case " ${ID:-} ${ID_LIKE:-} " in
  *" debian "*) ;;
  *) refuse "this is the Debian-family (UFW) script; /etc/os-release reports ID=${ID:-unknown}." ;;
esac
ip -o addr show | grep -qFw "$TARGET_IP" || refuse "this host does not carry $TARGET_IP; this script is only for $HOST_LABEL."

echo "== $HOST_LABEL ($TARGET_IP): UFW setup =="
run ufw default deny incoming
run ufw default allow outgoing

# SSH first, so enabling the firewall can never lock the operator out.
run ufw allow in on "$IFACE" from "$LAN" to any port 22 proto tcp
# Prometheus
run ufw allow in on "$IFACE" from "$LAN" to any port 9091 proto tcp
# node_exporter (neo1's own; the LAN may read it, as deployed)
run ufw allow in on "$IFACE" from "$LAN" to any port 9100 proto tcp
# ntfy
run ufw allow in on "$IFACE" from "$LAN" to any port 8081 proto tcp
# Grafana
run ufw allow in on "$IFACE" from "$LAN" to any port 3002 proto tcp
# Warm-spare DNS (Pi-hole), the deliberate completion described in the header
run ufw allow in on "$IFACE" from "$LAN" to any port 53 proto udp
run ufw allow in on "$IFACE" from "$LAN" to any port 53 proto tcp
# Alertmanager (9093) and Blackbox Exporter (9115) stay loopback-only: no LAN rule.

run ufw --force enable

if [[ "$DRY_RUN" -eq 0 ]]; then
  echo "== verification =="
  status="$(ufw status)"
  for needle in "22/tcp" "9091/tcp" "9100/tcp" "8081/tcp" "3002/tcp" "53"; do
    grep -q "$needle" <<<"$status" || refuse "verification failed: '$needle' not in ufw status."
  done
  echo "OK: all expected rules present in ufw status."
fi
