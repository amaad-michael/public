#!/usr/bin/env bash
# pack_encrypted_7z-v1.0.sh — pack a file or folder into an AES-256 7z
# archive with header encryption on, for upload to provider-key cloud
# storage (Google Drive). The rule behind it (open item [c2b54e]):
# sensitive material never lands on a provider-key cloud in plaintext,
# and its filenames never show either — with header encryption on, the
# archive's file list is encrypted along with the contents.
#
# The passphrase is entered at 7-Zip's own interactive prompt. It is
# never on a command line, never stored, and never logged: this script
# passes -p with no value and lets 7z do the asking. Keep the
# passphrase in Proton Pass.
#
# Usage:
#   pack_encrypted_7z-v1.0.sh <path-to-pack> [archive-name]
#   pack_encrypted_7z-v1.0.sh --verify <archive.7z>
#
# Pack mode writes the archive into the current directory (default
# name: <source>_packed_YYYY-MM-DD.7z) and refuses to overwrite an
# existing file. It then verifies the new archive before reporting
# success. Verify mode runs the same two checks on an existing
# archive:
#
#   opacity   — a listing attempt with an empty passphrase must fail
#               and show no filenames (the header-encryption proof)
#   integrity — 7z t with the real passphrase (you are prompted again)
#               must report everything OK
#
# An archive that fails either check is not safe to upload.

set -u

fail() {
    echo "ERROR: $*" >&2
    exit 1
}

SEVENZ=""
for cand in "$(command -v 7z || true)" "$(command -v 7zz || true)" "$HOME/workspace/tools/bin/7zz"; do
    if [ -n "$cand" ] && [ -x "$cand" ]; then
        SEVENZ="$cand"
        break
    fi
done
[ -n "$SEVENZ" ] || fail "no 7z binary found (looked for 7z and 7zz on PATH, then ~/workspace/tools/bin/7zz)"

check_opacity() {
    local archive="$1"
    local out rc
    out="$(printf '\n' | "$SEVENZ" l -- "$archive" 2>&1)"
    rc=$?
    if [ "$rc" -eq 0 ]; then
        echo "FAIL: '$archive' lists its contents with no real passphrase — header encryption is OFF; do not upload it." >&2
        echo "What the unauthenticated listing shows:" >&2
        printf '%s\n' "$out" | head -20 >&2
        return 1
    fi
    echo "opacity OK: listing without the passphrase fails (exit $rc) and shows no filenames"
    return 0
}

check_integrity() {
    local archive="$1"
    echo "Enter the archive passphrase again to verify its integrity:"
    if "$SEVENZ" t -- "$archive"; then
        echo "integrity OK: the archive tests sound"
        return 0
    fi
    echo "FAIL: the integrity test failed for '$archive' (wrong passphrase, or a damaged archive)." >&2
    return 1
}

verify_archive() {
    local archive="$1"
    [ -f "$archive" ] || fail "no archive at '$archive'"
    check_opacity "$archive" || exit 1
    check_integrity "$archive" || exit 1
    echo "'$archive' verified: filenames hidden without the passphrase, contents sound with it."
}

pack() {
    local source="$1"
    local archive="$2"
    [ -e "$source" ] || fail "nothing to pack at '$source'"
    [ ! -e "$archive" ] || fail "'$archive' already exists — refusing to overwrite it"
    echo "Packing '$source' -> '$archive' (AES-256, header encryption on)"
    echo "7-Zip will ask for the passphrase twice (enter, then verify):"
    "$SEVENZ" a -t7z -m0=lzma2 -mx=9 -mhe=on -p -- "$archive" "$source" || fail "the pack itself failed"
    echo "Verifying the new archive before it counts as done:"
    check_opacity "$archive" || fail "verification failed — do not upload '$archive'"
    check_integrity "$archive" || fail "verification failed — do not upload '$archive'"
    echo "Archive ready: $archive"
    sha256sum "$archive"
    echo "Upload the archive, never the loose files. The passphrase lives in Proton Pass only."
}

usage() {
    echo "Usage:" >&2
    echo "  $0 <path-to-pack> [archive-name]" >&2
    echo "  $0 --verify <archive.7z>" >&2
    exit 2
}

case "${1:-}" in
    --verify)
        [ "$#" -eq 2 ] || usage
        verify_archive "$2"
        ;;
    --help | -h | "")
        usage
        ;;
    *)
        [ "$#" -le 2 ] || usage
        source="$1"
        if [ "$#" -eq 2 ]; then
            archive="$2"
        else
            base="$(basename -- "$source")"
            archive="${base}_packed_$(date +%F).7z"
        fi
        case "$archive" in
            *.7z) ;;
            *) archive="${archive}.7z" ;;
        esac
        pack "$source" "$archive"
        ;;
esac
