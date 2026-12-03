#!/usr/bin/env bash
# pi1_firewall_setup-v1.1.sh — one-shot firewalld setup for pi1 (192.168.0.101, core/Ansible host)
#
# Source: homelab-master-consolidated v1.8, Firewall Configuration > pi1, with the
# Gitea ports confirmed by homelab-services v1.10 (3000 web, 2222 SSH, direct
# access, no reverse proxy), checked 2026-11-09. Adjudicated corrections vs the
# doc text:
#   - node_exporter (9100): the doc's loopback-only input plus outbound scraper
#     rules cast pi1 as the Prometheus host. The fleet Prometheus runs on neo1
#     (192.168.0.105) since 2026-10-18, so pi1 takes the same rule as every other
#     node (9100 in from .105 only) and the five outbound scraper rules are gone.
#   - http/https rich rules dropped: no running service on pi1 answers on 80 or
#     443 (Gitea is direct on 3000 per homelab-services; Vaultwarden is on 8222).
#   - Vaultwarden (8222) ships LAN-scoped, as in the master firewall config.
#     homelab-services' install section scopes it to neo1 only; that conflict is
#     flagged in the guide. To tighten it, change the 8222 rule's source to
#     192.168.0.105 before running.
#
# v1.1 (2026-11-09, Michael's direction): the outbound chain now ends with a
# terminal DROP ("ipv4 filter OUTPUT 1 -j DROP"), the same shape pi3 and
# gpu-llm carry as documented. In v1.0 the documented accepts stood alone, so
# anything not listed left by default anyway; the egress policy was intent
# without enforcement. Self-verification now also asserts the DROP is present.
#
# PRE-RUN CHECK: the documented accepts contain no mail ports. If Vaultwarden
# on this host sends SMTP mail (ports 25, 465, or 587), it works today only
# because nothing drops it, and the terminal DROP will stop it. Confirm
# Vaultwarden sends no mail, or add its SMTP rule deliberately, BEFORE running.
#
# Usage:
#   sudo ./pi1_firewall_setup-v1.1.sh           apply the rules and reload firewalld
#   sudo ./pi1_firewall_setup-v1.1.sh --check   print every command, change nothing
#
# Safe by construction: refuses to run as non-root, on the wrong host (the target
# IP must be assigned locally), or on a non-RHEL-family system. The zone's stock
# services are removed and the LAN rules are added in the permanent config; the
# running config changes only at the final reload. Re-running is safe.

set -euo pipefail

readonly TARGET_IP="192.168.0.101"
readonly HOST_LABEL="pi1"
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
  "rule family=\"ipv4\" source address=\"$LAN\" port port=\"3000\" protocol=\"tcp\" accept"
  "rule family=\"ipv4\" source address=\"$LAN\" port port=\"2222\" protocol=\"tcp\" accept"
  "rule family=\"ipv4\" source address=\"$LAN\" port port=\"8222\" protocol=\"tcp\" accept"
  "rule family=\"ipv4\" source address=\"$LAN\" service name=\"cockpit\" accept"
  "rule family=\"ipv4\" source address=\"$PROMETHEUS_HOST\" port port=\"9100\" protocol=\"tcp\" accept"
)
for rule in "${RICH_RULES[@]}"; do
  run firewall-cmd --permanent --add-rich-rule="$rule"
done

# Outbound direct rules: the documented accepts at priority 0, terminated
# by a DROP at priority 1 (default-deny egress, v1.1).
DIRECT_RULES=(
  "ipv4 filter OUTPUT 0 -d $LAN -p tcp --dport 22 -j ACCEPT"
  "ipv4 filter OUTPUT 0 -p tcp --dport 80 -j ACCEPT"
  "ipv4 filter OUTPUT 0 -p tcp --dport 443 -j ACCEPT"
  "ipv4 filter OUTPUT 0 -d 192.168.0.100 -p tcp --dport 53 -j ACCEPT"
  "ipv4 filter OUTPUT 0 -d 192.168.0.100 -p udp --dport 53 -j ACCEPT"
  "ipv4 filter OUTPUT 0 -d 192.168.0.104 -p tcp --dport 53 -j ACCEPT"
  "ipv4 filter OUTPUT 0 -d 192.168.0.104 -p udp --dport 53 -j ACCEPT"
  "ipv4 filter OUTPUT 0 -p udp --dport 123 -j ACCEPT"
  "ipv4 filter OUTPUT 0 -o lo -j ACCEPT"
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
  for needle in 'service name="ssh"' 'service name="cockpit"' 'port port="3000"' 'port port="2222"' 'port port="8222"' 'port port="9100"'; do
    grep -qF "$needle" <<<"$listing" || refuse "verification failed: '$needle' not in firewall-cmd --list-rich-rules."
  done
  direct_listing="$(firewall-cmd --direct --get-all-rules)"
  grep -qF 'ipv4 filter OUTPUT 1 -j DROP' <<<"$direct_listing" || refuse "verification failed: terminal DROP 'ipv4 filter OUTPUT 1 -j DROP' not in firewall-cmd --direct --get-all-rules."
  echo "OK: all expected rich rules present, and the egress chain terminates in a DROP."
fi
