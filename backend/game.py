from uuid import uuid4
from typing import Literal
from pydantic import BaseModel, Field, ConfigDict
from fastapi import HTTPException


# Preserve CheckoutTable.makeFinishes ordering, including its first-match tie break.
def target(n, m):
    if not n:
        return "MISS"
    if n == 25:
        return "Bull" if m == 2 else "25"
    return "SDT"[m - 1] + str(n)


def finishes():
    def ring(m):
        return [(i * m, target(i, m)) for i in range(20, 0, -1)]

    doubles = ring(2) + [(50, "Bull")]
    setup = ring(3) + [(50, "Bull"), (25, "25")] + ring(1) + ring(2)
    result = {v: [label] for v, label in doubles}
    for d, last in doubles:
        for a, first in setup:
            result.setdefault(d + a, [first, last])
    for d, last in doubles:
        for a, first in setup:
            for b, second in setup:
                result.setdefault(d + a + b, [first, second, last])
    return result


ROUTES = finishes()
VALUES = {n * m for n in range(21) for m in (1, 2, 3)} | {25, 50}
TOTALS = [{0}]
for _ in range(3):
    TOTALS.append({a + b for a in TOTALS[-1] for b in VALUES})


class NewGame(BaseModel):
    names: list[str] = Field(min_length=1, max_length=4)
    game: Literal[301, 501, 701] = 501
    doubleOut: bool = True
    legs: int = Field(2, ge=1, le=99)
    sets: int = Field(1, ge=1, le=99)
    first: int = Field(0, ge=0, le=3)


class Move(BaseModel):
    model_config = ConfigDict(extra="forbid")
    kind: Literal[
        "dart", "visit", "remaining", "undo", "pause", "resume", "abandon", "takeover"
    ]
    value: int = Field(0, ge=0, le=701)
    multiplier: int = Field(1, ge=1, le=3)
    used: int = Field(3, ge=1, le=3)
    double: bool = False


def check(ok, reason="Invalid move"):
    if not ok:
        raise HTTPException(422, reason)


def start(g):
    check(g.first < len(g.names) and all(0 < len(n.strip()) <= 60 for n in g.names))
    return dict(
        game=g.game,
        heatVersion=1,
        doubleOut=g.doubleOut,
        legs=g.legs,
        sets=g.sets,
        active=g.first,
        starter=g.first,
        status="active",
        darts=[],
        total=0,
        event="match.started",
        players=[
            dict(
                id=str(uuid4()),
                name=n.strip(),
                score=g.game,
                legs=0,
                sets=0,
                points=0,
                thrown=0,
                wins=0,
                highest=0,
                tons=0,
                big=0,
                maxima=0,
            )
            for n in g.names
        ],
    )


def public(s):
    if "mode" in s:
        return s
    p = s["players"][s["active"]]
    route = ROUTES.get(p["score"], [])
    show = (
        s["doubleOut"] and s["status"] == "active" and len(route) <= 3 - len(s["darts"])
    )
    return dict(s, checkout=route if show else [])


def play(s, a):
    check(s["status"] in ("active", "paused"), "Match closed")
    if a.kind in ("pause", "resume", "abandon"):
        s["status"] = dict(pause="paused", resume="active", abandon="abandoned")[a.kind]
        s["event"] = "match." + s["status"]
        return
    check(s["status"] == "active")
    p = s["players"][s["active"]]
    v = a.value
    s.pop("previous", None)
    if a.kind == "dart":
        check((v <= 20 or v == 25 and a.multiplier <= 2) and (v or a.multiplier == 1))
        heat = p.setdefault("heat", {})
        key = str(v * 4 + a.multiplier if v else 1)
        heat[key] = heat.get(key, 0) + 1
        s["darts"].append(target(v, a.multiplier))
        v *= a.multiplier
        used = len(s["darts"])
        double = a.multiplier == 2
    else:
        check(a.kind in ("visit", "remaining") and not s["darts"])
        if a.kind == "remaining":
            v = p["score"] - v
        used, double = a.used, a.double
        check(v in TOTALS[used])
        if s["doubleOut"] and p["score"] == v:
            check(
                double
                and any(v - d in TOTALS[used - 1] for d in [*range(2, 41, 2), 50])
            )
    if a.kind == "dart" and s["doubleOut"] and p["score"] <= 50 and double:
        p["attempts"] = p.get("attempts", 0) + 1
    p["score"] -= v
    s["total"] += v
    bust = (
        p["score"] < 0
        or s["doubleOut"]
        and (p["score"] == 1 or p["score"] == 0 and not double)
    )
    if not bust and p["score"] and a.kind == "dart" and used < 3:
        s["event"] = "dart.recorded"
        return
    if bust:
        p["score"] += s["total"]
    points = 0 if bust else s["total"]
    if p["thrown"] + used <= 9:
        p["firstPoints"] = p.get("firstPoints", 0) + points
        p["f9"] = p["firstPoints"] * 3 / (p["thrown"] + used)
    if p["score"] == 0 and (a.kind == "dart" or double):
        p["hits"] = p.get("hits", 0) + 1
        if a.kind != "dart":
            p["attempts"] = p.get("attempts", 0) + 1
    if p.get("attempts"):
        p["co"] = 100 * p.get("hits", 0) / p["attempts"]
    p["points"] += points
    p["thrown"] += used
    p["average"] = p["points"] * 3 / p["thrown"]
    for key, limit in [("tons", 100), ("big", 140), ("maxima", 180)]:
        p[key] += int(
            points >= limit
            and (key == "maxima" or points < (140 if key == "tons" else 180))
        )
    s["previous"] = dict(player=s["active"], darts=s["darts"], total=points)
    s.update(darts=[], total=0, event="bust.detected" if bust else "visit.completed")
    if p["score"]:
        s["active"] = (s["active"] + 1) % len(s["players"])
        return
    p["highest"] = max(p["highest"], points)
    p["legs"] += 1
    p["wins"] += 1
    s["event"] = "leg.completed"
    if p["legs"] >= s["legs"]:
        p["sets"] += 1
        if p["sets"] >= s["sets"]:
            s.update(status="completed", event="match.completed", winner=s["active"])
            return
        for player in s["players"]:
            player["legs"] = 0
        s["event"] = "set.completed"
    for player in s["players"]:
        player["score"] = s["game"]
    s["starter"] = (s["starter"] + 1) % len(s["players"])
    s["active"] = s["starter"]
