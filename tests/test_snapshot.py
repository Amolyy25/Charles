import gzip
import hashlib
import random
import struct
import subprocess
import sys
from datetime import UTC, timedelta
from pathlib import Path

import pytest
from sqlalchemy.orm import Session

from app import snapshot
from app.db import make_engine, utcnow
from app.models import Entry
from app.normalize import hash8

ROOT = Path(__file__).parent.parent


def test_exact_binary_layout():
    a, b, c = b"\x00" * 7 + b"\x02", b"\x00" * 7 + b"\x01", b"\xff" * 8
    data = snapshot.build([a, b, a], [c], version=0x01020304)
    assert data == (
        b"LNKSF1" + struct.pack(">III", 0x01020304, 2, 1) + b + a + c  # triés, dédoublonnés
    )


def test_sorted_and_dedup():
    rnd = random.Random(1)
    hs = [rnd.randbytes(8) for _ in range(500)]
    snap = snapshot.Snapshot(snapshot.build(hs + hs[:50], [], 1))
    assert snap.n_domains == 500
    raw = snap._data[18:]
    items = [raw[i : i + 8] for i in range(0, len(raw), 8)]
    assert items == sorted(set(hs))


def test_search_hits_and_misses():
    rnd = random.Random(2)
    doms = [rnd.randbytes(8) for _ in range(3000)]
    urls = [rnd.randbytes(8) for _ in range(2000)]
    snap = snapshot.Snapshot(snapshot.build(doms, urls, 7))
    assert all(snap.has_domain(h) for h in doms)
    assert all(snap.has_url(h) for h in urls)
    assert not any(snap.has_domain(h) for h in urls)  # les deux sections sont indépendantes
    assert not any(snap.has_url(h) for h in doms)
    assert not any(snap.has_domain(rnd.randbytes(8)) for _ in range(2000))


def test_empty_snapshot():
    snap = snapshot.Snapshot(snapshot.build([], [], 5))
    assert (snap.n_domains, snap.n_urls) == (0, 0)
    assert not snap.has_domain(b"\x00" * 8) and not snap.has_url(b"\x00" * 8)


@pytest.mark.parametrize(
    "mutate",
    [lambda d: d[:10], lambda d: b"XXXXXX" + d[6:], lambda d: d[:-1], lambda d: d + b"\x00"],
    ids=["short", "magic", "truncated", "trailing"],
)
def test_reader_rejects_corrupt(mutate):
    data = snapshot.build([b"\x01" * 8], [b"\x02" * 8], 1)
    with pytest.raises(snapshot.InvalidSnapshot):
        snapshot.Snapshot(mutate(data))


def test_build_rejects_wrong_hash_length():
    with pytest.raises(ValueError):
        snapshot.build([b"123"], [], 1)


@pytest.fixture
def session(tmp_path):
    with Session(make_engine(tmp_path / "t.db")) as s:
        yield s


def _add(s, kind, value, expires_at):
    now = utcnow()
    s.add(Entry(kind=kind, value_normalized=value, hash8=hash8(value), verdict="malicious",
                score=70, sources=["x"], first_seen=now, last_seen=now, expires_at=expires_at))


def test_generate_from_db_excludes_expired_and_is_atomic(session, tmp_path):
    now = utcnow()
    _add(session, "domain", "bad.example", now + timedelta(days=1))
    _add(session, "url", "bad.example/p", now + timedelta(days=1))
    _add(session, "domain", "old.example", now - timedelta(seconds=1))
    session.commit()

    out = tmp_path / "snap" / "snapshot.bin"
    meta = snapshot.generate(session, out, now)

    data = out.read_bytes()
    assert sorted(p.name for p in out.parent.iterdir()) == ["snapshot.bin"]  # pas de tmp résiduel
    assert (meta.n_domains, meta.n_urls, meta.size_bytes) == (1, 1, len(data))
    assert meta.sha256 == hashlib.sha256(data).hexdigest()
    snap = snapshot.Snapshot(data)
    assert snap.has_domain(hash8("bad.example")) and snap.has_url(hash8("bad.example/p"))
    assert not snap.has_domain(hash8("old.example"))
    assert snap.version == int(now.replace(tzinfo=UTC).timestamp())


def _verify(path, *extra):
    return subprocess.run(
        [sys.executable, "-I", str(ROOT / "scripts" / "verify_snapshot.py"), str(path), *extra],
        capture_output=True, text=True,
    )


def test_verify_script_ok_and_gzip(tmp_path):
    rnd = random.Random(3)
    doms = [rnd.randbytes(8) for _ in range(300)]
    path = tmp_path / "s.bin"
    path.write_bytes(snapshot.build(doms, [rnd.randbytes(8) for _ in range(100)], 9))
    r = _verify(path, "--domain", doms[0].hex(), "--url", "00" * 8)
    assert r.returncode == 0, r.stderr
    assert f"TROUVÉ  domain {doms[0].hex()}" in r.stdout and "absent  url" in r.stdout

    gz = tmp_path / "s.gz"
    gz.write_bytes(gzip.compress(path.read_bytes()))
    assert _verify(gz).returncode == 0


def test_verify_script_detects_unsorted(tmp_path):
    bad = tmp_path / "bad.bin"
    bad.write_bytes(b"LNKSF1" + struct.pack(">III", 1, 2, 0) + b"\x02" * 8 + b"\x01" * 8)
    r = _verify(bad)
    assert r.returncode != 0 and "non trié" in r.stderr
