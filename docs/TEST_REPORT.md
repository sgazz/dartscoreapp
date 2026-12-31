# Local verification

- Swift Apple baseline and integration build. Mac compilation without signing passed. The simulator suite passed 39 tests in 4 suites after the changes. The simulator logged unavailable iCloud entitlements. This does not test iCloud.
- PostgreSQL 14.18 on a private Unix socket, schema dc002. Eleven backend tests passed. The Starlette test client emitted an httpx deprecation warning.
- Swift CheckoutTable generated 507 cases. All agreed. Tested 180, 140 and 100 scoring bands, first-nine calculation, undo, bust, mirror order, handover and session revocation.
- Two Chromium contexts tested pairing, scoring, checkout, leg completion and revocation. Eight other mode fixtures rendered. Browser reconnection and scoreboard refresh passed. No physical televisions, Apple LAN connections, Android devices or server restarts tested.
- Encrypted age pg_dump restored to a new local database. Accounts, matches, changes and events compared by deterministic row digest. Session access expired in the drill. The drill was repeated on dc002 with 23 matches and also verified audit_log. Synthetic plist import passed dry run, repeated import and conflict refusal.
- No live data or production backups used. PostgreSQL 17 containers and Linux packages remain unverified.

## MiniHub LAN on 2026-12-31

Verified TLS with a dedicated CA file, health dc002 and the TV HTML on port 8443. In an isolated dartcheck project on 18443 the LAN test exercised registration, TV pairing, controller isolation, WSS revisions 2 through 6, 170/110/50 checkout routes, completion and revocation. The test project was stopped afterward. Run scripts/lan_check.py with the CA path and --isolated-dartcheck only while the isolated stack is running.

Verified SHA-256 of the first encrypted dump and decrypted it on the Mac. Streamed it into a separate drill01 database in dartcheck. Restored schema dc002 and zero matches as expected before onboarding. A populated production recovery rehearsal remains outstanding.

Linux container regression against the isolated dartcheck database passed all 11 tests with one Starlette TestClient deprecation warning. The suite used read-only source, script and fixture mounts. macOS built successfully and iOS Swift Testing passed 39 tests across four suites. No physical device run was performed.
