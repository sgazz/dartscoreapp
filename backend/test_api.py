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
