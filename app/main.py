"""API Charles. Lancement : uvicorn app.main:create_app --factory --no-access-log

Un SEUL worker : le rate limiting est en mémoire (sinon la limite serait multipliée).
Pas de CORS : aucun en-tête CORS n'est émis, donc les navigateurs bloquent les origines tierces.
"""

import os
from collections.abc import Awaitable, Callable

import httpx
from fastapi import FastAPI, HTTPException
from starlette.concurrency import run_in_threadpool
from sqlalchemy import func, select, text
from sqlalchemy.orm import Session, sessionmaker

from app.analyze.engine import Engine
from app.api import v1
from app.config import Settings, get_settings
from app.db import make_engine, utcnow
from app.models import SourceRun
from app.ratelimit import RateLimiter
from app.snapshot_cache import SnapshotCache

MAX_BODY_BYTES = 4096
# Seule route qui reçoit plus : une capture d'écran JPEG en base64 (+ marge pour le JSON).
LARGE_BODY_ROUTES = {"/v1/report/visual": v1.SCREENSHOT_MAX_B64 + 8192}


class MaxBodySize:
    """Middleware ASGI : refuse (413) tout corps > max_bytes, annoncé ou envoyé en chunked."""

    def __init__(self, app, max_bytes: int, overrides: dict[str, int] | None = None):
        self.app, self.default_max, self.overrides = app, max_bytes, overrides or {}

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            return await self.app(scope, receive, send)
        max_bytes = self.overrides.get(scope["path"], self.default_max)

        async def reject():
            await send({"type": "http.response.start", "status": 413,
                        "headers": [(b"content-type", b"application/json")]})
            await send({"type": "http.response.body", "body": b'{"detail":"request too large"}'})

        length = dict(scope["headers"]).get(b"content-length")
        if length is not None and (not length.isdigit() or int(length) > max_bytes):
            return await reject()

        received, too_large, rejected = 0, False, False

        async def limited_receive():
            nonlocal received, too_large
            message = await receive()
            if message["type"] == "http.request":
                received += len(message.get("body", b""))
                if received > max_bytes:
                    too_large = True  # l'appli aval voit une déconnexion ; sa réponse est remplacée
                    return {"type": "http.disconnect"}
            return message

        async def replacing_send(message):
            nonlocal rejected
            if not too_large:
                return await send(message)
            if not rejected:  # quoi que réponde l'appli (ex. 400), le client reçoit 413
                rejected = True
                await reject()

        try:
            await self.app(scope, limited_receive, replacing_send)
        except Exception:
            if not too_large:
                raise
            if not rejected:
                await reject()


def create_app(
    settings: Settings | None = None, session_factory: sessionmaker[Session] | None = None,
    engine: Engine | None = None,
) -> FastAPI:
    settings = settings or get_settings()
    app = FastAPI(title="Charles", docs_url=None, redoc_url=None, openapi_url=None)
    app.state.settings = settings
    app.state.session_factory = session_factory or sessionmaker(make_engine(settings.db_path))
    app.state.snapshot_cache = SnapshotCache(settings.snapshot_path)
    app.state.rate_salt = os.urandom(32)  # propre au processus, jamais écrit sur disque
    app.state.limits = {
        "global": RateLimiter(settings.rate_limit_per_minute, 60),
        "report": RateLimiter(settings.report_limit_per_hour, 3600),
        "snapshot": RateLimiter(settings.snapshot_limit_per_hour, 3600),
        "analyze": RateLimiter(settings.analyze_limit_per_hour, 3600),
        "preview": RateLimiter(settings.analyze_limit_per_hour, 3600),  # un aperçu par analyse
    }
    factory = app.state.session_factory

    async def lists(hosts, urls, final_host):
        return await run_in_threadpool(v1.lookup_lists, factory, hosts, urls, final_host)

    # UA générique, pas de cookies conservés : les requêtes RDAP ne portent que le nom de domaine.
    app.state.engine = engine or Engine(
        httpx.AsyncClient(follow_redirects=True, headers={"User-Agent": "Charles-Analyze/1.0"}),
        settings.renderer_url.rstrip("/") or None, lists,
    )
    app.include_router(v1.router)

    @app.get("/healthz")
    def healthz():
        """200 si la base répond ET que l'ingestion a tourné récemment (sinon 503 : à brancher sur un ping externe).
        Avant la toute première ingestion, la base est saine : 200 avec ingest="never"."""
        try:
            with app.state.session_factory() as s:
                s.execute(text("SELECT 1"))
                last = s.scalar(select(func.max(SourceRun.run_at)))
        except Exception:
            raise HTTPException(503, "database unavailable")
        if last is None:
            return {"status": "ok", "ingest": "never"}
        if (utcnow() - last).total_seconds() > 3 * settings.ingest_interval_seconds:
            raise HTTPException(503, "ingestion stale")
        return {"status": "ok", "ingest": "recent"}

    app.add_middleware(MaxBodySize, max_bytes=MAX_BODY_BYTES, overrides=LARGE_BODY_ROUTES)
    return app
