# MiniHub sync

The Apple settings screen opens an isolated replica under Application Support/MiniHub-v2. The key includes the server origin and account UUID. Files are excluded from device backup. The old v1 journal stays in place and is never automatically uploaded or discarded. Keep it for separate reconciliation if earlier builds contain unsent operations.

1. Sign into a test account. Choose **Sinhronizuj** to pull current changes. Automatic sync runs only during an enabled session, with retries from 20 to 300 seconds.
2. To stage a copy, select an existing DartScore v1 plist, verify the server and account in the confirmation dialog, then confirm. The importer reads that file only. It supports profiles, matches, mode results, career records, attachments, cards, settings, setup, saved game and cup. No files are imported automatically. Missing records never imply deletion.
3. Open **Zapisi i konflikti** to inspect both versions, rename a profile, or explicitly stage a MiniHub deletion. Sync again to send staged changes. The next import is blocked while outstanding edits remain.
4. Export the last synchronized state to a new, private plist. Export rejects unresolved edits, invalid attachments, mismatched record IDs and multiple competing singleton records. A workspace without settings gets default preferences for the backup format. Exported files are unencrypted. Never run the separate restore function against a real store during preview.

The existing app and iCloud stores operate independently. The replica receives edits and tombstones, but the game stores do not consume them. Apple gameplay frames remain a separate live display channel. New local history requires another explicitly selected backup. No automatic cutover is included.

## Protocol

Pull GET /api/v1/sync?after=N in contiguous pages of up to 100. Persist a complete page and cursor atomically. POST /api/v1/sync accepts batches of 1–250 records. Each write includes kind, id, base, op and payload. JSON null means tombstone. The clients send independent records individually so one stale write does not block unrelated records. Pull again after writing, even on 409. Only advance the cursor using returned rows. Do not use the push watermark to skip unseen changes.

Each record needs to fit within the gateway request limit. Apple currently holds the full replica and decision history in memory. Test with synthetic large archives before onboarding. The replica is local application data, not an encrypted archive.
