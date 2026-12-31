# DartScore Ultima · MiniHub development branch

The Apple app still works locally. MiniHub is opt-in. This branch contains an integration preview for isolated test accounts, not a production cutover. Do not load personal data before reviewing [status](docs/IMPLEMENTATION_STATUS.md), [security](docs/SECURITY.md) and [migration](docs/MIGRATION.md).

## Local demo

Run in the repository root with a new, disposable PostgreSQL database, Python 3.12 and Node 24 or newer. Keep credentials outside Git. Do not point the following at a shared service.

    python3 -m venv .venv
    source .venv/bin/activate
    pip install -r backend/requirements.txt
    export DATABASE_URL='postgresql+psycopg:///dartcounter_test'
    export ORIGIN=http://127.0.0.1:18731
    alembic -c backend/alembic.ini upgrade head
    DART_TEST_DB=isolated python -m pytest -q backend
    (cd web-scoreboard && npm ci && npm run build)
    python -m uvicorn backend.main:app --host 127.0.0.1 --port 18731 --no-access-log

Open [/darts/](http://127.0.0.1:18731/darts/) and [/darts/?controller](http://127.0.0.1:18731/darts/?controller) in separate browser profiles. Use a unique test username and a disposable password of at least 12 characters. Select + 501 and enter the TV code. [Full guide](docs/SCOREBOARD_USER_GUIDE.md).

For automated Chromium checks in a second terminal, use the disposable server above.

    cd web-scoreboard
    npx playwright install chromium --only-shell
    npm test && node modes.mjs && node latency.mjs

[MiniHub deployment](docs/MINIHUB_DEPLOYMENT.md) · [API](docs/API.md) · [Test results](docs/TEST_REPORT.md)
