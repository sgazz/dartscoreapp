# Decisions

MiniHub is Linux x86_64 with 2 physical cores, 7.13 GB RAM and about 170 GB disk free at discovery. Compose 2.40.3 is installed. The SSH operator cannot use the Docker socket or noninteractive sudo. Port 5432 is occupied. No reuse of existing databases. Isolate PostgreSQL on a private network. TLS hostname and trust remain to be provisioned.

Use one FastAPI worker for the initial service. Use durable revisions for reconnects. Do not enable migration or public ingress implicitly.
