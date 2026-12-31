# Recovery drill

Use libpq environment variables pointing at an isolated PostgreSQL cluster and install pyrage 1.4.0. Store the age secret separately. Set AGE_RECIPIENT to the public key for backup. Only supply AGE_IDENTITY_FILE to the offline recovery process.

    python infrastructure/backup.py backup /private/backup-directory
    python infrastructure/backup.py restore-test /private/backup-directory/NAME.dump.age

The drill verifies the checksum, authenticates and decrypts the age archive, creates a new randomly named database and expires restored sessions. It never replaces the source. Allow enough private temporary space for the dump. Test only trusted archives in an isolated cluster. Compare row counts and deterministic digests before cutover.

Scheduled backups run daily. No automatic deletion. External replication, retention rotation, configuration and future external media backups are pending.
