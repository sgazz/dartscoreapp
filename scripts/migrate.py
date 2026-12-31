"""Inspect LocalBackup v1. Upload only on explicit confirmation to a linked personal account."""

import argparse
import base64
import collections
import datetime
import getpass
import hashlib
import json
import plistlib
from pathlib import Path
from uuid import UUID, uuid5
import httpx


def normalize(value):
    if isinstance(value, datetime.datetime):
        # Swift JSONEncoder uses the 2001 reference date, not the Unix epoch.
        return (value - datetime.datetime(2001, 1, 1)).total_seconds()
    if isinstance(value, bytes):
        return base64.b64encode(value).decode()
    if isinstance(value, dict):
        return {k: normalize(v) for k, v in value.items()}
    if isinstance(value, list):
        return [normalize(v) for v in value]
    return value


def convert(raw, account):
    if raw.get("version") != 1:
        raise ValueError("Unsupported LocalBackup version")
    seen = {}

    def put(kind, key, payload):
        uid = UUID(str(key))
        item = normalize(payload)
        if (kind, uid) in seen and seen[kind, uid] != item:
            raise ValueError(f"Duplicate conflicting {kind} ID {uid}")
        seen[kind, uid] = item

    for kind in ("profiles", "matches", "modeResults", "career"):
        for row in raw.get(kind, []):
            put(kind, row["id"], row)
    referenced = {
        UUID(a["id"])
        for record in raw.get("career", [])
        for a in record.get("attachments", [])
    }
    if referenced != {UUID(a) for a in raw.get("attachments", {})}:
        raise ValueError("Attachment manifest mismatch")
    for key, data in raw.get("attachments", {}).items():
        put(
            "attachments",
            key,
            dict(bytes=data, sha256=hashlib.sha256(data).hexdigest()),
        )
    for key, card in raw.get("cards", {}).items():
        put("cards", key, card)
    for kind in ("game", "settings", "setup", "cup"):
        if kind in raw:
            put(kind, raw[kind].get("id", uuid5(account, kind)), raw[kind])
    for (kind, uid), value in seen.items():
        digest = hashlib.sha256(
            json.dumps(value, sort_keys=True, allow_nan=False).encode()
        ).hexdigest()
        yield dict(
            id=str(uid),
            kind=kind,
            op=str(uuid5(account, kind + str(uid) + digest)),
            base=0,
            payload=value,
        )


def migrate(client, rows, apply):
    latest = {}
    after = 0
    while True:
        page = client.get("sync", params={"after": after}).raise_for_status().json()
        for entry in page:
            latest[entry["kind"], entry["id"]] = entry["payload"]
            after = entry["seq"]
        if len(page) < 100:
            break
    conflicts = []
    pending = []
    for item in rows:
        k = item["kind"], item["id"]
        if k not in latest:
            pending.append(item)
        elif latest[k] != item["payload"]:
            conflicts.append(k)
    print(
        json.dumps(
            dict(
                new=len(pending),
                unchanged=len(rows) - len(pending) - len(conflicts),
                conflicts=conflicts,
            )
        )
    )
    if conflicts:
        raise ValueError("Resolve conflicts before import")
    if apply:
        for i in range(0, len(pending), 20):
            client.post("sync", json=pending[i : i + 20]).raise_for_status()
        return migrate(client, rows, False)
    return len(pending)


def main():
    cli = argparse.ArgumentParser()
    cli.add_argument("archive", type=Path)
    cli.add_argument("--server")
    cli.add_argument("--name")
    cli.add_argument("--apply", action="store_true")
    args = cli.parse_args()
    raw = plistlib.loads(args.archive.read_bytes())
    rows = list(convert(raw, UUID(int=0)))
    print(json.dumps(collections.Counter(item["kind"] for item in rows)))
    if not args.server and not args.apply:
        return
    if not args.server or not args.server.startswith("https://") or not args.name:
        cli.error("Use an HTTPS server and --name")
    with httpx.Client(
        base_url=args.server.rstrip("/") + "/api/v1/",
        headers={"X-Dart-Client": "1"},
        timeout=45,
        trust_env=False,
    ) as c:
        auth = (
            c.post("auth/login", json=dict(name=args.name, password=getpass.getpass()))
            .raise_for_status()
            .json()
        )
        try:
            rows = list(convert(raw, UUID(auth["account"])))
            if migrate(c, rows, args.apply) and args.apply:
                raise ValueError("Read-back incomplete")
        finally:
            c.delete("devices/" + auth["session"]).raise_for_status()


if __name__ == "__main__":
    main()
