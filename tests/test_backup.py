import os
import sqlite3
import subprocess
import sys
from datetime import timedelta
from pathlib import Path

from sqlalchemy.orm import Session

from app.db import make_engine, utcnow
from app.models import Entry
from app.normalize import hash8

SCRIPT = Path(__file__).parent.parent / "scripts" / "backup_db.py"


def _run(data_dir, *args):
    return subprocess.run([sys.executable, "-I", str(SCRIPT), *args], capture_output=True, text=True,
                          env={**os.environ, "DATA_DIR": str(data_dir)})


def test_backup_is_consistent_and_pruned(tmp_path):
    now = utcnow()
    with Session(make_engine(tmp_path / "charles.db")) as s:
        s.add(Entry(kind="domain", value_normalized="evil.example", hash8=hash8("evil.example"),
                    verdict="malicious", score=70, sources=["x"], first_seen=now, last_seen=now,
                    expires_at=now + timedelta(days=1)))
        s.commit()

    paths = []
    for _ in range(4):
        r = _run(tmp_path, "--keep", "2")
        assert r.returncode == 0, r.stderr
        paths.append(Path(r.stdout.strip()))

    left = sorted((tmp_path / "backups").glob("charles-*.db"))
    assert left == sorted(paths)[-2:]
    con = sqlite3.connect(left[-1])
    assert con.execute("SELECT value_normalized FROM entries").fetchall() == [("evil.example",)]
    con.close()


def test_backup_missing_db(tmp_path):
    r = _run(tmp_path)
    assert r.returncode != 0 and "introuvable" in r.stderr


def test_backup_rejects_keep_below_one(tmp_path):
    r = _run(tmp_path, "--keep", "0")
    assert r.returncode != 0 and ">= 1" in r.stderr
