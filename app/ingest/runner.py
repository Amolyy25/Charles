"""Orchestration de l'ingestion.

  python -m app.ingest.runner          # une ingestion (commande « forcer »)
  python -m app.ingest.runner --loop   # boucle (conteneur `ingest`)
"""

import argparse
import fcntl
import logging
import time
from collections import defaultdict
from contextlib import contextmanager
from datetime import datetime, timedelta
from pathlib import Path

import httpx
from sqlalchemy import delete, func, select, text
from sqlalchemy.dialects.sqlite import insert
from sqlalchemy.orm import Session, sessionmaker

from app import snapshot
from app.config import get_settings
from app.db import get_session_factory, utcnow
from app.ingest import allowlist, openphish, phishing_database, urlhaus
from app.ingest.base import CLIENT_KWARGS, Source
from app.ingest.policy import classify
from app.models import Entry, SourceRun, VisualReport
from app.normalize import hash8

log = logging.getLogger("charles.ingest")

SOURCES = (urlhaus.SOURCE, openphish.SOURCE, phishing_database.SOURCE)
TTL = timedelta(days=30)
MAX_DROP_PERCENT = 80  # un flux qui perd 80 % ou plus par rapport au précédent est ignoré
BONUS_PER_EXTRA_SOURCE = 15
MALICIOUS_FROM = 70
CHUNK = 5000
VISUAL_REPORT_TTL = timedelta(days=30)  # signalements avec capture : supprimés ensuite, revus ou non


def score_for(sources: set[str], base: dict[str, int]) -> int:
    best = max(base.get(s, 50) for s in sources)
    return min(100, best + BONUS_PER_EXTRA_SOURCE * (len(sources) - 1))


def _download(client, sources, auth_key):
    """Réseau uniquement, SANS accès base : un verrou d'écriture SQLite tenu pendant les téléchargements
    ferait échouer /v1/report. Retourne {source: items | None si échec} ; une source sans clé est absente."""
    fetched: dict[str, list[tuple[str, str]] | None] = {}
    for src in sources:
        if src.needs_key and not auth_key:
            log.warning("source=%s disabled: ABUSECH_AUTH_KEY is not set", src.name)
            continue
        try:
            fetched[src.name] = src.fetch(client, auth_key)
        except Exception as exc:
            log.error("source=%s fetch failed: %s", src.name, type(exc).__name__)
            fetched[src.name] = None
    return fetched


def _collect(session, now, fetched, allow, accept_drop=frozenset()):
    """Applique les téléchargements ; retourne ({(kind, valeur): {sources}}, nb de sources réussies)."""
    seen: dict[tuple[str, str], set[str]] = defaultdict(set)
    succeeded = 0
    for name, items in fetched.items():
        if items is None:
            session.add(SourceRun(source=name, run_at=now, count=0, status="skipped"))
            continue
        prev = session.scalar(
            select(SourceRun.count)
            .where(SourceRun.source == name, SourceRun.status == "ok")
            .order_by(SourceRun.id.desc())
            .limit(1)
        )
        n = len(items)
        # entiers : pas d'arrondi flottant ; --accept-drop SOURCE accepte une baisse légitime (nouvelle référence)
        if n == 0 or (prev and name not in accept_drop and n * 100 <= prev * (100 - MAX_DROP_PERCENT)):
            log.warning("ALERT source=%s returned %d entries (previous %s): database untouched", name, n, prev)
            session.add(SourceRun(source=name, run_at=now, count=n, status="skipped"))
            continue
        kept = 0
        for kind, raw in items:
            if (entry := classify(kind, raw, allow)) is not None:
                seen[entry].add(name)
                kept += 1
        session.add(SourceRun(source=name, run_at=now, count=n, status="ok"))
        succeeded += 1
        log.info("source=%s fetched=%d kept=%d", name, n, kept)
    return seen, succeeded


def _purge_violations(session: Session, allow: set[str]) -> int:
    """Applique aussi les règles (allowlist, hébergeurs partagés) aux entrées DÉJÀ stockées :
    celles qui ne passeraient plus `classify` sont supprimées (recréées si le flux les liste encore)."""
    bad = [
        i
        for i, kind, value in session.execute(select(Entry.id, Entry.kind, Entry.value_normalized)).yield_per(10_000)
        if classify(kind, value, allow) != (kind, value)
    ]
    for i in range(0, len(bad), CHUNK):
        session.execute(delete(Entry).where(Entry.id.in_(bad[i : i + CHUNK])))
    return len(bad)


def _upsert(session: Session, seen, now: datetime, base: dict[str, int]) -> None:
    # Sources et score viennent de CE run uniquement : le bonus multi-sources ne survit pas à un flux qui a lâché l'entrée.
    rows = []
    for (kind, value), srcs in seen.items():
        merged = srcs
        score = score_for(merged, base)
        rows.append(
            dict(
                kind=kind, value_normalized=value, hash8=hash8(value),
                verdict="malicious" if score >= MALICIOUS_FROM else "suspicious",
                score=score, sources=sorted(merged),
                first_seen=now, last_seen=now, expires_at=now + TTL,
            )
        )
    for i in range(0, len(rows), CHUNK):
        stmt = insert(Entry)
        stmt = stmt.on_conflict_do_update(
            index_elements=["kind", "value_normalized"],
            set_={c: stmt.excluded[c] for c in ("verdict", "score", "sources", "last_seen", "expires_at")},
        )
        session.execute(stmt, rows[i : i + CHUNK])


def purge_visual_reports(factory: sessionmaker[Session], reports_dir: Path, now: datetime) -> int:
    """Supprime les signalements de plus de VISUAL_REPORT_TTL et leurs captures.

    Transaction à part, appelée même si l'ingestion échoue : la suppression à 30 jours est une promesse faite
    aux utilisateurs, elle ne doit pas dépendre des flux de listes. Les fichiers sont effacés APRÈS le commit
    (la base ne pointe plus vers eux), puis les captures orphelines (sans ligne) sont effacées aussi.
    """
    with factory() as session, session.begin():
        old = session.execute(
            select(VisualReport.id, VisualReport.screenshot).where(VisualReport.created_at <= now - VISUAL_REPORT_TTL)
        ).all()
        if old:
            session.execute(delete(VisualReport).where(VisualReport.id.in_([r.id for r in old])))
    for r in old:
        if r.screenshot:
            (reports_dir / r.screenshot).unlink(missing_ok=True)
    if reports_dir.is_dir():
        with factory() as session:
            known = set(session.scalars(select(VisualReport.screenshot).where(VisualReport.screenshot.is_not(None))))
        cutoff = (now - timedelta(hours=1)).timestamp()  # laisse le temps au commit d'un envoi en cours
        for f in reports_dir.glob("*.jpg"):
            if f.name not in known and f.stat().st_mtime < cutoff:
                f.unlink(missing_ok=True)
    return len(old)


def run_once(
    factory: sessionmaker[Session],
    client: httpx.Client,
    now: datetime,
    snapshot_path: Path,
    sources: tuple[Source, ...] = SOURCES,
    auth_key: str = "",
    accept_drop: frozenset[str] = frozenset(),
) -> snapshot.SnapshotMeta:
    base = {s.name: s.base_score for s in sources}
    # 1) Réseau d'abord (lecture seule), 2) une transaction d'écriture courte : l'API peut écrire entre-temps.
    with factory() as session:
        tranco = allowlist.fetch_if_due(session, client, now)
    fetched = _download(client, sources, auth_key)
    with factory() as session, session.begin():
        allowlist.apply(session, now, tranco)
        allow = allowlist.load(session)
        purged = _purge_violations(session, allow)
        seen, succeeded = _collect(session, now, fetched, allow, accept_drop)
        _upsert(session, seen, now, base)
        if succeeded:
            expired = session.execute(delete(Entry).where(Entry.expires_at <= now)).rowcount
        else:  # panne générale : rien n'a été revu, on n'expire pas (sinon la base se vide au bout de 30 jours)
            expired = 0
            log.warning("ALERT no source succeeded: expiry skipped")
        total = session.scalar(select(func.count()).select_from(Entry))
    with factory() as session:  # snapshot généré APRÈS le commit : il ne devance jamais la base
        meta = snapshot.generate(session, snapshot_path, now)
        session.execute(text("PRAGMA wal_checkpoint(TRUNCATE)"))  # sinon le WAL reste à des centaines de Mo
    log.info("done: upserted=%d expired=%d purged=%d total=%d snapshot_version=%d",
             len(seen), expired, purged, total, meta.version)
    return meta


@contextmanager
def _lock(path: Path):
    """Un seul run à la fois (boucle + `exec` manuel)."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w") as f:
        try:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            yield False
            return
        yield True


def _once(accept_drop: frozenset[str] = frozenset()) -> None:
    s = get_settings()
    with _lock(s.data_dir / "ingest.lock") as acquired:
        if not acquired:
            log.warning("another ingestion is running, skipping")
            return
        try:  # d'abord, et indépendamment du succès de l'ingestion
            deleted = purge_visual_reports(get_session_factory(), s.reports_dir, utcnow())
            log.info("visual reports deleted: %d", deleted)
        except Exception:
            log.exception("ALERT visual report purge failed")
        with httpx.Client(**CLIENT_KWARGS) as client:
            run_once(get_session_factory(), client, utcnow(), s.snapshot_path,
                     auth_key=s.abusech_auth_key, accept_drop=accept_drop)


def main(argv: list[str] | None = None) -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--loop", action="store_true")
    ap.add_argument("--accept-drop", action="append", default=[], metavar="SOURCE",
                    help="accepte la baisse de volume de cette source (nouvelle référence), ex. urlhaus")
    args = ap.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    if not args.loop:
        _once(frozenset(args.accept_drop))
        return
    interval = get_settings().ingest_interval_seconds
    while True:
        try:
            _once()
        except Exception:
            log.exception("ingestion crashed")
        time.sleep(interval)


if __name__ == "__main__":
    main()
