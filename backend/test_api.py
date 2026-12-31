import os
from pathlib import Path
from uuid import uuid4
import pytest
from fastapi.testclient import TestClient
from .game import ROUTES, Move, NewGame, play, start, public
from .main import app, db, origin


def test_checkout():
    rows = Path("shared/checkout.txt").read_text().splitlines()
    assert len(rows) == 507
    for line in rows:
        n, k, r = line.split(" ", 2)
        a = ROUTES.get(int(n), [])
        assert (" · ".join(a) if a and len(a) <= int(k) else "-") == r


@pytest.fixture
def clients():
    assert os.environ.get("DART_TEST_DB") == "isolated"
    return [
        TestClient(
            app,
            base_url=origin + "/api/v1/",
            headers={"X-Dart-Client": "1"},
            client=(str(uuid4()), 5000),
        )
        for _ in range(3)
    ]


def ok(response):
    assert response.status_code == 200, response.text
    return response.json()


def register(c):
    return ok(
        c.post("auth/register", json={"name": str(uuid4()), "password": str(uuid4())})
    )


def test_live(clients):
    c, tv, other = clients
    register(c)
    register(other)
    s = ok(c.post("matches", json=dict(names=["Ana"], legs=1)))
    path = "matches/" + s["matchId"]
    assert other.get(path + "/live").status_code == 404
    code = ok(tv.post("displays"))
    pair = "displays/pair/" + s["matchId"]
    did = ok(c.post(pair, json=code))["id"]
    assert c.post(pair, json=code).status_code == 404
    assert tv.get("matches").status_code == 401

    def send(kind, value, m=1):
        nonlocal s
        data = dict(
            base=s["revision"],
            op=str(uuid4()),
            action=dict(kind=kind, value=value, multiplier=m),
        )
        s = ok(c.post(path + "/events", json=data))
        assert ok(c.post(path + "/events", json=data)) == s
        assert ok(tv.get("screen"))["state"] == s
        data["op"] = str(uuid4())
        assert c.post(path + "/events", json=data).status_code == 409

    send("visit", 180)
    send("remaining", 170)
    assert s["checkout"] == ["T20", "T20", "Bull"]
    send("dart", 20, 3)
    assert s["checkout"] == ["T20", "Bull"]
    send("undo", 0)
    assert s["players"][0]["score"] == 170
    send("dart", 20, 3)
    send("dart", 20, 3)
    assert s["checkout"] == ["Bull"]
    send("dart", 25, 2)
    assert s["status"] == "completed"
    assert ok(c.get("statistics/modes"))[0]["heat"] == {"83": 2, "102": 1}
    from .main import historical_hits, sql

    with db.connect() as conn:
        row = sql(
            conn, "SELECT id,space,state FROM matches WHERE id=:m", m=s["matchId"]
        ).one()
        rebuilt = historical_hits(conn, row["space"], row["id"], row["state"])
        assert rebuilt["players"][0]["heat"] == {"83": 2, "102": 1}
        assert (
            historical_hits(conn, uuid4(), row["id"], row["state"])["players"][0][
                "heat"
            ]
            == {}
        )
    ok(c.delete("displays/" + did))
    assert ok(tv.get("screen")) == {"revoked": True}


def test_sync(clients):
    c, other, _ = clients
    register(c)
    register(other)
    change = dict(
        op=str(uuid4()),
        kind="profiles",
        id=str(uuid4()),
        base=0,
        payload={"name": "Ana"},
    )
    for _ in range(2):
        assert ok(c.post("sync", json=[change]))["watermark"] == 1
    assert ok(other.get("profiles")) == []
    assert (
        c.post("sync", json=[dict(change, op=str(uuid4()), payload=None)]).status_code
        == 409
    )
    ok(c.post("sync", json=[dict(change, op=str(uuid4()), base=1, payload=None)]))
    assert ok(c.get("profiles")) == []
    assert ok(c.get("sync?after=1"))[0]["payload"] is None


def test_bust():
    s = start(NewGame(names=["a", "b"]))
    s["players"][0]["score"] = 20
    play(s, Move(kind="dart", value=19))
    assert s["active"] == 1 and s["players"][0]["score"] == 20


def test_mirror(clients):
    c, tv, other = clients
    register(c)
    register(other)
    mid = str(uuid4())
    data = dict(
        game=501,
        active=0,
        legs=2,
        sets=1,
        doubleOut=True,
        players=[
            dict(
                name="M",
                score=170,
                sets=0,
                legs=0,
                average=0,
                f9=0,
                co=0,
                highest=0,
                tons=0,
                big=0,
                maxima=0,
            )
        ],
        darts=[],
        total=0,
        status="active",
    )
    ok(c.put("mirror/" + mid + "/1", json=data))
    ok(c.post("displays/pair/" + mid, json=ok(tv.post("displays"))))
    assert ok(tv.get("screen"))["state"]["checkout"] == ["T20", "T20", "Bull"]
    data.update(darts=["T20"], total=60)
    data["players"][0]["score"] = 110
    ok(c.put("mirror/" + mid + "/3", json=data))
    assert other.put("mirror/" + mid + "/4", json=data).status_code == 404
    data["players"][0]["score"] = 10
    ok(c.put("mirror/" + mid + "/2", json=data))
    assert ok(tv.get("screen"))["state"]["checkout"] == ["T20", "Bull"]


def test_native_refresh(clients):
    c, *_ = clients
    c.headers["X-Native"] = "1"
    creds = register(c)
    c.headers["X-Refresh"] = creds["refresh"]
    new = ok(c.post("sessions/refresh"))
    assert c.post("sessions/refresh").status_code == 401
    c.headers["Authorization"] = "Bearer " + new["access"]
    ok(c.delete("devices/" + creds["session"]))
    assert c.get("profiles").status_code == 401


def test_migration(clients):
    from scripts.migrate import convert, migrate
    from uuid import UUID
    from datetime import datetime
    import plistlib

    c = clients[0]
    uid = UUID(register(c)["account"])
    attachment = str(uuid4())
    data = dict(
        version=1,
        profiles=[dict(id=str(uuid4()), name="Ada", createdAt=datetime(2001, 1, 2))],
        career=[dict(id=str(uuid4()), attachments=[dict(id=attachment)])],
        attachments={attachment: b"sample"},
    )
    rows = list(
        convert(plistlib.loads(plistlib.dumps(data, fmt=plistlib.FMT_BINARY)), uid)
    )
    assert rows[0]["payload"]["createdAt"] == 86400
    assert migrate(c, rows, False) == 3
    assert ok(c.get("profiles")) == []
    assert migrate(c, rows, True) == 0
    assert migrate(c, rows, True) == 0
    data["profiles"][0]["name"] = "Other"
    with pytest.raises(ValueError):
        migrate(c, list(convert(data, uid)), True)


def test_scoring_bands_and_f9():
    for value, counts in [(180, (0, 0, 1)), (140, (0, 1, 0)), (100, (1, 0, 0))]:
        s = start(NewGame(names=["Ana"]))
        play(s, Move(kind="visit", value=value))
        p = s["players"][0]
        assert (p["tons"], p["big"], p["maxima"]) == counts
        assert p["f9"] == value
        assert s["previous"]["darts"] == []


def test_handover(clients):
    c, new, tv = clients
    creds = dict(name=str(uuid4()), password=str(uuid4()))
    ok(c.post("auth/register", json=creds))
    ok(new.post("auth/login", json=creds))
    mid = ok(c.post("matches", json=dict(names=["Ana"])))["matchId"]
    ok(c.post("displays/pair/" + mid, json=ok(tv.post("displays"))))
    data = dict(base=1, op=str(uuid4()), action={"kind": "takeover"})
    path = "matches/" + mid + "/events"
    ok(new.post(path, json=data))
    assert ok(tv.get("screen"))["revoked"]
    assert (
        c.post(
            path,
            json=dict(base=2, op=str(uuid4()), action={"kind": "dart", "value": 20}),
        ).status_code
        == 403
    )


def test_role_and_revocation(clients):
    owner, guest, _ = clients
    register(owner)
    uid = register(guest)["account"]
    space = ok(owner.post("workspaces", json={"name": "Club"}))["id"]
    guest.headers["X-Workspace"] = space
    owner.headers["X-Workspace"] = space
    assert guest.get("profiles").status_code == 403
    ok(owner.put("members/" + uid + "?role=viewer"))
    assert ok(guest.get("profiles")) == []
    assert guest.post("matches", json={"names": ["Guest"]}).status_code == 403
    ok(owner.delete("members/" + uid))
    assert guest.get("profiles").status_code == 403


def test_validation_redaction(clients):
    c = clients[0]
    result = c.post("auth/login", json={"name": "hello", "password": "too-short"})
    assert result.status_code == 422 and "too-short" not in result.text


def test_sync_pagination_and_device_conflict(clients):
    a, b, stranger = clients
    credentials = dict(name=str(uuid4()), password=str(uuid4()))
    ok(a.post("auth/register", json=credentials))
    ok(b.post("auth/login", json=credentials))
    register(stranger)
    batch = [
        dict(
            kind="profiles",
            id=str(uuid4()),
            base=0,
            op=str(uuid4()),
            payload={"name": f"Demo {n}"},
        )
        for n in range(105)
    ]
    assert ok(a.post("sync", json=batch))["watermark"] == 105
    first = ok(b.get("sync?after=0"))
    assert [row["seq"] for row in first] == list(range(1, 101))
    change = dict(batch[0], op=str(uuid4()), base=1, payload={"name": "A"})
    ok(a.post("sync", json=[change]))
    stale = dict(change, op=str(uuid4()), payload={"name": "B"})
    independent = dict(batch[1], op=str(uuid4()), base=1, payload=None)
    failed = b.post("sync", json=[independent, stale])
    assert failed.status_code == 409
    assert failed.json()["detail"]["revision"] == 2
    page = ok(b.get("sync?after=100"))
    assert [row["seq"] for row in page] == list(range(101, 107))
    assert page[-1]["payload"] == {"name": "A"}
    assert ok(b.post("sync", json=[independent]))["watermark"] == 107
    resolved = dict(stale, base=2, op=str(uuid4()))
    for _ in range(2):
        assert ok(b.post("sync", json=[resolved]))["watermark"] == 108
    last = ok(a.get("sync?after=106"))
    assert [row["payload"] for row in last] == [None, {"name": "B"}]
    assert ok(stranger.get("sync?after=0")) == []


def test_two_writers_same_revision(clients):
    from concurrent.futures import ThreadPoolExecutor
    from threading import Barrier

    a, b, _ = clients
    credentials = dict(name=str(uuid4()), password=str(uuid4()))
    ok(a.post("auth/register", json=credentials))
    ok(b.post("auth/login", json=credentials))
    key = str(uuid4())
    gate = Barrier(2)

    def write(client, name):
        data = dict(
            kind="profiles", id=key, base=0, op=str(uuid4()), payload={"name": name}
        )
        gate.wait(timeout=5)
        return client.post("sync", json=[data]).status_code

    with ThreadPoolExecutor(max_workers=2) as pool:
        assert sorted(pool.map(write, [a, b], ["one", "two"])) == [200, 409]
    rows = ok(a.get("sync"))
    assert len(rows) == 1 and rows[0]["revision"] == 1


def test_replay_and_branch_isolation(clients):
    a, b, _ = clients
    register(a)
    register(b)
    initial = ok(a.post("matches", json=dict(names=["A", "B"])))
    path = "matches/" + initial["matchId"]

    def move(path, base, kind, value=0):
        return a.post(
            path + "/events",
            json=dict(op=str(uuid4()), base=base, action=dict(kind=kind, value=value)),
        )

    second = ok(move(path, 1, "visit", 180))
    latest = ok(move(path, 2, "undo"))
    revision = path + "/revisions/2"
    assert ok(a.get(revision)) == second
    assert b.get(revision).status_code == 404
    assert a.get(path + "/revisions/4").status_code == 404
    data = {"id": str(uuid4())}
    assert b.post(revision + "/branch", json=data).status_code == 404
    fork = ok(a.post(revision + "/branch", json=data))
    assert ok(a.post(revision + "/branch", json=data)) == fork
    assert fork["players"] == second["players"] and fork["revision"] == 1
    assert fork["source"] == "branch" and "head" not in fork
    child = "matches/" + data["id"]
    assert move(child, 1, "undo").status_code == 422
    ok(move(child, 1, "visit", 100))
    assert ok(a.get(path + "/live")) == latest
    assert a.post(path + "/revisions/1/branch", json=data).status_code == 409


def test_mode_statistics(clients):
    from .analytics import MODES
    from time import time

    c, stranger, _ = clients
    register(c)
    register(stranger)
    now = time() - 978307200
    uid = str(uuid4())

    def change(mode, **extras):
        player = dict(
            name="Demo",
            profileID=uid,
            won=True,
            score=110,
            darts=6,
            hits=4,
            marks=10,
            doubles=2,
            triples=1,
            shanghai=True,
            placement=1,
            rounds=[90, 20],
            eliminations=3,
            average=90,
            dartsThrown=6,
            fields={"20": {"attempts": 6, "hits": 4}},
        )
        data = dict(mode=mode, date=now, players=[dict(player, **extras)])
        if mode == "X01":
            data.update(playedAt=now, winnerName="Demo")
        return dict(
            kind="matches" if mode == "X01" else "modeResults",
            base=0,
            id=str(uuid4()),
            op=str(uuid4()),
            payload=data,
        )

    batch = [change(mode) for mode in MODES]
    batch.extend(
        [
            change("Cricket", marks=2, darts=3, hits=1),
            change("X01", average=30, dartsThrown=3),
        ]
    )
    old = change("Cricket")
    old["payload"]["date"] -= 86400 * 10
    batch.append(old)
    abandoned = change("X01")
    abandoned["payload"]["status"] = "abandoned"
    batch.append(abandoned)
    ok(c.post("sync", json=batch))
    assert ok(stranger.get("statistics/modes")) == []
    assert c.get("statistics/modes?days=-1").status_code == 422
    report = {r["mode"]: r for r in ok(c.get("statistics/modes?days=7"))}
    assert set(report) == set(MODES)
    assert report["X01"]["metrics"]["3 dart AVG"] == 70
    assert report["Cricket"]["metrics"]["MPR"] == 4
    assert report["Cricket"]["targets"][0]["attempts"] == 12
    assert report["Highscore"]["metrics"]["Best round"] == 90
    assert report["Shanghai"]["metrics"]["Shanghai finishes"] == 1
    assert report["Killer"]["metrics"]["Eliminations"] == 3
    assert report["Around the Clock"]["metrics"]["Fewest darts"] == 6
    assert report["Bob’s 27"]["metrics"]["Doubles"] == 2
    assert report["Checkout Practice"]["metrics"]["Highest finish"] == 110
    assert report["Kup"]["metrics"]["Finals"] == 1
    assert report["Kup duel"]["metrics"]["Lost duels"] == 0
    ok(c.post("sync", json=[dict(batch[1], op=str(uuid4()), base=1, payload=None)]))
    assert (
        next(r for r in ok(c.get("statistics/modes?days=7")) if r["mode"] == "Cricket")[
            "count"
        ]
        == 1
    )


def test_stat_trend_and_identity():
    from .analytics import reports

    ids = [str(uuid4()), str(uuid4())]
    data = [
        (
            "modeResults",
            {
                "mode": "Highscore",
                "players": [
                    dict(name="Same", profileID=i, score=n, won=True) for i in ids
                ],
            },
            n,
        )
        for n in reversed(range(12))
    ]
    rows = reports(data)
    assert len(rows) == 2
    assert rows[0]["history"] == list(range(12))
    assert rows[0]["metrics"]["Last 5 − prior 5"] == 5


def test_three_digit_checkout_targets():
    from .analytics import reports

    rows = reports(
        [
            (
                "modeResults",
                {
                    "mode": "Checkout Practice",
                    "players": [
                        dict(
                            name="Demo",
                            score=170,
                            won=True,
                            fields={"170": {"attempts": 1, "hits": 1}},
                        )
                    ],
                },
                1,
            )
        ]
    )
    assert rows[0]["targets"] == [dict(target="170", attempts=1, hits=1)]


def test_hit_map_sources():
    from .analytics import reports

    data = [
        (
            "matches",
            dict(
                players=[
                    dict(
                        name="A",
                        dartsThrown=10,
                        analytics=dict(
                            hits={
                                "83": 2,
                                "1": 1,
                                "102": 1,
                                "101": 1,
                                "103": 4,
                                "0": 4,
                                "82": -1,
                            }
                        ),
                    )
                ]
            ),
            1,
        ),
        (
            "web",
            dict(players=[dict(name="A", thrown=5, heat={"83": 1, "82": 2, "1": 1})]),
            2,
        ),
        ("matches", dict(players=[dict(name="A", dartsThrown=3)]), 3),
    ]
    report = reports(data)[0]
    assert report["heat"] == {"83": 3, "82": 2, "101": 1, "102": 1, "1": 2}
    assert report["metrics"]["Coverage %"] == 50
    assert reports([data[2]])[0]["heat"] == {}


def test_live_map_undo_and_tv_settings(clients):
    c, tv, _ = clients
    register(c)
    match = ok(c.post("matches", json=dict(names=["Demo"])))
    mid = match["matchId"]
    did = ok(c.post("displays/pair/" + mid, json=ok(tv.post("displays"))))["id"]
    prefs = dict(heatmap=True, clock=True, sound=True, animation=False)
    ok(c.put("displays/" + did + "/" + mid, json=prefs))
    assert ok(tv.get("screen"))["settings"].items() >= prefs.items()

    def action(base, kind, value, m=1):
        return ok(
            c.post(
                "matches/" + mid + "/events",
                json=dict(
                    op=str(uuid4()),
                    base=base,
                    action=dict(kind=kind, value=value, multiplier=m),
                ),
            )
        )

    assert action(1, "visit", 180)["players"][0].get("heat", {}) == {}
    assert action(2, "dart", 20, 3)["players"][0]["heat"] == {"83": 1}
    assert action(3, "dart", 25, 2)["players"][0]["heat"] == {"83": 1, "102": 1}
    assert action(4, "undo", 0)["players"][0]["heat"] == {"83": 1}
    assert action(5, "dart", 0)["players"][0]["heat"] == {"83": 1, "1": 1}
    assert ok(tv.get("screen"))["state"]["players"][0]["heat"] == {"83": 1, "1": 1}


def test_tv_performance():
    from .main import ModeFrame, mode_state

    old = dict(mode="Cricket", names=["A"], scores=[4])
    assert mode_state(ModeFrame(**old))["mode"]["performance"] is None
    counters = dict(darts=3, hits=2, marks=4, eliminations=0, best=0, count=0)
    frame = ModeFrame(**old, performance=[counters])
    assert mode_state(frame)["mode"]["performance"] == [counters]
    from fastapi import HTTPException

    with pytest.raises(HTTPException) as error:
        mode_state(ModeFrame(**old, performance=[]))
    assert error.value.status_code == 422
