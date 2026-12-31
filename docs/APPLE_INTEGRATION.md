# Apple clients

MiniHub.swift uses URLSession, a Keychain refresh credential scoped to host and username, and explicit session sync. Use a trusted HTTPS origin, including the port when needed. The existing camera and photo reader extracts the code from the QR fragment. Only the configured server receives requests. Connect from Home before starting a non-X01 game. A paired X01 view also accepts mid-game pairing.

Apple games publish coalesced latest display frames. A frame is not a durable game event. Existing local game persistence remains authoritative. Watch connectivity remains through the phone. Validate on physical devices before migration. Reconnect after a new sign-in and disconnect unused screens.

Returning to the same saved session reloads active displays assigned to its mirror and the current frame revision. Use refresh to remove expired screens. Apply the scale, safe margin and checkout controls to all screens attached to this session. A new login requires pairing again.

On first activation without a saved address, the app browses Bonjour and verifies the local server with its bundled public CA. See infrastructure/discovery/README.md. Signing in stores a Keychain refresh token. Foreground restoration works without enabling result sharing or background sync. Explicit logout disables restoration. An advertisement never replaces an existing account origin automatically.

Tap the connection status to access MiniHub settings or Connect TV to scan directly when signed in. The QR payload must match the active HTTPS origin and /darts/?controller# followed by six ASCII digits. Only the digits go into the pairing request. For Mac or iOS devices without camera access, enter the code or choose an image in the manual section.
