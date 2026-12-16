import pytest
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.db import make_engine, utcnow
from app.models import Entry
from app.normalize import hash8


def _entry(value="evil.example", **kw):
    now = utcnow()
    base = dict(
        kind="domain", value_normalized=value, hash8=hash8(value), verdict="malicious",
        score=70, sources=["openphish"], first_seen=now, last_seen=now, expires_at=now,
    )
    return Entry(**{**base, **kw})


@pytest.fixture
def engine(tmp_path):
    return make_engine(tmp_path / "t.db")


def test_wal_enabled(engine):
    with engine.connect() as c:
        assert c.execute(text("PRAGMA journal_mode")).scalar() == "wal"


def test_entry_roundtrip_and_unique(engine):
    with Session(engine) as s:
        s.add(_entry())
        s.commit()
        got = s.query(Entry).one()
        assert got.sources == ["openphish"] and len(got.hash8) == 8
        s.add(_entry())
        with pytest.raises(IntegrityError):
            s.commit()


def test_constraints_reject_bad_values(engine):
    for bad in (dict(score=101), dict(verdict="safe"), dict(kind="ip"), dict(hash8=b"123")):
        with Session(engine) as s:
            s.add(_entry(**bad))
            with pytest.raises(IntegrityError):
                s.commit()
