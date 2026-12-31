# Kotlin integration

Build with JDK 21 and Maven from the repository root.

    mvn -f shared/kotlin/pom.xml test

The module compiles the hand-written Retrofit contract and a serializable Replica. Configure kotlinx.serialization with ignoreUnknownKeys and explicitNulls. Use a trusted HTTPS base ending in /api/v1/, X-Dart-Client and X-Native set to 1, and an authenticated session. Keep tokens in a Keystore-backed store.

Use one writer per workspace, scoped by origin, account and workspace UUID. Persist stage results before network work. Supply a transactional persistence function to synchronize. Use resolve with the reviewed edit and revision to accept the server or queue a new operation. Tests exercise concurrency, tombstones, serialization and gaps. Room, WorkManager, UI and a physical Android runtime remain outside the tested JVM module.
