# Migration rehearsal

Export the existing Apple LocalBackup version 1 to a protected location. Keep iCloud active. Export is unencrypted. Use a synthetic backup during development.

    python scripts/migrate.py test.plist
    python scripts/migrate.py test.plist --server https://TEST-HOST --name TEST-USER

The first command only inventories local records. The second logs in to compare against the personal workspace without uploading data. It creates and revokes a session. The --apply option explicitly inserts batches and reads back the result. A conflict stops the process. Repeating an interrupted run compares the current workspace again. Existing UUIDs remain stable. Binary fields use base64 and dates use seconds since 2001 for Swift compatibility.

No live cutover is authorized. Before any production write, validate archive completeness, take and verify an encrypted database backup, rehearse rollback and confirm account ownership. The importer does not modify iCloud. Restore the prior database in isolation if reconciliation fails. Large attachments may exceed the gateway request limit. External media storage and restoration of all migrated domains to apps are pending.
