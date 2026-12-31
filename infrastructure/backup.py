"""Backup with standard libpq environment variables. Only restore to a new drill database."""

import argparse
import datetime
import hashlib
import os
import pathlib
import secrets
import subprocess
import tempfile
import time
import pyrage
from pyrage import x25519

Path = pathlib.Path
os.umask(0o077)


def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def backup(folder):
    folder.mkdir(parents=True, exist_ok=True)
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%S")
    final = folder / ("dart-" + stamp + "-" + secrets.token_hex(4) + ".dump.age")
    key = x25519.Recipient.from_str(os.environ["AGE_RECIPIENT"])
    with tempfile.TemporaryDirectory(dir=folder) as temp:
        tmp = Path(temp) / "dump.age"
        with subprocess.Popen(
            ["pg_dump", "-Fc", "--no-owner", "--no-acl"], stdout=subprocess.PIPE
        ) as process:
            with tmp.open("wb") as out:
                pyrage.encrypt_io(process.stdout, out, [key])
            if process.wait() != 0:
                raise RuntimeError("pg_dump failed")
        checksum = digest(tmp)
        tmp.rename(final)
        final.with_suffix(".sha256").write_text(checksum)
    print(final, flush=True)
    return final


def restore(path):
    if digest(path) != path.with_suffix(".sha256").read_text().strip():
        raise ValueError("Damaged archive")
    dest = "dart_restore_" + secrets.token_hex(10)
    secret = x25519.Identity.from_str(
        Path(os.environ["AGE_IDENTITY_FILE"]).read_text().strip()
    )
    with tempfile.TemporaryDirectory() as tmp:
        dump = Path(tmp) / "archive"
        pyrage.decrypt_file(str(path), str(dump), [secret])
        subprocess.run(["createdb", dest], check=True)
        subprocess.run(
            [
                "pg_restore",
                "--no-owner",
                "--no-acl",
                "--single-transaction",
                "-d",
                dest,
                str(dump),
            ],
            check=True,
        )
        subprocess.run(
            [
                "psql",
                "-X",
                "-v",
                "ON_ERROR_STOP=1",
                "-d",
                dest,
                "-c",
                "UPDATE sessions SET deadline=now(); DELETE FROM displays; SELECT count(*) FROM matches;",
            ],
            check=True,
        )
    print(dest, flush=True)


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("mode", choices=["backup", "schedule", "restore-test"])
    cli.add_argument("path", type=Path)
    args = cli.parse_args()
    if args.mode == "restore-test":
        restore(args.path)
    else:
        while True:
            backup(args.path)
            if args.mode != "schedule":
                break
            time.sleep(int(os.environ.get("BACKUP_INTERVAL_SECONDS", "86400")))
