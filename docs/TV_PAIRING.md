# Pair a display

```mermaid
sequenceDiagram
 TV->>API: POST displays
 API-->>TV: Cookie and short code
 Phone->>API: POST displays/pair/{match} with code
 API-->>TV: State and preferences
 Phone->>API: DELETE displays/{id}
 API-->>TV: Revoked
```

The QR fragment is a pairing code, not a permanent token. Scan only your own screen. The code expires after three minutes. The TV must retain cookies. After session revocation the browser returns to pairing.
