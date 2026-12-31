from scripts.backup_check import audit, checksum


def test_readonly_mirror(tmp_path):
    source = tmp_path / "source"
    target = tmp_path / "target"
    source.mkdir()
    item = source / "dart-demo.dump.age"
    item.write_bytes(b"synthetic")
    now = item.stat().st_mtime
    assert not audit(source, now)["ok"]
    item.with_suffix(".sha256").write_text(checksum(item))
    for _ in range(2):
        assert audit(source, now, mirror=target)["verified"] == 1
    assert not audit(source, now + 37 * 3600)["ok"]
    (target / item.name).write_bytes(b"different")
    assert not audit(source, now, mirror=target)["ok"]
    assert (target / item.name).read_bytes() == b"different"
    assert item.read_bytes() == b"synthetic"


def test_reject_corruption(tmp_path):
    assert not audit(tmp_path, 0)["ok"]
    item = tmp_path / "dart-invalid.dump.age"
    item.write_bytes(b"synthetic")
    item.with_suffix(".sha256").write_text("wrong")
    assert not audit(tmp_path, item.stat().st_mtime)["ok"]
