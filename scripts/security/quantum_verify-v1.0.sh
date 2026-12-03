#!/usr/bin/env bash
# quantum_verify-v1.0.sh — verify the four action legs of the quantum
# defense plan (~/workspace/user/files/quantum_defense_plan-v0.1.md)
# on THIS host, from this host's own evidence.
#
#   leg 1  SSH hybrid post-quantum key exchange
#   leg 2  Proton Mail post-quantum protection opt-in
#   leg 3  WireGuard preshared keys on raw tunnels
#   leg 4  OpenSSL 3.5 or later for TLS
#
# Every leg ends in exactly one verdict:
#   PASS         — the host's own evidence shows the protection in place
#   FAIL         — the evidence shows it missing; the fix is printed
#   NOT EXECUTED — a probe this leg needs could not run on this host;
#                  a NOT EXECUTED leg is never counted as a pass
#
# No secrets are printed: WireGuard preshared-key VALUES are never
# shown (presence only), and no key material of any kind is output.
#
# Usage:
#   quantum_verify-v1.0.sh [--leg ssh|proton|wireguard|openssl|all]
#
# Run it as root (or with sudo) for the full server-side probes; as a
# regular user the legs that need root say NOT EXECUTED and why.
#
# Test seam: with QUANTUM_VERIFY_FIXTURE_DIR set to a directory, the
# probes read canned command output from files in that directory
# (ssh_q_kex.txt, sshd_T.txt, ssh_negotiation.txt, wg_dump.txt,
# openssl_version.txt, openssl_kem.txt) instead of running the live
# commands. The pack's own battery uses this to prove the verdict
# logic on known inputs; a normal run never sets it.

set -u

FIXTURE_DIR="${QUANTUM_VERIFY_FIXTURE_DIR:-}"
HYBRID_KEX_PATTERN='mlkem768x25519-sha256|sntrup761x25519-sha512'

verdict() {
    # $1 leg, $2 verdict, $3 evidence
    echo "LEG $1: $2 — $3"
}

fix_line() {
    echo "  fix: $*"
}

read_probe() {
    # $1 fixture filename, $2... live command. Prints the probe output.
    local fixture="$1"
    shift
    if [ -n "$FIXTURE_DIR" ]; then
        if [ -f "$FIXTURE_DIR/$fixture" ]; then
            cat "$FIXTURE_DIR/$fixture"
            return 0
        fi
        return 1
    fi
    "$@" 2>/dev/null
}

leg_ssh() {
    local client_kex sshd_kex negotiated
    client_kex="$(read_probe ssh_q_kex.txt ssh -Q kex)" || client_kex=""
    if [ -z "$client_kex" ]; then
        verdict ssh "NOT EXECUTED" "no ssh client on this host to probe (ssh -Q kex returned nothing)"
        return
    fi
    if ! printf '%s\n' "$client_kex" | grep -Eq "$HYBRID_KEX_PATTERN"; then
        verdict ssh FAIL "this host's OpenSSH client offers no hybrid post-quantum key exchange (no mlkem768x25519-sha256, no sntrup761x25519-sha512 in ssh -Q kex)"
        fix_line "upgrade OpenSSH to 9.9 or later (10.0 or later negotiates mlkem768x25519-sha256 by default), or add the hybrid algorithms to KexAlgorithms"
        return
    fi
    negotiated="$(read_probe ssh_negotiation.txt true)" || negotiated=""
    if [ -n "$FIXTURE_DIR" ]; then
        if [ -n "$negotiated" ]; then
            if printf '%s\n' "$negotiated" | grep -Eq "$HYBRID_KEX_PATTERN"; then
                verdict ssh PASS "a sampled negotiation on this host settled on a hybrid post-quantum key exchange"
                return
            fi
            verdict ssh FAIL "a sampled negotiation on this host settled on a classical-only key exchange"
            fix_line "add mlkem768x25519-sha256 (or sntrup761x25519-sha512) to KexAlgorithms on the server and the client, ahead of classical-only entries"
            return
        fi
    else
        negotiated="$(ssh -vv -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null localhost true 2>&1 | grep -i 'kex: algorithm:' | head -1 || true)"
        if printf '%s\n' "$negotiated" | grep -Eq "$HYBRID_KEX_PATTERN"; then
            verdict ssh PASS "a live negotiation to this host's own sshd settled on: $(printf '%s' "$negotiated" | sed 's/.*kex: algorithm: //')"
            return
        fi
        if [ -n "$negotiated" ]; then
            verdict ssh FAIL "a live negotiation to this host's own sshd settled on a classical-only algorithm: $(printf '%s' "$negotiated" | sed 's/.*kex: algorithm: //')"
            fix_line "add mlkem768x25519-sha256 (or sntrup761x25519-sha512) to KexAlgorithms on the server and the client, ahead of classical-only entries"
            return
        fi
    fi
    sshd_kex="$(read_probe sshd_T.txt sshd -T)" || sshd_kex=""
    if [ -z "$sshd_kex" ]; then
        verdict ssh "NOT EXECUTED" "the client offers a hybrid algorithm, but no sshd answered on localhost and sshd -T could not be read (no server, or not run as root) — the server side is unmeasured"
        return
    fi
    if printf '%s\n' "$sshd_kex" | grep -i '^kexalgorithms' | grep -Eq "$HYBRID_KEX_PATTERN"; then
        verdict ssh PASS "the client offers a hybrid algorithm and sshd's effective configuration includes one (config-verified; no live negotiation was sampled)"
        return
    fi
    verdict ssh FAIL "sshd's effective KexAlgorithms on this host names no hybrid post-quantum algorithm"
    fix_line "add mlkem768x25519-sha256 (or sntrup761x25519-sha512) to KexAlgorithms in sshd_config and reload sshd"
}

leg_proton() {
    if [ -n "$FIXTURE_DIR" ]; then
        local answer=""
        if [ -f "$FIXTURE_DIR/proton_answer.txt" ]; then
            answer="$(cat "$FIXTURE_DIR/proton_answer.txt")"
        fi
        case "$answer" in
            y | Y | yes | YES)
                verdict proton PASS "operator attestation on file for this run: post-quantum protection is switched on (new mail only; older mail stays classical until Proton ships re-encryption)"
                ;;
            n | N | no | NO)
                verdict proton FAIL "operator attestation on file for this run: post-quantum protection is not switched on"
                fix_line "in Proton Mail, open Settings and switch on the post-quantum protection option (shipped 2026-05-05, opt-in), then re-run this leg"
                ;;
            *)
                verdict proton "NOT EXECUTED" "no attestation was supplied for this run"
                ;;
        esac
        return
    fi
    if [ ! -t 0 ]; then
        verdict proton "NOT EXECUTED" "this leg is an operator attestation (there is no local probe for an account setting); run the script interactively to answer it"
        return
    fi
    echo "Leg 2 checks a Proton account setting, which no command on this host can read."
    echo "In Proton Mail's settings, post-quantum protection (shipped 2026-05-05) is an"
    echo "opt-in switch. It covers new mail only; older mail stays classical."
    printf 'Is post-quantum protection switched ON for your Proton Mail account? [y/N] '
    local reply=""
    read -r reply || reply=""
    case "$reply" in
        y | Y | yes | YES)
            verdict proton PASS "operator attestation: post-quantum protection is switched on (new mail only; older mail stays classical until Proton ships re-encryption)"
            ;;
        *)
            verdict proton FAIL "operator attestation: post-quantum protection is not confirmed on"
            fix_line "in Proton Mail, open Settings and switch on the post-quantum protection option, then re-run this leg"
            ;;
    esac
}

leg_wireguard() {
    local dump
    dump="$(read_probe wg_dump.txt wg show all dump)" || dump=""
    if [ -z "$dump" ]; then
        verdict wireguard "NOT EXECUTED" "no WireGuard data could be read on this host (wg absent, no interfaces, or not run as root). Tailscale/Headscale tunnels are out of scope for this leg: their preshared key is not user-tunable"
        return
    fi
    local peers=0 unprotected=0 names=""
    local line
    local -a fields
    while IFS= read -r line; do
        # wg dump lines: an interface line has 5 tab-separated fields;
        # a peer line has 9. Only peer lines are checked.
        IFS=$'\t' read -r -a fields <<< "$line"
        if [ "${#fields[@]}" -lt 8 ]; then
            continue
        fi
        peers=$((peers + 1))
        if [ "${fields[2]}" = "(none)" ]; then
            unprotected=$((unprotected + 1))
            names="$names ${fields[0]}:${fields[1]}"
        fi
    done <<< "$dump"
    if [ "$peers" -eq 0 ]; then
        verdict wireguard "NOT EXECUTED" "WireGuard answered but listed no peers to check"
        return
    fi
    if [ "$unprotected" -gt 0 ]; then
        verdict wireguard FAIL "$unprotected of $peers raw WireGuard peers have no preshared key (named by interface and public key):$names"
        fix_line "set a 256-bit PresharedKey on each named peer, on both ends of the tunnel, and rotate the keys on the same annual cadence as the SSH keys"
        return
    fi
    verdict wireguard PASS "all $peers raw WireGuard peers carry a preshared key (values never printed)"
}

leg_openssl() {
    local version_out kem_out version major minor
    version_out="$(read_probe openssl_version.txt openssl version)" || version_out=""
    if [ -z "$version_out" ]; then
        verdict openssl "NOT EXECUTED" "no openssl binary on this host to probe"
        return
    fi
    version="$(printf '%s' "$version_out" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)"
    if [ -z "$version" ]; then
        verdict openssl "NOT EXECUTED" "openssl is present but its version string could not be parsed: $version_out"
        return
    fi
    major="${version%%.*}"
    minor="$(printf '%s' "$version" | cut -d. -f2)"
    if [ "$major" -lt 3 ] || { [ "$major" -eq 3 ] && [ "$minor" -lt 5 ]; }; then
        verdict openssl FAIL "this host's OpenSSL is $version, below 3.5, so the X25519MLKEM768 hybrid group is not on offer by default"
        fix_line "move the TLS-terminating stack (Traefik or the service itself) to OpenSSL 3.5 or later, then confirm with an external scan that X25519MLKEM768 is offered"
        return
    fi
    kem_out="$(read_probe openssl_kem.txt openssl list -kem-algorithms)" || kem_out=""
    if [ -z "$kem_out" ]; then
        verdict openssl "NOT EXECUTED" "OpenSSL reports $version but its KEM algorithm list could not be read"
        return
    fi
    if printf '%s\n' "$kem_out" | grep -qi 'ML-KEM'; then
        verdict openssl PASS "OpenSSL $version with ML-KEM available, so the X25519MLKEM768 hybrid group can negotiate by default"
        return
    fi
    verdict openssl FAIL "OpenSSL $version is new enough but lists no ML-KEM algorithm, so the hybrid group cannot negotiate"
    fix_line "use an OpenSSL 3.5 or later build with ML-KEM compiled in (the default in upstream builds)"
}

main() {
    local leg="all"
    if [ "${1:-}" = "--leg" ]; then
        leg="${2:-all}"
    fi
    echo "quantum_verify-v1.0.sh — $(hostname) — $(date '+%Y-%m-%d %H:%M %Z')"
    case "$leg" in
        all)
            leg_ssh
            leg_proton
            leg_wireguard
            leg_openssl
            ;;
        ssh) leg_ssh ;;
        proton) leg_proton ;;
        wireguard) leg_wireguard ;;
        openssl) leg_openssl ;;
        *)
            echo "Usage: $0 [--leg ssh|proton|wireguard|openssl|all]" >&2
            exit 2
            ;;
    esac
}

main "$@"
