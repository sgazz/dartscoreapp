# Recovery drill

Use libpq environment variables pointing at an isolated PostgreSQL cluster and install pyrage 1.4.0. Store the age secret separately. Set AGE_RECIPIENT to the public key for backup. Only supply AGE_IDENTITY_FILE to the offline recovery process.

    python infrastructure/backup.py backup /private/backup-directory
    python infrastructure/backup.py restore-test /private/backup-directory/NAME.dump.age

The drill verifies the checksum, authenticates and decrypts the age archive, creates a new randomly named database and expires restored sessions. It never replaces the source. Allow enough private temporary space for the dump. Test only trusted archives in an isolated cluster. Compare row counts and deterministic digests before cutover.

Scheduled backups run daily. No automatic deletion. External replication, retention rotation, configuration and future external media backups are pending.

## Non-destructive check

Run from the repository root with Python 3.11 or later. Only the encrypted dumps and their SHA-256 manifests are needed.

    python3 scripts/backup_check.py /path/to/backups --max-hours 36
    python3 scripts/backup_check.py /path/to/backups --mirror /independent/mounted/archive

The default check only reads. A failing exit status means there is no recent verified archive, or at least one verification or copy failed. Matching checksums detect accidental corruption. They do not authenticate an archive or prove it can be restored. Optional mirroring requires a trusted filesystem supporting hard links. Existing files stay untouched. Interrupted partial pairs need manual inspection. No retention deletion or scheduled replication is enabled.
