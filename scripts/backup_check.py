"""Read-only age dump verification, with optional append-only local replication."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import tempfile
import time


def checksum(path):
    if path.is_symlink() or not path.is_file() or path.stat().st_size == 0:
        raise ValueError("missing or empty archive")
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def verify(path):
    manifest = path.with_suffix(".sha256")
    if manifest.is_symlink() or not manifest.is_file() or manifest.stat().st_size > 128:
        raise ValueError("missing checksum")
    digest = checksum(path)
    if manifest.read_text("ascii").strip() != digest:
        raise ValueError("checksum mismatch")
    return digest


def replicate(path, digest, folder):
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    destination = folder / path.name
    manifest = destination.with_suffix(".sha256")
    if destination.exists() or manifest.exists():
        if verify(destination) != digest:
            raise ValueError("different destination archive")
        return
    with tempfile.TemporaryDirectory(dir=folder) as temp:
        staged = Path(temp) / path.name
        with staged.open("xb") as out, path.open("rb") as source:
            shutil.copyfileobj(source, out)
            out.flush()
            os.fsync(out.fileno())
        if checksum(staged) != digest:
            raise ValueError("copy mismatch")
        stamp = staged.with_suffix(".sha256")
        stamp.write_text(digest, encoding="ascii")
        # Hard links within the destination filesystem never overwrite existing files.
        os.link(staged, destination)
        os.link(stamp, manifest)
        if verify(destination) != digest:
            raise ValueError("destination changed")


def audit(folder, now, max_hours=36, mirror=None):
    checked, bad, newest, size = 0, [], None, 0
    for archive in sorted(folder.glob("dart-*.dump.age")):
        try:
            digest = verify(archive)
            meta = archive.stat()
            if meta.st_mtime > now + 300:
                raise ValueError("future timestamp")
            if mirror is not None:
                replicate(archive, digest, mirror)
            checked += 1
            size += meta.st_size
            newest = max(newest or 0, meta.st_mtime)
        except (OSError, ValueError):
            bad.append(archive.name)
    age = max(0, now - newest) / 3600 if newest is not None else None
    return dict(
        ok=not bad and age is not None and age <= max_hours,
        verified=checked,
        bytes=size,
        ageHours=round(age, 2) if age is not None else None,
        failed=bad,
    )


if __name__ == "__main__":
    os.umask(0o077)
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("folder", type=Path)
    cli.add_argument("--mirror", type=Path)
    cli.add_argument("--max-hours", type=int, default=36)
    args = cli.parse_args()
    if not args.folder.is_dir() or args.max_hours <= 0:
        cli.error("Expected an existing backup directory and positive age limit")
    if args.mirror and (
        args.folder.resolve() == args.mirror.resolve()
        or args.mirror.is_relative_to(args.folder)
    ):
        cli.error("Choose an independent mirror")
    result = audit(args.folder, time.time(), args.max_hours, args.mirror)
    print(json.dumps(result))
    raise SystemExit(0 if result["ok"] else 1)
