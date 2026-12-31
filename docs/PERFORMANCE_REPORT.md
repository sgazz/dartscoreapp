# Local latency

web-scoreboard/latency.mjs measured elapsed time from submitting each of 50 serial single-dart operations to matching DOM scores in two headless Chromium contexts. Four players, 1280 × 720 displays, local HTTP and WebSocket, one Uvicorn worker, PostgreSQL 14.18 on the same Mac. Median 16 ms, p95 17 ms, maximum 19 ms. Browser input timing, pixels on a television, Wi-Fi, TLS, cold start, long-running memory stability and production capacity are unverified.
