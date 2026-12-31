# Sync protocol

```mermaid
flowchart LR
  Local --> Journal --> Push
  Push -->|confirmed| Pull
  Push -->|409| Review
  Pull --> Import --> Cursor
```

POST sync accepts batches of 1–250 changes with op, base, kind, id and payload. The workspace row serializes sequence allocation. GET sync?after=N returns up to 100 ascending rows. Advance to the last successfully imported seq. Never use the push watermark to skip unseen changes.

Apple currently discovers new profile, match and mode IDs during explicitly enabled sync. The journal is scoped to origin and account. A saved batch retries with its original IDs. The automatic loop runs only during the connected session. It does not run while the OS suspends the app. New records enter existing stores and can propagate to iCloud. The bridge does not apply remote edits or deletions. Do not treat this as a completed cutover.
