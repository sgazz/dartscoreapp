# MiniHub sync

The Apple settings screen opens an isolated replica under Application Support/MiniHub-v2. The key includes the server origin and account UUID. Files are excluded from device backup. The old v1 journal stays in place and is never automatically uploaded or discarded. Keep it for separate reconciliation if earlier builds contain unsent operations.

1. Sign into a test account. Choose **Sinhronizuj** to pull current changes. Choose **Uključi pozadinsku sinhronizaciju** for persistent, account-specific refresh. The foreground loop backs off from 20 to 300 seconds.
2. To stage a copy, select an existing DartScore v1 plist, verify the server and account in the confirmation dialog, then confirm. The importer reads that file only. It supports profiles, matches, mode results, career records, attachments, cards, settings, setup, saved game and cup. No files are imported automatically. Missing records never imply deletion.
3. Open **Zapisi i konflikti** to inspect both versions, rename a profile, or explicitly stage a MiniHub deletion. Sync again to send staged changes. The next import is blocked while outstanding edits remain.
4. Export the last synchronized state to a new, private plist. Export rejects unresolved edits, invalid attachments, mismatched record IDs and multiple competing singleton records. A workspace without settings gets default preferences for the backup format. Exported files are unencrypted. Never run the separate restore function against a real store during preview.

The existing app and iCloud stores operate independently. The replica receives edits and tombstones, but the game stores do not consume them. Apple gameplay frames remain a separate live display channel. The separate **Šalji nove rezultate** consent covers newly completed local games only. Older history requires an explicitly selected backup. No automatic cutover is included.

## Protocol

Pull GET /api/v1/sync?after=N in contiguous pages of up to 100. Persist a complete page and cursor atomically. POST /api/v1/sync accepts batches of 1–250 records. Each write includes kind, id, base, op and payload. JSON null means tombstone. The clients send independent records individually so one stale write does not block unrelated records. Pull again after writing, even on 409. Only advance the cursor using returned rows. Do not use the push watermark to skip unseen changes.

Each record needs to fit within the gateway request limit. Apple currently holds the full replica and decision history in memory. Test with synthetic large archives before onboarding. The replica is local application data, not an encrypted archive.

## Background operation

Both switches default to off. Enabling background refresh resumes only for the saved server, user and account UUID. Enabling future result sharing separately includes player names, profile IDs and recorded statistics. New completed X01 games and newly accepted ModeResults enter the replica queue. Neither cloud merges, history imports, abandoned X01 games nor relaunched stores enqueue results. If disconnected at launch, the matching account can queue new results locally before the connection returns. A failed disk write is reported in the MiniHub status. Disabling sharing stops new submissions. Already staged changes remain queued. Signing out cancels scheduling and clears both permissions.

The iOS and iPadOS target registers Gazza.Dart-Counter.minihub.refresh for app refresh. The request uses an earliest start 15 minutes after submission. Actual wakeups depend on the OS. The existing device-only Keychain setting requires an unlocked device for credential renewal. A locked device, disabled background refresh, an unreachable LAN, expiration or revoked credentials may delay sync. Reopen the app on the trusted LAN to retry and check the queue. On macOS the loop operates while the app is running and resumes on launch. No external login service is installed.
