# MiniHub deployment

Source staging only. The host validated the Compose model but did not build or run containers. No verified live LAN URL exists. Runtime staging for commit aad920b is in the operator's private directory dartcounter-stage.U35zrJXK. The earlier stage is obsolete. Do not run both.

1. An authorized Docker operator must check the Compose project name, container names, private networks, backup mount, TLS trust and selected LAN port before launch. Do not reuse the existing PostgreSQL on 5432.
2. Copy .env.example to a private .env outside Git. Use a random URL-safe DB_PASSWORD. Set LAN_IP to the approved private bind address and HTTPS_PORT to a free port. ORIGIN must exactly match the browser origin with scheme and nonstandard port, without a path.
3. Mount a dedicated TLS_DIR containing fullchain.pem and privkey.pem for that hostname. Devices must trust the issuer. Set BACKUP_DIR to a dedicated writable directory. AGE_RECIPIENT is a public age X25519 recipient. Keep its identity offline.
4. From the staging root validate and launch only after authorization in an isolated test network.

       docker compose --env-file .env -f infrastructure/docker-compose.yml config --services
       docker compose --env-file .env -f infrastructure/docker-compose.yml up -d --build
       docker compose --env-file .env -f infrastructure/docker-compose.yml ps

5. Check HTTPS /api/v1/health for dc002, /darts/ and /darts/?controller. Verify pairing in two isolated browsers and test an encrypted restore before onboarding accounts. Do not expose public ports. For rollback stop this Compose project without deleting volumes.

The single API worker wakes displays after transactions. Do not scale workers without cross-process notifications. Caddy proxies the API and serves the compiled assets. Backups run in a separate service. See [Compose health ordering](https://docs.docker.com/compose/how-tos/startup-order/).
