# scripts/backups

Backup tooling: a manifest integrity tool (the primary backup
checker, with its guide and an Ansible form) and one nightly
dev-server backup script.

## backup_integrity_tool-v1.sh

SHA-256 manifest generation and verification for a backup
directory:

```bash
./backup_integrity_tool-v1.sh generate /mnt/backup/infrastructure
./backup_integrity_tool-v1.sh verify /mnt/backup/infrastructure
```

- `generate` hashes every regular file under the target into
  `manifest-YYYYMM.sha256` at the target's root, excluding
  the manifests themselves.
- `verify` locates the most recent `manifest-*.sha256` at the
  target's root and re-checks the tree against it.

The full guide is `backup_integrity_tool_guide-v1.1.md`. The
Ansible form of the same tool is
`ansible/playbooks/backups/backup_integrity.yml`: it runs the
identical pipeline, so a manifest from either form verifies
under the other with `sha256sum -c`.

## dev_server_backup_sanitized-v1.0.sh

Nightly dev-server backup: one `mysqldump` per database plus
one tar per web root, gzip -9, timestamped filenames, written
to a backup directory on an NFS mount. Start and end times are
echoed for the cron log.

It is the sanitized rewrite (2026-10-17) of an employer-era
original that carried inline plaintext passwords and real
database names; the original was trashed the same day. All
site-specific values (database user, backup directory, web
base, the database and web-root lists) are configuration at
the top of the script, overridable from the environment. The
database password comes from the environment only, via
`MYSQL_PWD`, and is never written in the file or passed on
the command line. The shipped database and web-root names are
generic examples, to be replaced with real ones on the host
that runs it.
