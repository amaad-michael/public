#!/bin/bash
# dev_server_backup_sanitized-v1.0.sh
#
# Nightly dev-server backup: one mysqldump per database plus one tar
# per web root, gzip -9, timestamped filenames, written to a backup
# directory on an NFS mount. Start and end times are echoed for the
# cron log.
#
# Sanitized rewrite (2026-10-17) of an employer-era original that
# carried inline plaintext passwords and real database names. The
# original was trashed the same day. All site-specific values are
# configuration below; the password comes from the environment and
# is never written in this file or passed on the command line.

set -euo pipefail

# Configuration — override any of these from the environment.
DB_USER="${DB_USER:-backup}"
BACKUP_DIR="${BACKUP_DIR:-/mnt/nfsbackup/local-backups}"
WEB_BASE="${WEB_BASE:-/mnt/nfsbackup}"

# Databases to dump (generic example names — replace with your own).
DATABASES=(
    app_prod
    app_dev
    crm
    lms
    warehouse
    reporting
)

# Web roots to archive, relative to WEB_BASE (generic example names).
WEB_ROOTS=(
    site_a
    site_b
    site_c
)

# The password is read from the environment only. MYSQL_PWD keeps it
# out of the process list, unlike the original's inline -p flag.
if [[ -z "${DB_PASSWORD:-}" ]]; then
    echo "ERROR: DB_PASSWORD is not set in the environment" >&2
    exit 1
fi
export MYSQL_PWD="$DB_PASSWORD"

DUMP_OPTS=(--add-drop-table --complete-insert --disable-keys --insert-ignore)

mkdir -p "$BACKUP_DIR"

echo 'start time'
date

for db in "${DATABASES[@]}"; do
    mysqldump -u"$DB_USER" "${DUMP_OPTS[@]}" "$db" | gzip -9 -c > "$BACKUP_DIR/${db}-db-$(date +%F)_$(date +%s).gz"
done

for root in "${WEB_ROOTS[@]}"; do
    tar --exclude '/*/sessions/*' --exclude '.git*' -czf "$BACKUP_DIR/${root}-web_$(date +%F)_$(date +%s).tgz" -C "$WEB_BASE" "$root"
done

echo 'end time'
date

# Variant kept from the original: a database that needs different
# credentials gets its own line with its own environment variable.
# mysqldump -u"$ALT_DB_USER" with MYSQL_PWD="$ALT_DB_PASSWORD" follows
# the same pattern as the loop above.
