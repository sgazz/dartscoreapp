# Version 1 API

Use [the exported OpenAPI schema](../shared/openapi.json). Local documentation is /docs on the development API. Production Caddy only forwards /api/v1/. Send X-Dart-Client with value 1 for writes. Base URL ends with /api/v1/.

- POST auth/register or auth/login with name, password and optional UUID device. Save the returned account and session UUIDs. Browsers use cookies. Native requests without Origin use X-Native set to 1 and Bearer access tokens.
- GET profiles returns latest nondeleted profile payloads. GET matches lists recent live states. GET statistics returns the last 100 completed server games with player totals, not imported history.
- POST matches with {"names":["Ana","Marko"],"game":501,"doubleOut":true,"legs":2,"sets":1}. Use the response matchId and revision. GET matches/{id}/live retrieves the confirmed state.
- POST matches/{id}/events with {"op":"<unique UUID>","base":1,"action":{"kind":"dart","value":20,"multiplier":3}}. Reuse the operation UUID for retries. A 409 requires reloading the snapshot. A 403 requires a permission check. Never replay under a different identity.
- GET workspaces lists available workspaces. X-Workspace selects a UUID. The personal workspace defaults to the account UUID.
