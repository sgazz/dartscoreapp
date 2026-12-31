# Implementation status

Development preview. Baseline ce453dd. Commits below identify local work and evidence. No public push, no live users migrated, no iCloud cutover.

| Phase | Status | Implementation and evidence | Next verification or dependency |
|---|---|---|---|
|01 Discovery|Verified locally|3b2db55, docs and baseline, 39 tests|Docker access confirmed|
|02 Infrastructure|Partial|eb81405, backend/migrations dc001 and dc002 applied locally, Compose config parsed|Offline build deployed on MiniHub|
|03 Identity|Partial|02d0635 and aad920b, backend/main.py, login, refresh, devices, password, roles, workspace tests|Recovery, invitation UX, account export/deletion and audit review|
|04 Central data|Partial|Changes, match snapshots and events persisted in PostgreSQL|Normalize domain records, private media service, full career and tournament CRUD|
|05 Rules|Partial|backend/game.py, Swift parity for 507 checkout cases, scoring bands tested|Ten-category reporting verified on synthetic fixtures. X01 bed maps and historical undo traversal verified. Large-history performance pending|
|06 Sync|Partial|Isolated Apple replica, 10 plist domains, revision review, tombstones, browser and JVM tests|Optional future results and background scheduling implemented. Physical wakeups and large media still pending|
|07 Live engine|Partial|02d0635 and aad920b, controller commands, handover, snapshots, isolation|Historical replay and practice forks implemented. Offline event reconciliation and cross-worker delivery pending|
|08 Apple|Partial|57bc85f, 80c28f2, macOS build and simulator regression|Physical phone, Watch bridge, Keychain, pairing and TLS|
|09 TV|Partial|fae063e, web-scoreboard/src, six desktop Chromium sizes|Fullscreen, local clock and wake request added. Old browsers and hardware TV tests pending|
|10 Pairing|Partial|Pair, replay denial, revocation, 2 displays tested|Physical QR capture, persistent management|
|11 X01|Partial|Controller and display, visits, checkout and leg in browser|Full multi-set and bot display matrix|
|12 Checkout|Verified locally|shared/checkout.txt, SVG at 170, 110 and 50|Physical distance and accessibility|
|13 Other modes|Partial|80c28f2 and 5f599c2, Swift frames, 8 browser fixtures|End-to-end device gameplay and complete tournament details|
|14 Remote settings|Partial|Mode, language, safe area, scaling and checkout toggles in web preview|Apple scale, margins, route and board controls implemented. Optional sound, clock, hit map and motion controls added. Avatars and timed play pending|
|15 Results|Partial|X01 completion, player totals, rematch and controller overview|20-value trends and comparison windows implemented. Timed results and celebrations pending|
|16 Backup|Partial|eb81405, infrastructure/backup.py, isolated encrypted restore drill|Checksum audit and append-only mirroring implemented. Independent storage, scheduling and retention pending|
|17 Migration|Requires authorization|5f599c2, scripts/migrate.py, synthetic v1 plist read-back, idempotence, conflict stop|Real dry run, backup, rollback rehearsal and explicit cutover|
|18 SDKs|Partial|aad920b, shared/openapi.json and client drafts, TypeScript compiled|Kotlin JVM tests passed. Android runtime integration and contract generation pending|
|19 Verification|Partial|docs/TEST_REPORT.md|Full regression, devices, soak and recovery tests|
|20 Deployment|LAN preview running|API dc002, TV, dedicated database and encrypted backup verified|Client trust, real devices, independent backup storage and hardening|
|21 Documentation|Partial|README and docs|Physical device results pending|

Resume with git status and the test report. Continue using test accounts only.

See [LAN deployment](MINIHUB_DEPLOYMENT.md) for live URLs, offline build procedure and recovery details.
