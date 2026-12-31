import asyncio
import hashlib
import json
import os
import secrets
from copy import deepcopy
from typing import Literal
from uuid import UUID, uuid4

from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError
from fastapi import (
    FastAPI,
    APIRouter,
    Request,
    Response,
    Depends,
    HTTPException,
    WebSocket,
    WebSocketDisconnect,
)
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field
from sqlalchemy import create_engine, text
from starlette.concurrency import run_in_threadpool

from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from .game import NewGame, Move, start, play, public, check

origin = os.environ["ORIGIN"].rstrip("/")
secure = origin.startswith("https://")
if not secure and not origin.startswith("http://127.0.0.1:"):
    raise RuntimeError("Use an HTTPS origin outside local development")
db = create_engine(os.environ["DATABASE_URL"], pool_pre_ping=True)
hasher = PasswordHasher()
api = APIRouter(prefix="/api/v1")
app = FastAPI(title="DartScore MiniHub", version="1.0")


def sql(c, statement, **params):
    return c.execute(text(statement), params).mappings()


def sha(token):
    return hashlib.sha256(token.encode()).hexdigest()


# One worker. Register events on the ASGI loop, and wake only after commit.
subscribers: set[asyncio.Event] = set()


def wake():
    for event in subscribers:
        event.set()


def connection(req: Request):
    with db.begin() as c:
        yield c
        actor = getattr(req.state, "actor", None)
        if actor and req.method != "GET":
            sql(
                c,
                "INSERT INTO audit_log(space,account,session_id,method,endpoint) VALUES(:w,:a,:s,:m,:p)",
                w=actor["space"],
                a=actor["account"],
                s=actor["id"],
                m=req.method,
                p=req.scope["route"].path,
            )
    if req.method != "GET":
        from anyio import from_thread

        from_thread.run_sync(wake)


def require(condition, status=403):
    if not condition:
        raise HTTPException(status, "Request denied")


@app.exception_handler(RequestValidationError)
async def invalid(request: Request, error: RequestValidationError):
    # Never echo passwords, pairing codes or private payloads in validation errors.
    return JSONResponse(
        status_code=422,
        content={
            "detail": "Invalid fields",
            "fields": [e["loc"] for e in error.errors()],
        },
    )


@app.middleware("http")
async def protect(request: Request, call_next):
    if request.method not in ("GET", "HEAD") and (
        request.headers.get("origin", origin) != origin
        or request.headers.get("X-Dart-Client") != "1"
    ):
        return Response(status_code=403)
    result = await call_next(request)
    result.headers["Cache-Control"] = "no-store"
    result.headers["X-Content-Type-Options"] = "nosniff"
    result.headers["Referrer-Policy"] = "no-referrer"
    result.headers["X-Frame-Options"] = "DENY"
    return result


def limit(req, group, maximum):
    # Independent transaction so failed attempts are counted too.
    with db.begin() as c:
        row = sql(
            c,
            """INSERT INTO attempts VALUES(:key,1,now()+interval '60 seconds')
        ON CONFLICT(bucket) DO UPDATE SET hits=CASE WHEN attempts.expires<now() THEN 1 ELSE attempts.hits+1 END,
        expires=CASE WHEN attempts.expires<now() THEN excluded.expires ELSE attempts.expires END RETURNING hits""",
            key=group + req.client.host,
        ).one()
    require(row["hits"] <= maximum, 429)


class Login(BaseModel):
    name: str = Field(min_length=2, max_length=80)
    password: str = Field(min_length=12, max_length=256)
    device: UUID = Field(default_factory=uuid4)


def cookie(r, k, v, age):
    r.set_cookie(
        k,
        v,
        httponly=True,
        secure=secure,
        samesite="strict",
        max_age=age,
        path="/api/v1",
    )


def tokens(c, r, req, sid):
    a, b = secrets.token_urlsafe(32), secrets.token_urlsafe(40)
    sql(
        c,
        "UPDATE sessions SET access_hash=:a,refresh_hash=:b,expires=now()+interval '15 minutes' WHERE id=:s",
        s=sid,
        a=sha(a),
        b=sha(b),
    )
    if req.headers.get("X-Native") == "1" and "origin" not in req.headers:
        return dict(access=a, refresh=b)
    cookie(r, "access", a, 900)
    cookie(r, "refresh", b, 2592000)
    return {"ok": True}


@api.get("/health")
def health(c=Depends(connection, scope="function")):
    return dict(
        version=sql(c, "SELECT version_num FROM alembic_version").one()["version_num"]
    )


@api.post("/auth/{action}")
def auth(
    action: Literal["register", "login"],
    body: Login,
    req: Request,
    response: Response,
    c=Depends(connection, scope="function"),
):
    limit(req, "auth", 12)
    name = body.name.strip().casefold()
    check(len(name) >= 2)
    if action == "register":
        uid = uuid4()
        require(
            sql(
                c,
                "INSERT INTO accounts(id,name,hash) VALUES(:u,:n,:h) ON CONFLICT DO NOTHING RETURNING id",
                u=uid,
                n=name,
                h=hasher.hash(body.password),
            ).first(),
            409,
        )
        sql(c, "INSERT INTO spaces(id,name) VALUES(:u,'Personal')", u=uid)
        sql(c, "INSERT INTO members VALUES(:u,:u,'owner')", u=uid)
    else:
        user = sql(c, "SELECT * FROM accounts WHERE name=:n", n=name).first()
        require(user, 401)
        try:
            hasher.verify(user["hash"], body.password)
        except VerifyMismatchError:
            raise HTTPException(401, "Invalid credentials")
        uid = user["id"]
    sid = uuid4()
    sql(
        c,
        "INSERT INTO sessions VALUES(:s,:u,:d,:a,:b,now(),now()+interval '30 days')",
        s=sid,
        u=uid,
        d=body.device,
        a=str(sid),
        b=str(sid),
    )
    req.state.actor = dict(account=uid, id=sid, space=uid)
    return dict(account=uid, session=sid, **tokens(c, response, req, sid))


@api.post("/sessions/refresh")
def refresh(req: Request, response: Response, c=Depends(connection, scope="function")):
    limit(req, "refresh", 30)
    token = req.headers.get("X-Refresh") if "origin" not in req.headers else None
    session = sql(
        c,
        "SELECT id FROM sessions WHERE refresh_hash=:h AND deadline>now() FOR UPDATE",
        h=sha(token or req.cookies.get("refresh", "")),
    ).first()
    require(session, 401)
    return tokens(c, response, req, session["id"])


def user(req: Request, c=Depends(connection, scope="function")):
    token = req.headers.get("authorization", "").removeprefix(
        "Bearer "
    ) or req.cookies.get("access", "")
    session = sql(
        c,
        "SELECT id,account,device FROM sessions WHERE access_hash=:h AND expires>now() AND deadline>now()",
        h=sha(token),
    ).first()
    require(session, 401)
    space = (
        session["account"] if "X-Workspace" not in req.headers else workspace_id(req)
    )
    member = sql(
        c,
        "SELECT role FROM members WHERE account=:a AND space=:w",
        a=session["account"],
        w=space,
    ).first()
    require(member)
    req.state.actor = dict(session, space=space, role=member["role"])
    return req.state.actor


def workspace_id(req):
    try:
        return UUID(req.headers["X-Workspace"])
    except ValueError:
        raise HTTPException(400, "Invalid workspace")


def writer(u):
    require(u["role"] != "viewer")


@api.post("/sessions/logout")
def logout(u=Depends(user), c=Depends(connection, scope="function")):
    return revoke(u["id"], u, c)


@api.get("/statistics")
def statistics(u=Depends(user), c=Depends(connection, scope="function")):
    return sql(
        c,
        """SELECT m.id,m.updated_at,m.state->'players' AS players,m.state->'winner' AS winner
        FROM matches m WHERE space=:w AND state->>'status'='completed'
        AND NOT (state ? 'source') ORDER BY updated_at DESC LIMIT 100""",
        w=u["space"],
    ).all()


def historical_hits(c, workspace, mid, state):
    # Follow the undo chain, never the raw chronological list of attempts.
    # The projection is built only in memory for pre-map X01 games.
    rows = sql(
        c,
        """
        WITH RECURSIVE kept(seq,prior,player,action) AS (
            SELECT e.seq,(e.before_state->>'head')::bigint,
                   (e.before_state->>'active')::int,e.action
            FROM matches m JOIN events e ON e.match=m.id
              AND e.seq=(m.state->>'head')::bigint
            WHERE m.id=:mid AND m.space=:space
            UNION ALL
            SELECT e.seq,(e.before_state->>'head')::bigint,
                   (e.before_state->>'active')::int,e.action
            FROM kept k JOIN events e ON e.match=:mid AND e.seq=k.prior AND e.seq<k.seq
        )
        SELECT player,action FROM kept WHERE action->>'kind'='dart'
        """,
        mid=mid,
        space=workspace,
    )
    players = [dict(p, heat={}) for p in state["players"]]
    for event in rows:
        action = event["action"]
        value = action["value"]
        key = str(value * 4 + action["multiplier"] if value else 1)
        heat = players[event["player"]]["heat"]
        heat[key] = heat.get(key, 0) + 1
    return dict(state, players=players)


@api.get("/statistics/modes")
def mode_statistics(
    days: int = 0, u=Depends(user), c=Depends(connection, scope="function")
):
    from .analytics import reports, number
    from time import time

    check(days in (0, 7, 30, 90, 365))
    cutoff = time() - days * 86400 if days else None
    rows = sql(
        c,
        """
        WITH latest AS (
          SELECT DISTINCT ON (kind,id) kind,id,payload
          FROM changes WHERE space=:w AND kind IN ('matches','modeResults')
          ORDER BY kind,id,revision DESC
        )
        SELECT kind,payload,NULL::double precision AS stamp,id FROM latest WHERE payload!='null'::jsonb
        UNION ALL
        SELECT 'web',state,EXTRACT(EPOCH FROM updated_at)::double precision,id
        FROM matches WHERE space=:w AND state->>'status'='completed' AND NOT (state ? 'source')
        ORDER BY id
        """,
        w=u["space"],
    )

    def records():
        for row in rows:
            data = row["payload"]
            if not isinstance(data, dict):
                continue
            stamp = row["stamp"]
            if stamp is None:
                value = data.get("playedAt", data.get("date"))
                if not number(value):
                    continue
                stamp = value + 978307200
            if cutoff is None or stamp >= cutoff:
                if row["kind"] == "web" and not data.get("heatVersion"):
                    data = historical_hits(c, u["space"], row["id"], data)
                yield row["kind"], data, stamp

    return reports(records())


class PasswordChange(BaseModel):
    current: str = Field(max_length=256)
    replacement: str = Field(min_length=12, max_length=256)


@api.post("/users/password")
def password(
    body: PasswordChange,
    req: Request,
    u=Depends(user),
    c=Depends(connection, scope="function"),
):
    limit(req, "password", 6)
    current = sql(
        c, "SELECT hash FROM accounts WHERE id=:a FOR UPDATE", a=u["account"]
    ).one()
    try:
        hasher.verify(current["hash"], body.current)
    except VerifyMismatchError:
        raise HTTPException(403, "Invalid credentials")
    sql(
        c,
        "UPDATE accounts SET hash=:h WHERE id=:a",
        h=hasher.hash(body.replacement),
        a=u["account"],
    )
    sql(
        c,
        "DELETE FROM displays WHERE owner IN (SELECT id FROM sessions WHERE account=:a)",
        a=u["account"],
    )
    sql(c, "UPDATE sessions SET deadline=now() WHERE account=:a", a=u["account"])
    return {"signedOut": True}


class Workspace(BaseModel):
    name: str = Field(min_length=1, max_length=100)


@api.post("/workspaces")
def space(body: Workspace, u=Depends(user), c=Depends(connection, scope="function")):
    uid = uuid4()
    sql(c, "INSERT INTO spaces(id,name) VALUES(:i,:n)", i=uid, n=body.name)
    sql(c, "INSERT INTO members VALUES(:w,:a,'owner')", w=uid, a=u["account"])
    return {"id": uid}


@api.delete("/members/{account}")
def remove(account: UUID, u=Depends(user), c=Depends(connection, scope="function")):
    require(u["role"] == "owner" and account != u["account"])
    sql(c, "DELETE FROM members WHERE account=:a AND space=:w", a=account, w=u["space"])
    sql(
        c,
        "DELETE FROM displays WHERE owner IN (SELECT id FROM sessions WHERE account=:a) AND match IN (SELECT id FROM matches WHERE space=:w)",
        a=account,
        w=u["space"],
    )
    return {"removed": account}


@api.get("/devices")
def devices(u=Depends(user), c=Depends(connection, scope="function")):
    return sql(
        c,
        "SELECT id,device,deadline FROM sessions WHERE account=:a AND deadline>now()",
        a=u["account"],
    ).all()


@api.delete("/devices/{sid}")
def revoke(sid: UUID, u=Depends(user), c=Depends(connection, scope="function")):
    require(
        sql(
            c,
            "UPDATE sessions SET deadline=now() WHERE id=:s AND account=:a RETURNING id",
            s=sid,
            a=u["account"],
        ).first()
    )
    sql(c, "DELETE FROM displays WHERE owner=:s", s=sid)
    return {"revoked": sid}


@api.get("/workspaces")
def workspaces(u=Depends(user), c=Depends(connection, scope="function")):
    return sql(
        c,
        "SELECT id,name,role FROM spaces JOIN members ON space=id WHERE account=:a",
        a=u["account"],
    ).all()


@api.put("/members/{account}")
def grant(
    account: UUID,
    role: Literal["viewer", "member", "admin"],
    u=Depends(user),
    c=Depends(connection, scope="function"),
):
    require(u["role"] == "owner" and account != u["account"])
    require(sql(c, "SELECT id FROM accounts WHERE id=:a", a=account).first(), 404)
    sql(
        c,
        "INSERT INTO members VALUES(:w,:a,:r) ON CONFLICT(space,account) DO UPDATE SET role=excluded.role",
        w=u["space"],
        a=account,
        r=role,
    )
    if role == "viewer":
        sql(
            c,
            "DELETE FROM displays WHERE owner IN (SELECT id FROM sessions WHERE account=:a) AND match IN (SELECT id FROM matches WHERE space=:w)",
            a=account,
            w=u["space"],
        )
    return {"role": role}


class Change(BaseModel):
    op: UUID
    kind: Literal[
        "profiles",
        "matches",
        "career",
        "cards",
        "attachments",
        "setup",
        "settings",
        "game",
        "cup",
        "modeResults",
    ]
    id: UUID
    base: int = Field(ge=0)
    payload: dict | None


@api.post("/sync")
def push(batch: list[Change], u=Depends(user), c=Depends(connection, scope="function")):
    writer(u)
    check(0 < len(batch) <= 250)
    w = u["space"]
    cursor = sql(c, "SELECT cursor FROM spaces WHERE id=:w FOR UPDATE", w=w).one()[
        "cursor"
    ]
    for item in batch:
        prev = sql(
            c, "SELECT * FROM changes WHERE space=:w AND op=:o", w=w, o=item.op
        ).first()
        if prev:
            require(
                (prev["kind"], prev["id"], prev["payload"], prev["revision"])
                == (item.kind, item.id, item.payload, item.base + 1),
                409,
            )
            continue
        old = sql(
            c,
            "SELECT revision,payload FROM changes WHERE space=:w AND kind=:k AND id=:i ORDER BY revision DESC LIMIT 1",
            w=w,
            k=item.kind,
            i=item.id,
        ).first()
        if old and old["payload"] == item.payload:
            continue
        if item.base != (old["revision"] if old else 0) or (
            old and item.kind in ("matches", "modeResults") and item.payload is not None
        ):
            raise HTTPException(
                409, dict(id=str(item.id), revision=old["revision"] if old else 0)
            )
        cursor += 1
        sql(
            c,
            "INSERT INTO changes(space,seq,op,kind,id,revision,device,payload) VALUES(:w,:s,:o,:k,:i,:r,:d,CAST(:p AS jsonb))",
            w=w,
            s=cursor,
            o=item.op,
            k=item.kind,
            i=item.id,
            r=item.base + 1,
            d=u["device"],
            p=json.dumps(item.payload),
        )
    sql(c, "UPDATE spaces SET cursor=:s WHERE id=:w", w=w, s=cursor)
    return {"watermark": cursor}


@api.get("/sync")
def pull(after: int = 0, u=Depends(user), c=Depends(connection, scope="function")):
    return sql(
        c,
        "SELECT * FROM changes WHERE space=:w AND seq>:s ORDER BY seq LIMIT 100",
        w=u["space"],
        s=after,
    ).all()


@api.get("/profiles")
def profiles(u=Depends(user), c=Depends(connection, scope="function")):
    return sql(
        c,
        """SELECT * FROM (SELECT DISTINCT ON(id) id,revision,payload FROM changes
        WHERE space=:w AND kind='profiles' ORDER BY id,revision DESC) AS latest
        WHERE payload!='null'::jsonb""",
        w=u["space"],
    ).all()


def match(c, mid, u, lock=False):
    row = sql(
        c,
        "SELECT * FROM matches WHERE id=:i AND space=:w"
        + (" FOR UPDATE" if lock else ""),
        i=mid,
        w=u["space"],
    ).first()
    require(row, 404)
    return row


def snapshot(row):
    return dict(
        schemaVersion=1,
        matchId=str(row["id"]),
        revision=row["revision"],
        **public(row["state"]),
    )


@api.get("/matches")
def games(u=Depends(user), c=Depends(connection, scope="function")):
    return [
        snapshot(row)
        for row in sql(
            c,
            "SELECT * FROM matches WHERE space=:w ORDER BY updated_at DESC LIMIT 50",
            w=u["space"],
        )
    ]


@api.post("/matches")
def create(body: NewGame, u=Depends(user), c=Depends(connection, scope="function")):
    writer(u)
    return snapshot(
        sql(
            c,
            "INSERT INTO matches(id,space,controller,revision,state) VALUES(:i,:w,:s,1,CAST(:p AS jsonb)) RETURNING *",
            i=uuid4(),
            w=u["space"],
            s=u["id"],
            p=json.dumps(start(body)),
        ).one()
    )


@api.get("/matches/{mid}/live")
def live(mid: UUID, u=Depends(user), c=Depends(connection, scope="function")):
    return snapshot(match(c, mid, u))


def revision_state(c, mid, revision, u):
    current = match(c, mid, u)
    require(current["state"].get("source") != "apple", 409)
    require(1 <= revision <= current["revision"], 404)
    if revision == current["revision"]:
        return current["state"]
    # Each event stores the complete state immediately before it was applied.
    entry = sql(
        c,
        "SELECT before_state FROM events WHERE match=:m AND seq=:s",
        m=mid,
        s=revision + 1,
    ).first()
    require(entry and entry["before_state"], 404)
    return entry["before_state"]


@api.get("/matches/{mid}/revisions/{revision}")
def replay(
    mid: UUID, revision: int, u=Depends(user), c=Depends(connection, scope="function")
):
    state = revision_state(c, mid, revision, u)
    return snapshot(dict(id=mid, revision=revision, state=state))


class Branch(BaseModel):
    id: UUID


@api.post("/matches/{mid}/revisions/{revision}/branch")
def branch(
    mid: UUID,
    revision: int,
    body: Branch,
    u=Depends(user),
    c=Depends(connection, scope="function"),
):
    writer(u)
    state = deepcopy(revision_state(c, mid, revision, u))
    check(state["status"] in ("active", "paused"))
    state.pop("head", None)
    state.pop("previous", None)
    parent = {"match": str(mid), "revision": revision}
    state.update(source="branch", parent=parent, event="match.branched")
    sql(
        c,
        """INSERT INTO matches(id,space,controller,revision,state)
        VALUES(:i,:w,:s,1,CAST(:p AS jsonb)) ON CONFLICT (id) DO NOTHING""",
        i=body.id,
        w=u["space"],
        s=u["id"],
        p=json.dumps(state),
    )
    saved = match(c, body.id, u)
    require(
        saved["controller"] == u["id"] and saved["state"].get("parent") == parent, 409
    )
    return snapshot(saved)


class Operation(BaseModel):
    op: UUID
    base: int
    action: Move


@api.post("/matches/{mid}/events")
def update(
    mid: UUID, body: Operation, u=Depends(user), c=Depends(connection, scope="function")
):
    writer(u)
    row = match(c, mid, u, True)
    require(row["state"].get("source") != "apple")
    a = body.action
    if a.kind == "takeover":
        require(u["role"] in ("owner", "admin"))
    else:
        require(row["controller"] == u["id"])
    duplicate = sql(
        c, "SELECT action FROM events WHERE match=:m AND op=:o", m=mid, o=body.op
    ).first()
    if duplicate:
        require(duplicate["action"] == a.model_dump(), 409)
        return snapshot(row)
    require(row["revision"] == body.base, 409)
    s = deepcopy(row["state"])
    check(s["status"] not in ("completed", "abandoned"))
    if a.kind == "undo":
        head = s.get("head")
        check(head)
        s = sql(
            c,
            "SELECT before_state FROM events WHERE match=:m AND seq=:s",
            m=mid,
            s=head,
        ).one()["before_state"]
        s["event"] = "dart.undone"
    elif a.kind != "takeover":
        play(s, a)
        s["head"] = body.base + 1
    else:
        sql(c, "DELETE FROM displays WHERE match=:m AND owner!=:o", m=mid, o=u["id"])
        s["event"] = "controller.changed"
    sql(
        c,
        "INSERT INTO events(match,seq,op,action,before_state) VALUES(:m,:s,:o,CAST(:a AS jsonb),CAST(:p AS jsonb))",
        m=mid,
        s=body.base + 1,
        o=body.op,
        a=a.model_dump_json(),
        p=json.dumps(row["state"]),
    )
    updated = sql(
        c,
        "UPDATE matches SET revision=revision+1,state=CAST(:p AS jsonb),controller=:s,updated_at=now() WHERE id=:i RETURNING *",
        p=json.dumps(s),
        s=u["id"],
        i=mid,
    ).one()
    return snapshot(updated)


class Settings(BaseModel):
    mode: Literal["classic", "checkout", "minimal", "statistics", "tournament"] = (
        "checkout"
    )
    language: Literal["en", "sr"] = "en"
    safe: int = Field(3, ge=0, le=8)
    scale: float = Field(1, ge=0.75, le=1.1)
    clock: bool = False
    heatmap: bool = False
    sound: bool = False
    animation: bool = True
    board: bool = True
    route: bool = True


@api.post("/displays")
def display(req: Request, response: Response, c=Depends(connection, scope="function")):
    limit(req, "screen", 12)
    secret = secrets.token_urlsafe(32)
    sql(c, "DELETE FROM displays WHERE expires<now()")
    for _ in range(6):
        code = str(secrets.randbelow(900000) + 100000)
        if sql(
            c,
            "INSERT INTO displays(id,secret,code,expires) VALUES(:i,:s,:k,now()+interval '3 minutes') ON CONFLICT DO NOTHING RETURNING id",
            i=uuid4(),
            s=sha(secret),
            k=code,
        ).first():
            cookie(response, "tv", secret, 43200)
            return {"code": code}
    raise HTTPException(503)


@api.post("/displays/pair/{mid}")
def pair(
    mid: UUID,
    body: dict,
    req: Request,
    u=Depends(user),
    c=Depends(connection, scope="function"),
):
    writer(u)
    limit(req, "pair", 8)
    require(match(c, mid, u)["controller"] == u["id"])
    display = sql(
        c,
        """UPDATE displays SET owner=:s,match=:m,code=NULL,expires=now()+interval '12 hours'
        WHERE code=:k AND expires>now() RETURNING id""",
        s=u["id"],
        m=mid,
        k=str(body.get("code", "")),
    ).first()
    require(display, 404)
    return display


@api.get("/displays")
def screens(u=Depends(user), c=Depends(connection, scope="function")):
    return sql(
        c,
        "SELECT d.id,d.match,d.settings FROM displays d JOIN matches m ON m.id=d.match WHERE owner=:s AND space=:w AND d.expires>now()",
        s=u["id"],
        w=u["space"],
    ).all()


@api.put("/displays/{did}/{mid}")
def assign(
    did: UUID,
    mid: UUID,
    settings: Settings,
    u=Depends(user),
    c=Depends(connection, scope="function"),
):
    writer(u)
    require(match(c, mid, u)["controller"] == u["id"])
    require(
        sql(
            c,
            "UPDATE displays SET settings=CAST(:p AS jsonb),match=:m WHERE owner=:s AND id=:i AND expires>now() RETURNING id",
            p=settings.model_dump_json(),
            m=mid,
            s=u["id"],
            i=did,
        ).first()
    )
    return {"ok": True}


@api.delete("/displays/{did}")
def disconnect(did: UUID, u=Depends(user), c=Depends(connection, scope="function")):
    require(
        sql(
            c,
            "DELETE FROM displays WHERE id=:i AND owner=:s RETURNING id",
            i=did,
            s=u["id"],
        ).first()
    )
    return {"ok": True}


def read_screen(secret):
    with db.connect() as c:
        row = sql(
            c,
            """SELECT d.code,d.settings,m.id,m.state,m.revision FROM displays d
            LEFT JOIN matches m ON d.match=m.id LEFT JOIN sessions s ON s.id=d.owner
            WHERE d.secret=:h AND d.expires>now() AND (d.code IS NOT NULL OR s.deadline>now())""",
            h=sha(secret),
        ).first()
        if not row:
            return {"revoked": True}
        if row["code"]:
            return {"code": row["code"]}
        return dict(state=snapshot(row), settings=row["settings"])


@api.get("/screen")
def screen(req: Request):
    return read_screen(req.cookies.get("tv", ""))


@api.websocket("/ws/display")
async def stream(ws: WebSocket):
    if ws.headers.get("origin") != origin or not ws.cookies.get("tv"):
        return await ws.close(code=1008)
    await ws.accept()
    wakeup = asyncio.Event()
    subscribers.add(wakeup)
    receiver = asyncio.create_task(ws.receive_text())
    try:
        while not receiver.done():
            wakeup.clear()
            data = await run_in_threadpool(read_screen, ws.cookies["tv"])
            await ws.send_json(data)
            if data.get("revoked"):
                await ws.close()
                return
            waiter = asyncio.create_task(wakeup.wait())
            try:
                await asyncio.wait(
                    [receiver, waiter], timeout=8, return_when=asyncio.FIRST_COMPLETED
                )
            finally:
                waiter.cancel()
    except (WebSocketDisconnect, OSError):
        pass
    finally:
        subscribers.discard(wakeup)
        receiver.cancel()
        await asyncio.gather(receiver, return_exceptions=True)


class TVPlayer(BaseModel):
    heat: dict[str, int] = Field(default_factory=dict, max_length=63)
    name: str = Field(min_length=1, max_length=100)
    score: int = Field(ge=0, le=701)
    legs: int = Field(ge=0)
    sets: int = Field(ge=0)
    average: float = Field(ge=0, le=180)
    f9: float = Field(ge=0, le=180)
    co: float = Field(ge=0)
    highest: int = Field(ge=0)
    tons: int = Field(ge=0)
    big: int = Field(ge=0)
    maxima: int = Field(ge=0)


class Mirror(BaseModel):
    game: Literal[301, 501, 701]
    active: int = Field(ge=0, le=3)
    legs: int = Field(ge=1)
    sets: int = Field(ge=1)
    doubleOut: bool
    players: list[TVPlayer] = Field(min_length=1, max_length=4)
    darts: list[str] = Field(max_length=3)
    total: int = Field(ge=0, le=180)
    status: Literal[
        "active", "paused", "completed", "abandoned", "leg", "set", "waiting"
    ]
    winner: int | None = None


class TVPerformance(BaseModel):
    darts: int = Field(ge=0)
    hits: int = Field(ge=0)
    marks: int = Field(ge=0)
    eliminations: int = Field(ge=0)
    best: int = Field(ge=0, le=180)
    count: int = Field(ge=0)


class ModeFrame(BaseModel):
    mode: Literal[
        "Highscore",
        "Cricket",
        "Shanghai",
        "Killer",
        "Cup",
        "Checkout",
        "Around",
        "Bob’s 27",
    ]
    names: list[str] = Field(min_length=1, max_length=4)
    scores: list[int] = Field(min_length=1, max_length=4)
    active: int = Field(0, ge=0)
    winner: int | None = None
    target: int = 0
    darts: int = 0
    total: int = 0
    value: int = 0
    performance: list[TVPerformance] | None = Field(None, max_length=4)
    marks: list[list[int]] = Field(default_factory=list, max_length=4)
    rounds: list[list[list[str]]] = Field(default_factory=list, max_length=6)


def mode_state(b):
    from .game import ROUTES

    check(len(b.names) == len(b.scores) and b.active < len(b.names))
    if b.performance is not None:
        check(len(b.performance) == len(b.names))
        check(all(p.hits <= p.darts for p in b.performance))
    check(b.winner is None or 0 <= b.winner < len(b.names))
    check(all(len(n) <= 100 for n in b.names) and all(len(row) <= 7 for row in b.marks))
    check(
        all(
            len(r) <= 16
            and all(len(pair) == 3 and all(len(x) <= 100 for x in pair) for pair in r)
            for r in b.rounds
        )
    )
    players = [dict(name=n, score=v) for n, v in zip(b.names, b.scores)]
    route = []
    if b.mode == "Checkout":
        route = ROUTES.get(b.target, [])
    elif b.mode == "Around":
        route = ["25" if b.target == 21 else "S" + str(b.target)]
    elif b.mode == "Bob’s 27" and b.target <= 20:
        route = ["D" + str(b.target)]
    return dict(
        mode=b.model_dump(),
        players=players,
        active=b.active,
        darts=[],
        winner=b.winner,
        status="completed" if b.winner is not None else "active",
        checkout=route,
        source="apple",
        event="state.snapshot",
    )


@api.put("/mirror/{mid}/{seq}")
def mirror(
    mid: UUID,
    seq: int,
    body: Mirror | ModeFrame,
    u=Depends(user),
    c=Depends(connection, scope="function"),
):
    from .game import target

    writer(u)
    check(0 < seq < 2**53)
    if isinstance(body, ModeFrame):
        state = mode_state(body)
    else:
        check(0 < seq < 2**53 and body.active < len(body.players))
        check(body.winner is None or 0 <= body.winner < len(body.players))
        values = {target(i, m): i * m for i in range(21) for m in [1, 2, 3]}
        values.update({"Bull": 50, "25": 25})
        check(
            all(x in values for x in body.darts)
            and sum(values[x] for x in body.darts) == body.total
        )
        from .analytics import hit_map

        state = dict(body.model_dump(), source="apple", event="state.snapshot")
        for player in state["players"]:
            player["heat"] = hit_map([player])
    sql(
        c,
        """INSERT INTO matches(id,space,controller,revision,state)
        VALUES(:i,:w,:s,:r,CAST(:p AS jsonb)) ON CONFLICT(id) DO NOTHING""",
        i=mid,
        w=u["space"],
        s=u["id"],
        r=seq,
        p=json.dumps(state),
    )
    row = match(c, mid, u, True)
    require(row["controller"] == u["id"] and row["state"].get("source") == "apple")
    if row["revision"] < seq:
        sql(
            c,
            "UPDATE matches SET state=CAST(:p AS jsonb),revision=:r,updated_at=now() WHERE id=:i",
            p=json.dumps(state),
            r=seq,
            i=mid,
        )
    return {"revision": max(seq, row["revision"])}


app.include_router(api)
if os.path.isdir("web-scoreboard/dist"):
    app.mount(
        "/darts", StaticFiles(directory="web-scoreboard/dist", html=True), name="web"
    )
