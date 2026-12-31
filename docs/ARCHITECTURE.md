# MiniHub architecture

Apple continues to save locally. The server accepts versioned writes and publishes confirmed snapshots to read-only paired displays. Local backup import is opt-in. Keep iCloud as the existing authority until explicit cutover.

```mermaid
flowchart LR
  Watch --> Phone
  Phone --> API
  Mac --> API
  Controller --> API
  API --> PostgreSQL
  API -->|WSS snapshots| TV
```

Inventory at ce453dd
- GameModel and ActiveGameStore own X01 turns, undo, bot and resumable state. Cup snapshots have separate ownership.
- LocalBackup captures profiles, matches, career, attachments, cards, preferences, setup, game, cup and modeResults. Never restore over live stores during a dry run.
- MatchHistory and MatchAnalytics preserve measured visits. ModeResults and ModeAnalytics cover alternate modes. Do not infer hits from totals.
- ICloudSync and PhoneWatchConnectivity remain active. Display scale is local to the Mac.
