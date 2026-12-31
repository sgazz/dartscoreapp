# Implementation status

01 Verified local baseline at ce453dd. Mac build and 39 simulator tests passed. Server inventory partial.
02–21 Pending. No server changes or live migration.

02–07 In progress. PostgreSQL schema dc001, account sessions, revision log, X01 commands, read-only display pairing and WebSocket snapshots in backend/. Local 4 tests passed including 507 checkout combinations from Swift, duplicate operations, deletion, isolation, undo and completion. No production migration.

09–12 Partial. Browser controller and web-scoreboard built. Pairing, 6 viewport checks, 170 → 110 → 50, leg and revocation passed in two isolated Chromium contexts. Physical TVs untested.

08 and 14 Partial. Apple X01 output is a versioned read-only mirror, separate from server-command matches. Sign-in and explicit profile/history/mode insertion in MiniHub.swift. User-initiated session sync only, no updates/deletions propagated into iCloud. Mac build and iOS 39 tests passed. API suite now 6 tests. Apple physical pairing pending.
