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

## Isolated replica and replay verification

- Apple simulator passed 47 tests across seven suites. The macOS target built without signing. New tests cover edit conflicts, stale decisions, durable deletion, tombstone import, independent edits, immutable results, export validation, attachment integrity and pending operation preservation. No Apple installation was connected to the live server.
- A fresh local PostgreSQL database passed 14 backend tests with a Starlette deprecation warning. Concurrent writers returned one success and one 409. Paging covered 105 initial records, intervening writes, atomic batch rollback, retries, account isolation and replay branches.
- Two Chromium contexts completed create, rename, conflict, explicit rebase and delete. A separate replay test with a fresh local API confirmed the original still held 481 points after the practice fork. The scoreboard regression covered six viewports, checkout, pairing and revocation. Eight additional mode fixtures rendered.
- Maven compiled the Retrofit contract and passed three JVM tests on JDK 21. No Android runtime or physical TV was exercised.
- Live checks used only health, static assets and an unauthenticated replay request which returned 401. No production account or match was created for these tests.

## Background refresh and statistics

The unsigned macOS build passed. Swift Testing ran 51 tests in nine suites on the iPad simulator. Tests checked the packaged background mode and identifier, consent isolation across account and server changes, report decoding and the completion callback for all nine modes. Synthetic merges, duplicate submissions and store reloads did not trigger extra callbacks. OS wake timing, locked-device renewal and signed physical device operation are unverified.

A fresh PostgreSQL test database passed 17 backend tests with the existing Starlette warning. Fixtures covered ten categories, profile identity, weighted metrics, trends, periods, tombstones, abandoned games, checkout target 170 and workspace isolation. Chromium passed mobile statistics, replay, checkout, pairing, revocation, six viewports and profile conflicts. The replay test waits for the loaded match options. The Kotlin suite passed four JVM tests and strict TypeScript checking passed. LAN checks used anonymous requests and asset comparison only.

## Maps and television controls

The unsigned macOS build passed. Swift Testing passed 52 tests on the simulator, including bull, miss and ring filtering. A fresh PostgreSQL database passed 19 backend tests including historical head traversal, cross-workspace isolation, live undo and mixed aggregate visits. Four Kotlin JVM tests passed and the TypeScript client type-checked.

Chromium exercised a synthetic 501 game with a 180, an aggregate visit and a 170 checkout. The final filtered report contained five T20 and one inner bull. The test checked fullscreen where available, a simulated wake lock, clock visibility, disabled score animations, oscillator counts across WebSocket reconnection, and checkout priority. It also covered the mobile target matrix. Replay, pairing, six display sizes, conflict handling and eight additional mode fixtures passed. Actual TV speakers, hardware wake locks and physical LAN clients remain unverified.

Two synthetic backup checks passed. A read-only check on MiniHub verified one matching encrypted dump and checksum, without decrypting it.
