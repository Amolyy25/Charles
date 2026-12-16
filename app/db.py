import time
from datetime import UTC, datetime
from pathlib import Path

from sqlalchemy import Engine, create_engine, event
from sqlalchemy.exc import OperationalError
from sqlalchemy.orm import Session, sessionmaker

from app.config import get_settings
from app.models import Base


def utcnow() -> datetime:
    """UTC naïf : SQLite ne conserve pas les fuseaux, donc tout est en UTC."""
    return datetime.now(UTC).replace(tzinfo=None)


def make_engine(db_path: Path) -> Engine:
    db_path.parent.mkdir(parents=True, exist_ok=True)
    engine = create_engine(f"sqlite:///{db_path}")

    @event.listens_for(engine, "connect")
    def _pragmas(dbapi_conn, _record):
        cur = dbapi_conn.cursor()
        cur.execute("PRAGMA journal_mode=WAL")
        cur.execute("PRAGMA synchronous=NORMAL")
        cur.execute("PRAGMA busy_timeout=10000")
        cur.close()

    for attempt in range(5):  # api et ingest peuvent créer le schéma en même temps au premier démarrage
        try:
            Base.metadata.create_all(engine)
            break
        except OperationalError:
            if attempt == 4:
                raise
            time.sleep(0.2)
    return engine


_session_factory: sessionmaker[Session] | None = None


def get_session_factory() -> sessionmaker[Session]:
    global _session_factory
    if _session_factory is None:
        _session_factory = sessionmaker(make_engine(get_settings().db_path))
    return _session_factory
