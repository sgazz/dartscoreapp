FROM python:3.12-slim-trixie AS api
WORKDIR /app
COPY backend/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY backend/ backend/
USER 65532
CMD ["sh","-ec","alembic -c backend/alembic.ini upgrade head && exec uvicorn backend.main:app --host 0.0.0.0 --port 8000 --no-access-log"]

FROM python:3.12-slim-trixie AS backup
RUN apt-get update && apt-get install -y --no-install-recommends postgresql-client-17 && rm -rf /var/lib/apt/lists/* && pip install --no-cache-dir pyrage==1.4.0
COPY infrastructure/backup.py /backup.py
CMD ["python","/backup.py","schedule","/backups"]

FROM node:24-bookworm-slim AS build
WORKDIR /web
COPY web-scoreboard/package*.json ./
RUN npm ci
COPY web-scoreboard/ .
RUN npm run build

FROM caddy:2-alpine AS scoreboard
COPY --from=build /web/dist /srv/darts
COPY infrastructure/Caddyfile /etc/caddy/Caddyfile
