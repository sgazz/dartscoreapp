# Conflict behavior

```mermaid
flowchart TD
 Write --> Same{Same operation?}
 Same -->|yes| VerifyPayload
 Same -->|no| Revision{Expected base?}
 Revision -->|no| Conflict
 Revision -->|yes| Commit
 Conflict --> PreserveLocal
```

The server rejects stale writes, duplicate UUIDs with changed content and changes to completed imported matches. A null payload is a tombstone. Apple batch conflict resolution remains manual. Do not clear the journal or force overwrite. Export both sources first. A controller takeover invalidates previous display subscriptions. Preserving divergent offline game branches still needs implementation.
