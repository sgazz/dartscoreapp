# Live state

```mermaid
sequenceDiagram
 Controller->>API: Action with op and base
 API->>PostgreSQL: Commit event and snapshot
 API-->>TV: Authoritative snapshot
 TV->>API: GET screen after reconnect
```

Server-command matches store ordered events with previous state for undo. Apple mirrors use PUT mirror/{id}/{sequence} and accept newer frames from the same session. Read-only display access never permits scoring. Snapshot ordering is per match. A handover requires the current revision, an owner or admin role and a takeover action. Existing controller writes are rejected after takeover.
