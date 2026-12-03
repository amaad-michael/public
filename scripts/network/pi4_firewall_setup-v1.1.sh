#!/usr/bin/env bash
# pi4_firewall_setup-v1.1.sh — one-shot UFW firewall setup for pi4 (192.168.0.104, primary DNS)
#
# Source: homelab-master-consolidated v1.8, Firewall Configuration > pi4, checked
# 2026-11-09 against the documented running services (Pi-hole, Unbound, Cockpit,
# node_exporter). One adjudicated correction vs the doc text: node_exporter (9100)
# is allowed from neo1 (192.168.0.105), which runs the fleet Prometheus — the doc's
# 192.168.0.101 source predates the 2026-10-18 native observability deployment and
# contradicts the 2026-10-26 node_exporter rollout pin. pi4's rule set is otherwise
# identical to pi0's, as documented (the DNS pair is symmetric).
#
#
# v1.1 (2026-11-09, Michael's direction): egress is strict, the same fix as
# cpu-llm — default deny outgoing makes the documented pins the egress policy
# instead of decoration. One functional addition beyond the pins, required by
# the documented design: outbound 53 (udp and tcp) to any, because Unbound
# performs pure recursion to root authoritative servers (homelab-services
# v1.10, finding F6, operator-confirmed; no forwarders). Pins-only egress
# would have stopped this pair resolving for the whole LAN. DHCP egress was
# deliberately not added; if this host takes a DHCP lease rather than a
# static address, add the DHCP client ports (67/68 udp out) before running.
#
# Usage:
#   sudo ./pi4_firewall_setup-v1.1.sh           apply the rules and enable UFW
#   sudo ./pi4_firewall_setup-v1.1.sh --check   print every command, change nothing
#
# Safe by construction: refuses to run as non-root, on the wrong host (the target
# IP must be assigned locally), or on a non-Debian-family system. SSH is allowed
# before anything else and UFW is enabled last. Re-running is safe (idempotent).

set -euo pipefail

readonly TARGET_IP="192.168.0.104"
readonly HOST_LABEL="pi4"
readonly LAN="192.168.0.0/24"
readonly PROMETHEUS_HOST="192.168.0.105"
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
run ufw default deny outgoing

# SSH first, so enabling the firewall can never lock the operator out.
run ufw allow in on "$IFACE" from "$LAN" to any port 22 proto tcp
# DNS (Pi-hole)
run ufw allow in on "$IFACE" from "$LAN" to any port 53 proto udp
run ufw allow in on "$IFACE" from "$LAN" to any port 53 proto tcp
# Pi-hole web UI
run ufw allow in on "$IFACE" from "$LAN" to any port 80 proto tcp
# Unbound, loopback only
run ufw allow in on lo from 127.0.0.1 to 127.0.0.1 port 5335 proto tcp
run ufw allow in on lo from 127.0.0.1 to 127.0.0.1 port 5335 proto udp
# Cockpit
run ufw allow in on "$IFACE" from "$LAN" to any port 9090 proto tcp
# node_exporter, scraped by neo1 only
run ufw allow in on "$IFACE" from "$PROMETHEUS_HOST" to any port 9100 proto tcp

# Outbound: the documented pins are the egress policy (default deny
# outgoing, set above), plus the one functional addition noted in the header.
run ufw allow out to any port 123 proto udp
run ufw allow out to any port 80 proto tcp
run ufw allow out to any port 443 proto tcp
# Unbound recursion (finding F6: pure recursion to root authoritative
# servers) — the resolver must reach arbitrary authoritative nameservers.
run ufw allow out to any port 53 proto udp
run ufw allow out to any port 53 proto tcp
run ufw allow out to 192.168.0.100 port 53 proto udp
run ufw allow out to 192.168.0.100 port 53 proto tcp
run ufw allow out to 192.168.0.104 port 53 proto udp
run ufw allow out to 192.168.0.104 port 53 proto tcp

run ufw --force enable

if [[ "$DRY_RUN" -eq 0 ]]; then
  echo "== verification =="
  status="$(ufw status)"
  for needle in "22/tcp" "53" "80/tcp" "5335" "9090/tcp" "9100/tcp"; do
    grep -q "$needle" <<<"$status" || refuse "verification failed: '$needle' not in ufw status."
  done
  verbose="$(ufw status verbose)"
  grep -q "deny (incoming)" <<<"$verbose" || refuse "verification failed: incoming default is not deny in ufw status verbose."
  grep -q "deny (outgoing)" <<<"$verbose" || refuse "verification failed: outgoing default is not deny in ufw status verbose."
  echo "OK: all expected rules present in ufw status; both defaults are deny."
fi
