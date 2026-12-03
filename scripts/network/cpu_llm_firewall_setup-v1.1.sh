#!/usr/bin/env bash
# cpu_llm_firewall_setup-v1.1.sh — one-shot UFW firewall setup for cpu-llm (192.168.0.226, OptiPlex)
#
# Source: homelab-master-consolidated v1.8, Firewall Configuration > cpu-llm, checked
# 2026-11-09 against the documented running services (llama.cpp, Cockpit,
# node_exporter). One adjudicated correction vs the doc text: node_exporter (9100)
# is allowed from neo1 (192.168.0.105), which runs the fleet Prometheus — the doc's
# 192.168.0.101 source predates the 2026-10-18 native observability deployment.
# Linux Mint is Debian-family, so UFW is the right tool (per the doc's strategy).
#
# v1.1 (2026-11-09, Michael's direction): egress is strict. v1.0 left the outgoing
# default at allow, which made the documented outbound pins decorative — the same
# pins gpu-llm and pi3 enforce with a default-deny chain. This version sets
# default deny outgoing, so the pins below are the whole egress policy: NTP,
# HTTP/HTTPS (Mint updates, GGUF downloads), and DNS to the Pi-hole pair only.
# DHCP and Gitea (pi1) egress were offered and deliberately NOT added; if this
# host takes a DHCP lease rather than a static address, add the DHCP client
# ports (67/68 udp out) before running, or the lease will not renew.
#
# Usage:
#   sudo ./cpu_llm_firewall_setup-v1.1.sh           apply the rules and enable UFW
#   sudo ./cpu_llm_firewall_setup-v1.1.sh --check   print every command, change nothing
#
# Safe by construction: refuses to run as non-root, on the wrong host (the target
# IP must be assigned locally), or on a non-Debian-family system. SSH is allowed
# before anything else and UFW is enabled last. Re-running is safe (idempotent).

set -euo pipefail

readonly TARGET_IP="192.168.0.226"
readonly HOST_LABEL="cpu-llm"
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
# llama.cpp server
run ufw allow in on "$IFACE" from "$LAN" to any port 8080 proto tcp
# Cockpit
run ufw allow in on "$IFACE" from "$LAN" to any port 9090 proto tcp
# node_exporter, scraped by neo1 only
run ufw allow in on "$IFACE" from "$PROMETHEUS_HOST" to any port 9100 proto tcp

# Outbound: the documented pins are the whole egress policy (default deny
# outgoing, set above). Nothing else leaves this host.
run ufw allow out to any port 123 proto udp
run ufw allow out to any port 80 proto tcp
run ufw allow out to any port 443 proto tcp
run ufw allow out to 192.168.0.100 port 53 proto udp
run ufw allow out to 192.168.0.100 port 53 proto tcp
run ufw allow out to 192.168.0.104 port 53 proto udp
run ufw allow out to 192.168.0.104 port 53 proto tcp

run ufw --force enable

if [[ "$DRY_RUN" -eq 0 ]]; then
  echo "== verification =="
  status="$(ufw status)"
  for needle in "22/tcp" "8080/tcp" "9090/tcp" "9100/tcp"; do
    grep -q "$needle" <<<"$status" || refuse "verification failed: '$needle' not in ufw status."
  done
  verbose="$(ufw status verbose)"
  grep -q "deny (incoming)" <<<"$verbose" || refuse "verification failed: incoming default is not deny in ufw status verbose."
  grep -q "deny (outgoing)" <<<"$verbose" || refuse "verification failed: outgoing default is not deny in ufw status verbose."
  echo "OK: all expected rules present in ufw status; both defaults are deny."
fi
