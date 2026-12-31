# Local verification

- Swift Apple baseline and integration build. Mac compilation without signing passed. The simulator suite passed 39 tests in 4 suites after the changes. The simulator logged unavailable iCloud entitlements. This does not test iCloud.
- PostgreSQL 14.18 on a private Unix socket, schema dc002. Eleven backend tests passed. The Starlette test client emitted an httpx deprecation warning.
- Swift CheckoutTable generated 507 cases. All agreed. Tested 180, 140 and 100 scoring bands, first-nine calculation, undo, bust, mirror order, handover and session revocation.
- Two Chromium contexts tested pairing, scoring, checkout, leg completion and revocation. Eight other mode fixtures rendered. Browser reconnection and scoreboard refresh passed. No physical televisions, Apple LAN connections, Android devices or server restarts tested.
- Encrypted age pg_dump restored to a new local database. Accounts, matches, changes and events compared by deterministic row digest. Session access expired in the drill. The drill was repeated on dc002 with 23 matches and also verified audit_log. Synthetic plist import passed dry run, repeated import and conflict refusal.
- No live data or production backups used. PostgreSQL 17 containers and Linux packages remain unverified.
