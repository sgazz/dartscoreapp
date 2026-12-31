# PostgreSQL

Use alembic -c backend/alembic.ini upgrade head against the intended new database. dc001 creates identity, live games, pairing, operations and rate limits. dc002 adds action audit records and indexes. No destructive downgrade is provided. Restore a verified copy into a fresh database for rollback.

```mermaid
erDiagram
 accounts ||--o{ sessions : owns
 accounts ||--o{ members : joins
 spaces ||--o{ members : includes
 spaces ||--o{ matches : isolates
 spaces ||--o{ changes : orders
 matches ||--o{ events : records
 matches ||--o{ displays : broadcasts
```

The current changes table uses versioned JSONB payloads for cross-platform exchange. It is not yet the full relational player, attachment, leg, visit and career schema.
