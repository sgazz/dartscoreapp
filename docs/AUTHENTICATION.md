# Sessions

```mermaid
sequenceDiagram
 Client->>API: POST auth/login over TLS
 API->>DB: Verify Argon2id and store token digests
 API-->>Client: Short access and rotating refresh credentials
 Client->>API: POST sessions/refresh
 API-->>Client: Replace both credentials
```

The access lifetime is 15 minutes. The session deadline is 30 days. Native clients present the current refresh value in X-Refresh with X-Native set to 1. Serialize refresh requests. DELETE devices/{session} revokes an owned session and displays. POST users/password changes credentials and expires sessions. A lost password currently requires an operator procedure that has not been implemented.
