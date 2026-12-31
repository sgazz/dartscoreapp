# Live state

```mermaid
sequenceDiagram
 Controller->>API: Action with op and base
 API->>PostgreSQL: Commit event and snapshot
 API-->>TV: Authoritative snapshot
 TV->>API: GET screen after reconnect
```

Server-command matches store ordered events with previous state for undo. Apple mirrors use PUT mirror/{id}/{sequence} and accept newer frames from the same session. Read-only display access never permits scoring. Snapshot ordering is per match. A handover requires the current revision, an owner or admin role and a takeover action. Existing controller writes are rejected after takeover.

The replay view uses GET /api/v1/matches/{mid}/revisions/{revision}. Revision 1 is the initial state. A historical revision reads the next event's before_state. Apple mirrors reject replay because frame sequences can skip states.

POST /api/v1/matches/{mid}/revisions/{revision}/branch accepts a new match UUID in the id field. An active or paused position becomes a separate practice match at revision 1. Retrying with the same ID and parent is safe for the same controller. Undo stops at the branch boundary. Pairings remain on the original match. Practice results are excluded from web statistics.
