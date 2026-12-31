# MiniHub LAN preview

The live preview started on 2026-12-31 in ~/minihub/stacks/dartcounter. Use [TV](https://192.168.2.2:8443/darts/), [controller](https://192.168.2.2:8443/darts/?controller) or the Apple server origin https://192.168.2.2:8443. Only port 8443 is published on that LAN address. Registration is available to LAN clients. Use synthetic accounts until enrollment, recovery and sync review are complete.

The private issuer certificate MiniHub.crt has SHA-256 fingerprint DA:E6:A3:67:98:58:26:C8:FD:1A:70:B2:49:72:2C:5E:6A:E4:33:9E:EA:C1:D3:0E:59:F6:19:9C:5F:39:3C:CD. The server leaf expires 2027-12-26 UTC. Verify the fingerprint before trusting the issuer on individual clients. Keep the IP reserved and renew before expiry. No trust store was modified. For a TV without private CA support use a trusted browser on a computer via HDMI.

The server uses infrastructure/local.yml with backend/Offline because PyPI timed out. Run from the deployment root.

    docker compose --env-file .env -f infrastructure/local.yml ps
    docker compose --env-file .env -f infrastructure/local.yml stop
    docker compose --env-file .env -f infrastructure/local.yml up -d --wait

To rebuild offline, prepare the following on a connected build host and transfer only the wheels, compiled assets and reviewed runtime sources. Preserve the server secrets, volumes, TLS keys and backup directory.

    python3 -m pip download --only-binary=:all: --platform manylinux_2_28_x86_64 --platform manylinux_2_17_x86_64 --platform manylinux2014_x86_64 --python-version 312 --implementation cp -r backend/requirements.txt pyrage==1.4.0 -d wheels
    (cd web-scoreboard && npm ci && npm run build)
    mkdir -p offline/dist
    cp -R web-scoreboard/dist/. offline/dist/
    sed 's|backend/Dockerfile|backend/Offline|g' infrastructure/docker-compose.yml >infrastructure/local.yml
    docker compose --env-file .env -f infrastructure/local.yml build

The backup container encrypts a dump on startup and every 24 hours. The recovery identity is stored only on the deployment Mac in ~/.config/dartcounter/restore.agekey. Protect it separately offline. A verified encrypted copy is under ~/.config/dartcounter/recovery. The server retains dumps without automatic deletion. Monitor disk usage and arrange independent storage before cutover.

## Fresh installation with registry access

1. An authorized Docker operator must check the Compose project name, container names, private networks, backup mount, TLS trust and selected LAN port before launch. Do not reuse the existing PostgreSQL on 5432.
2. Copy .env.example to a private .env outside Git. Use a random URL-safe DB_PASSWORD. Set LAN_IP to the approved private bind address and HTTPS_PORT to a free port. ORIGIN must exactly match the browser origin with scheme and nonstandard port, without a path.
3. Mount a dedicated TLS_DIR containing fullchain.pem and privkey.pem for that hostname. Devices must trust the issuer. Set BACKUP_DIR to a dedicated writable directory. AGE_RECIPIENT is a public age X25519 recipient. Keep its identity offline.
4. From the staging root validate and launch only after authorization in an isolated test network.

       docker compose --env-file .env -f infrastructure/docker-compose.yml config --services
       docker compose --env-file .env -f infrastructure/docker-compose.yml up -d --build
       docker compose --env-file .env -f infrastructure/docker-compose.yml ps

5. Check HTTPS /api/v1/health for dc002, /darts/ and /darts/?controller. Verify pairing in two isolated browsers and test an encrypted restore before onboarding accounts. Do not expose public ports. For rollback stop this Compose project without deleting volumes.

The single API worker wakes displays after transactions. Do not scale workers without cross-process notifications. Caddy proxies the API and serves the compiled assets. Backups run in a separate service. See [Compose health ordering](https://docs.docker.com/compose/how-tos/startup-order/).

The replay API and controller were deployed without schema changes. On the MiniHub host, offline/replay.n1Fb9arB retains previous.py and the previous web assets in previous/. Rebuild only the API and scoreboard if rolling back. The installed JavaScript asset index-1KzqH4qQ.js was compared byte-for-byte over trusted HTTPS. The older staged web source on the host is not the build input. Use the Git branch for subsequent builds.

The statistics deployment retains the preceding API main module and web assets under offline/statistics.wk6bkEu4. Its new API module is backend/analytics.py. The served index-pOLiyEU2.js matched the tested file byte for byte. Anonymous statistics access returned HTTP 401. Schema dc002 remained in use. Only the API and web containers were recreated.

The hit-map release retains the previous API files in offline/maps.UexQve6x/old-api and the preceding static site in offline/maps.UexQve6x/previous. The served index-BPXB3Ied.js matched the tested bundle. Anonymous mode statistics returned HTTP 401. The API health response remained dc002. The database and backup containers continued running throughout.

The in-game statistics release retains the previous API files and static assets under offline/live.QLr5Xcva/old-api and offline/live.QLr5Xcva/previous. Only dartcounter-api and dartcounter-scoreboard were rebuilt. The served HTML, index-DtqYLsX6.js and index-uWvfcu_h.css matched the tested build over trusted HTTPS. Health reported dc002 and anonymous statistics returned HTTP 401.
