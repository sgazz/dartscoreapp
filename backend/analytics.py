"""Read-only aggregates. The caller supplies workspace-filtered, current records."""

from collections import defaultdict
from math import isfinite
from uuid import UUID

MODES = (
    "X01",
    "Cricket",
    "Highscore",
    "Shanghai",
    "Killer",
    "Around the Clock",
    "Bob’s 27",
    "Checkout Practice",
    "Kup",
    "Kup duel",
)


def number(value):
    return type(value) in (float, int) and abs(value) < 1e12 and isfinite(value)


def hit_map(players):
    counts = defaultdict(int)
    for player in players:
        analytics = player.get("analytics")
        source = (
            analytics.get("hits") if isinstance(analytics, dict) else player.get("heat")
        )
        if not isinstance(source, dict):
            continue
        for key, count in source.items():
            if (
                not isinstance(key, str)
                or not key.isascii()
                or not key.isdecimal()
                or len(key) > 3
            ):
                continue
            if type(count) is not int or not 0 < count <= 10000000:
                continue
            segment, ring = divmod(int(key), 4)
            if segment == 0 and ring in (1, 2, 3):
                counts["1"] += count
            elif (1 <= segment <= 20 and ring > 0) or (
                segment == 25 and ring in (1, 2)
            ):
                counts[str(int(key))] += count
    return dict(counts)


def aggregate(mode, rows):
    metrics = {}
    players = [r[1] for r in rows]

    def values(key):
        return [p[key] for p in players if number(p.get(key))]

    def add(key, value):
        if value is not None:
            metrics[key] = round(value, 2)

    def mean(key):
        v = values(key)
        return sum(v) / len(v) if v else None

    def ratio(a, b):
        return 100 * a / b if b else None

    wins = [won for _, _, won in rows if type(won) is bool]
    if wins and mode not in ("Around the Clock", "Bob’s 27"):
        add("Wins", sum(wins))
        add("Success %", ratio(sum(wins), len(wins)))
        streak = best = 0
        for win in wins:
            streak = streak + 1 if win else 0
            best = max(best, streak)
        add("Best streak", best)
    darts = sum(values("darts"))
    if darts:
        add("Darts", darts)
        if values("hits"):
            add("Hit %", ratio(sum(values("hits")), darts))
    trend = None
    if mode == "X01":
        valid = [
            p
            for p in players
            if number(p.get("avg")) and number(p.get("darts")) and p["darts"] > 0
        ]
        if valid:
            add(
                "3 dart AVG",
                sum(p["avg"] * p["darts"] for p in valid)
                / sum(p["darts"] for p in valid),
            )
        add("Best visit", max(values("bestVisit"), default=None))
        add("Highest checkout", max(values("highestCheckout"), default=None))
        add("Mean F9", mean("firstNineAverage"))
        add("Mean checkout %", mean("checkoutPercentage"))
        for key, label in (
            ("tonPlus", "100–139"),
            ("tonFortyPlus", "140–179"),
            ("maximums", "180"),
        ):
            if values(key):
                add(label, sum(values(key)))
        trend = "avg"
    elif mode == "Cricket":
        if darts:
            add("MPR", 3 * sum(values("marks")) / darts)
        add("Marks", sum(values("marks")))
        if values("closedFields"):
            add("Closed targets", sum(values("closedFields")))
        trend = "mpr"
    elif mode == "Killer":
        add("Eliminations", sum(values("eliminations")))
        add("Lives lost", sum(values("livesLost")))
        if values("attacks"):
            add("Attack %", ratio(sum(values("attackHits")), sum(values("attacks"))))
        add("Fastest killer", min(values("killerAt"), default=None))
        trend = "eliminations"
    elif mode == "Around the Clock":
        add("Fewest darts", min(values("darts"), default=None))
        add("Mean darts", mean("darts"))
        add("Fastest seconds", min(values("elapsedSeconds"), default=None))
        trend = "darts"
    elif mode == "Kup":
        add("Best place", min(values("placement"), default=None))
        add("Finals", sum(v <= 2 for v in values("placement")))
        trend = "placement"
    elif mode == "Kup duel":
        add("Lost duels", len(wins) - sum(wins))
        trend = "success"
    elif mode == "Checkout Practice":
        add(
            "Highest finish",
            max(
                (p["score"] for _, p, w in rows if w and number(p.get("score"))),
                default=None,
            ),
        )
        trend = "success"
    else:
        add("Best score", max(values("score"), default=None))
        add("Mean score", mean("score"))
        trend = "score"
        if mode == "Highscore":
            rounds = [
                x
                for p in players
                if isinstance(p.get("rounds"), list)
                for x in p["rounds"]
                if number(x)
            ]
            add("Best round", max(rounds, default=None))
            if rounds:
                add("Mean round", sum(rounds) / len(rounds))
        if mode == "Shanghai":
            add("Shanghai finishes", sum(p.get("shanghai") is True for p in players))
            add("Triples", sum(values("triples")))
        if mode == "Bob’s 27":
            add("Doubles", sum(values("doubles")))
    targets = defaultdict(lambda: [0, 0])
    aim = any(isinstance(p.get("intended"), dict) and p["intended"] for p in players)
    for p in players:
        fields = p.get("intended" if aim else "fields")
        if not isinstance(fields, dict):
            continue
        for key, cell in fields.items():
            if (
                not isinstance(cell, dict)
                or not isinstance(key, str)
                or not key.isdecimal()
                or len(key) > 3
                or not 1 <= int(key) <= (170 if mode == "Checkout Practice" else 25)
            ):
                continue
            hits, tries = cell.get("hits"), cell.get("attempts")
            if (
                type(hits) is int
                and type(tries) is int
                and 0 <= hits <= tries
                and 0 < tries <= 10000000
            ):
                targets[key][0] += hits
                targets[key][1] += tries
    history = [round(p[trend], 2) for p in players if number(p.get(trend))][-20:]
    if len(history) >= 10:
        add("Last 5 − prior 5", (sum(history[-5:]) - sum(history[-10:-5])) / 5)
    heat = hit_map(players) if mode == "X01" else {}
    if heat:
        recorded = sum(heat.values())
        add("Mapped darts", recorded)
        add("Recorded misses", heat.get("1", 0))
        add("Miss %", ratio(heat.get("1", 0), recorded))
        if darts >= recorded:
            add("Coverage %", ratio(recorded, darts))
    return dict(
        heat=heat,
        count=len(rows),
        metrics=metrics,
        trend=trend,
        history=history,
        targets=[
            dict(target=k, hits=h, attempts=n)
            for k, (h, n) in sorted(targets.items(), key=lambda t: int(t[0]))
        ],
    )


def reports(records):
    groups = defaultdict(list)
    for kind, payload, timestamp in records:
        if not isinstance(payload, dict):
            continue
        mode = payload.get("mode") if kind == "modeResults" else "X01"
        if mode not in MODES or payload.get("status", "completed") not in (
            "completed",
            None,
        ):
            continue
        players = payload.get("players")
        if not isinstance(players, list) or not 1 <= len(players) <= 32:
            continue
        for index, p in enumerate(players):
            if not isinstance(p, dict) or not isinstance(p.get("name"), str):
                continue
            name = p["name"].strip()[:100]
            if not name:
                continue
            try:
                identity = str(UUID(str(p["profileID"])))
            except (KeyError, ValueError):
                identity = "name/" + name
            p = dict(p)
            won = p.get("won")
            if kind == "web":
                won = index == payload.get("winner")
                p.update(
                    darts=p.get("thrown"),
                    bestVisit=p.get("highest"),
                    maximums=p.get("maxima"),
                    tonPlus=p.get("tons"),
                    tonFortyPlus=p.get("big"),
                    firstNineAverage=p.get("f9"),
                )
            elif kind == "matches":
                won = (
                    name == payload.get("winnerName")
                    if payload.get("winnerName")
                    else None
                )
                p["darts"] = p.get("dartsThrown")
            p["avg"] = p.get("average")
            if number(p.get("marks")) and number(p.get("darts")) and p["darts"] > 0:
                p["mpr"] = 3 * p["marks"] / p["darts"]
            if type(won) is bool:
                p["success"] = 100 if won else 0
            groups[mode, identity].append((timestamp, p, won))
    output = []
    for (mode, identity), rows in sorted(groups.items()):
        rows.sort(key=lambda r: r[0])
        output.append(
            dict(
                mode=mode,
                player=identity,
                name=rows[-1][1]["name"],
                **aggregate(mode, rows),
            )
        )
    return output
