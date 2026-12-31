# Implementation status

Development preview. Baseline ce453dd. Commits below identify local work and evidence. No public push, no live users migrated, no iCloud cutover.

| Phase | Status | Implementation and evidence | Next verification or dependency |
|---|---|---|---|
|01 Discovery|Verified locally|3b2db55, docs and baseline, 39 tests|Operator must confirm server details|
|02 Infrastructure|Partial|eb81405, backend/migrations dc001 and dc002 applied locally, Compose config parsed|Build images on approved Docker host|
|03 Identity|Partial|02d0635 and aad920b, backend/main.py, login, refresh, devices, password, roles, workspace tests|Recovery, invitation UX, account export/deletion and audit review|
|04 Central data|Partial|Changes, match snapshots and events persisted in PostgreSQL|Normalize domain records, private media service, full career and tournament CRUD|
|05 Rules|Partial|backend/game.py, Swift parity for 507 checkout cases, scoring bands tested|Complete historical analytics parity including all modes|
|06 Sync|Partial|57bc85f, MiniHub.swift, file outbox for new profiles, history, training and mode results|Updates, tombstones on Apple, full offline conflicts, background retry and platform tests|
|07 Live engine|Partial|02d0635 and aad920b, controller commands, handover, snapshots, isolation|Offline branches, event replay, cross-worker delivery|
|08 Apple|Partial|57bc85f, 80c28f2, macOS build and 39 iOS tests|Physical phone, Watch bridge, Keychain, pairing and TLS|
|09 TV|Partial|fae063e, web-scoreboard/src, six desktop Chromium sizes|Old browsers, kiosk and actual TV|
|10 Pairing|Partial|Pair, replay denial, revocation, 2 displays tested|Physical QR capture, persistent management|
|11 X01|Partial|Controller and display, visits, checkout and leg in browser|Full multi-set and bot display matrix|
|12 Checkout|Verified locally|shared/checkout.txt, SVG at 170, 110 and 50|Physical distance and accessibility|
|13 Other modes|Partial|80c28f2 and 5f599c2, Swift frames, 8 browser fixtures|End-to-end device gameplay and complete tournament details|
|14 Remote settings|Partial|Mode, language, safe area, scaling and checkout toggles in web preview|Complete Apple settings, sound, avatars, timers|
|15 Results|Partial|X01 completion, player totals, rematch action|Detailed trends, timed results, full celebrations|
|16 Backup|Partial|eb81405, infrastructure/backup.py, isolated encrypted restore drill|Retention, separate storage, scheduled production restore drill|
|17 Migration|Requires authorization|5f599c2, scripts/migrate.py, synthetic v1 plist read-back, idempotence, conflict stop|Real dry run, backup, rollback rehearsal and explicit cutover|
|18 SDKs|Partial|aad920b, shared/openapi.json and client drafts, TypeScript compiled|Build Kotlin SDK, contract generation and fuller preview|
|19 Verification|Partial|docs/TEST_REPORT.md|Full regression, devices, soak and recovery tests|
|20 Deployment|Blocked|Compose service discovery passed on MiniHub|Docker operator, TLS configuration, secrets and backup destination|
|21 Documentation|Partial|README and docs|Record actual endpoints and remaining device results after deployment|

Resume with git status and the test report. Continue using test accounts only.

Runtime staging commit aad920b, private directory dartcounter-stage.U35zrJXK. Development server verified over loopback at port 18731, schema dc002. This ephemeral server is not a MiniHub deployment.
