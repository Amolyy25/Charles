"""Allowlist : liste de départ intégrée + top Tranco (rafraîchi chaque semaine, si disponible)."""

import io
import logging
import zipfile
from datetime import datetime, timedelta

import httpx
from sqlalchemy import delete, func, select
from sqlalchemy.dialects.sqlite import insert
from sqlalchemy.orm import Session

from app.ingest.base import fetch_bytes
from app.models import AllowlistDomain, SourceRun
from app.normalize import InvalidInput, normalize_domain

log = logging.getLogger("charles.ingest")

TRANCO_URL = "https://tranco-list.eu/top-1m.csv.zip"
TRANCO_TOP = 10_000
REFRESH_EVERY = timedelta(days=7)

BUILTIN = (
    "google.com apple.com microsoft.com amazon.com facebook.com instagram.com youtube.com "
    "wikipedia.org whatsapp.com linkedin.com twitter.com x.com github.com paypal.com "
    "netflix.com spotify.com dropbox.com adobe.com cloudflare.com mozilla.org live.com "
    "office.com icloud.com yahoo.com ebay.com tiktok.com reddit.com zoom.us "
    "orange.fr laposte.fr ameli.fr impots.gouv.fr service-public.fr gouv.fr leboncoin.fr "
    "sfr.fr bouyguestelecom.fr labanquepostale.fr credit-agricole.fr societegenerale.fr "
    "boursorama.com lemonde.fr"
).split()


def load(session: Session) -> set[str]:
    return set(session.scalars(select(AllowlistDomain.domain)))


def _fetch_tranco(client: httpx.Client) -> set[str]:
    out: set[str] = set()
    with zipfile.ZipFile(io.BytesIO(fetch_bytes(client, TRANCO_URL))) as z:
        with z.open(z.namelist()[0]) as f:
            for i, line in enumerate(io.TextIOWrapper(f, encoding="utf-8", errors="replace")):
                if i >= TRANCO_TOP:
                    break
                try:
                    out.add(normalize_domain(line.strip().partition(",")[2]))
                except InvalidInput:
                    continue
    if not out:
        raise ValueError("empty Tranco list")
    return out


def refresh(session: Session, client: httpx.Client, now: datetime) -> None:
    domains = set(BUILTIN)
    last = session.scalar(
        select(func.max(SourceRun.run_at)).where(SourceRun.source == "tranco", SourceRun.status == "ok")
    )
    if last is None or now - last >= REFRESH_EVERY:
        try:
            tranco = _fetch_tranco(client)
        except Exception as exc:  # Tranco est un bonus : on garde la liste existante + intégrée
            log.warning("tranco refresh failed: %s", type(exc).__name__)
        else:
            domains |= tranco
            session.execute(delete(AllowlistDomain))
            session.add(SourceRun(source="tranco", run_at=now, count=len(tranco), status="ok"))
    rows = [{"domain": d} for d in domains]
    for i in range(0, len(rows), 5000):
        session.execute(insert(AllowlistDomain).on_conflict_do_nothing(), rows[i : i + 5000])
    session.flush()
