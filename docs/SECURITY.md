# Security review gates

Only use private test networks and disposable credentials. Do not publish this preview. Use trusted HTTPS and same-origin browser clients. Keep database URLs, session secrets, backup identities and TLS keys outside the repository. Native requests reject redirects. Audit entries contain action paths rather than bodies.

Before production, restrict enrollment, separate migration and runtime database roles, configure correct proxy-aware rate limits, review retention of old TV snapshots, add upload validation and storage quotas, define recovery and account deletion, review browser session boundaries and conduct a deployment-specific permissions review. The current Compose database role initializes its own cluster. Never connect it to another service's database. No public ingress, existing user migration or iCloud replacement is authorized.
