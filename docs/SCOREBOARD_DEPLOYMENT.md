# Scoreboard hosting

Use [the deployment procedure](MINIHUB_DEPLOYMENT.md). Build web-scoreboard with npm ci and npm run build. Vite emits assets for /darts/. The final Caddy image serves these assets and proxies /api/v1/ including WebSockets. Route the QR URL and API to the same trusted origin. Do not deploy the local HTTP demo on a LAN.
