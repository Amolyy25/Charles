import asyncio
import base64
import binascii
import os
import re
import secrets
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from pydantic import BaseModel, ConfigDict, Field, StringConstraints
from sqlalchemy import and_, func, or_, select
from sqlalchemy.exc import OperationalError
from sqlalchemy.orm import Session, sessionmaker

from app.analyze import lexical, net
from app.analyze.engine import ANALYZE_BUDGET_S
from app.analyze.signals import Signal
from app.db import utcnow
from app.ingest.policy import allowlist_candidates
from app.models import AllowlistDomain, Entry, Report, VisualReport
from app.normalize import InvalidInput, normalize_url
from app.ratelimit import RateLimiter, client_key

PREVIEW_BUDGET_S = 10.0  # au-delà, les premiers indices ne servent plus à rien
MAX_PENDING_PER_HASH = 20  # au-delà, le signalement est accepté mais pas stocké (anti-gonflement)
MAX_PENDING_PER_URL = 5  # idem pour les signalements avec capture : quelques-uns suffisent à un humain
SCREENSHOT_MAX_BYTES = 300 * 1024  # JPEG décodé ; l'extension vise ~120 Ko (640 px, qualité 55 %)
SCREENSHOT_MAX_B64 = (SCREENSHOT_MAX_BYTES + 2) // 3 * 4
JPEG_MAGIC = b"\xff\xd8\xff"

Hex16 = Annotated[str, StringConstraints(pattern=r"^[0-9a-fA-F]{16}$", to_lower=True)]
Comment = Annotated[
    str,
    StringConstraints(strip_whitespace=True, max_length=280, pattern=r"^[^\x00-\x08\x0b\x0c\x0e-\x1f\x7f]*$"),
]


class CheckRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)
    domainHash: Hex16
    urlHash: Hex16


class CheckResponse(BaseModel):
    verdict: Literal["malicious", "suspicious", "unknown"]
    score: int


class AnalyzeRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)
    url: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=2048)]


class SignalOut(BaseModel):
    id: str
    severity: Literal["good", "info", "warning", "danger"]
    impact: int
    title: str
    detail: str


class AnalyzeResponse(BaseModel):
    score: int = Field(ge=0, le=100, description="confiance : 100 = fiable, 0 = dangereux")
    verdict: Literal["safe", "suspicious", "malicious"]
    host: str
    finalUrl: str | None
    partial: bool
    signals: list[SignalOut]


class PreviewResponse(BaseModel):
    host: str
    signals: list[SignalOut]


class ReportRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)
    urlHash: Hex16
    comment: Comment | None = None


class VisualReportRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)
    url: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=2048)]
    screenshot: Annotated[str, StringConstraints(max_length=SCREENSHOT_MAX_B64)] | None = None  # JPEG en base64
    comment: Comment | None = None
    claim: Literal["dangerous", "safe"] = "dangerous"  # « safe » : la personne pense que l'alerte est fausse


# --- dépendances -------------------------------------------------------------


def _limit(request: Request, limiter: RateLimiter) -> None:
    state = request.app.state
    key = client_key(request, state.rate_salt, state.settings.trust_proxy_headers)
    if retry_after := limiter.hit(key):
        raise HTTPException(429, "rate limit exceeded", headers={"Retry-After": str(retry_after)})


def limit_global(request: Request) -> None:
    _limit(request, request.app.state.limits["global"])


def limit_report(request: Request) -> None:
    _limit(request, request.app.state.limits["report"])


def limit_snapshot(request: Request) -> None:
    _limit(request, request.app.state.limits["snapshot"])


def limit_analyze(request: Request) -> None:
    _limit(request, request.app.state.limits["analyze"])


def limit_preview(request: Request) -> None:
    _limit(request, request.app.state.limits["preview"])


def get_db(request: Request):
    with request.app.state.session_factory() as session:
        yield session


router = APIRouter(prefix="/v1", dependencies=[Depends(limit_global)])


# --- snapshot ----------------------------------------------------------------


def _loaded(request: Request):
    loaded = request.app.state.snapshot_cache.get()
    if loaded is None:
        raise HTTPException(503, "snapshot not available yet", headers={"Retry-After": "300"})
    return loaded


@router.get("/snapshot/meta")
def snapshot_meta(request: Request):
    m = _loaded(request).meta
    return {
        "version": m.version,
        "nDomains": m.n_domains,
        "nUrls": m.n_urls,
        "sizeBytes": m.size_bytes,  # taille non compressée
        "sha256": m.sha256,
    }


def _tags(header: str) -> set[str]:
    return {t.strip().removeprefix("W/").strip('"') for t in header.split(",")}


def _accepts_gzip(header: str) -> bool:
    for part in header.split(","):
        coding, _, params = part.partition(";")
        if coding.strip().lower() in ("gzip", "x-gzip"):
            return not re.search(r"q\s*=\s*0(?:\.0*)?\s*$", params.strip())
    return False


@router.get("/snapshot", dependencies=[Depends(limit_snapshot)])
def snapshot(request: Request):
    loaded = _loaded(request)
    sha = loaded.meta.sha256
    gz = _accepts_gzip(request.headers.get("accept-encoding", ""))
    etag = f'"{sha}-gzip"' if gz else f'"{sha}"'
    headers = {"ETag": etag, "Cache-Control": "no-cache", "Vary": "Accept-Encoding"}

    inm = request.headers.get("if-none-match")
    if inm is not None:
        tags = _tags(inm)
        if "*" in tags or tags & {sha, f"{sha}-gzip"}:
            return Response(status_code=304, headers=headers)

    if gz:
        headers["Content-Encoding"] = "gzip"
    return Response(loaded.gz if gz else loaded.data, media_type="application/octet-stream", headers=headers)


# --- check / report ----------------------------------------------------------


@router.post("/check", response_model=CheckResponse)
def check(body: CheckRequest, response: Response, db: Session = Depends(get_db)):
    response.headers["Cache-Control"] = "no-store"
    d, u = bytes.fromhex(body.domainHash), bytes.fromhex(body.urlHash)
    row = db.execute(
        select(Entry.verdict, Entry.score)
        .where(
            Entry.expires_at > utcnow(),
            or_(
                and_(Entry.kind == "domain", Entry.hash8 == d),
                and_(Entry.kind == "url", Entry.hash8 == u),
            ),
        )
        .order_by(Entry.score.desc())
        .limit(1)
    ).first()
    return CheckResponse(verdict=row.verdict, score=row.score) if row else CheckResponse(verdict="unknown", score=0)


def lookup_lists(factory: sessionmaker[Session], hosts: list[str], urls: list[str], final_host: str):
    """Listes noires (correspondance exacte sur la valeur normalisée, pas de collision de hash8) + allowlist."""
    norm_urls = set()
    for u in urls:
        try:
            norm_urls.add(normalize_url(u))
        except InvalidInput:
            pass
    with factory() as db:
        verdicts = set(db.scalars(
            select(Entry.verdict).where(
                Entry.expires_at > utcnow(),
                or_(
                    and_(Entry.kind == "domain", Entry.value_normalized.in_(set(hosts))),
                    and_(Entry.kind == "url", Entry.value_normalized.in_(norm_urls)),
                ),
            )
        ))
        allowed = db.scalar(
            select(func.count()).select_from(AllowlistDomain)
            .where(AllowlistDomain.domain.in_(allowlist_candidates(final_host)))
        )
    blocklisted = "malicious" if "malicious" in verdicts else ("suspicious" if verdicts else None)
    return blocklisted, bool(allowed)


def _signals_out(signals: list[Signal]) -> list[SignalOut]:
    return [SignalOut(id=s.id, severity=s.severity, impact=s.weight, title=s.title, detail=s.detail)
            for s in sorted(signals, key=lambda s: s.weight)]  # le plus grave d'abord


@router.post("/analyze/preview", response_model=PreviewResponse, dependencies=[Depends(limit_preview)])
async def analyze_preview(body: AnalyzeRequest, request: Request, response: Response):
    """Premiers indices, sans ouvrir la page ni donner de verdict : l'app les montre en attendant /analyze."""
    response.headers["Cache-Control"] = "no-store"
    try:
        host, signals = await asyncio.wait_for(request.app.state.engine.preview(body.url), PREVIEW_BUDGET_S)
    except asyncio.TimeoutError:
        raise HTTPException(504, "analysis timeout")
    except lexical.BadURL:
        raise HTTPException(422, "invalid url")
    except net.UnsafeTarget:
        raise HTTPException(422, "private address")
    return PreviewResponse(host=host, signals=_signals_out(signals))


@router.post("/analyze", response_model=AnalyzeResponse, dependencies=[Depends(limit_analyze)])
async def analyze(body: AnalyzeRequest, request: Request, response: Response):
    """Analyse approfondie : l'URL est reçue en clair, jamais écrite sur disque ni journalisée."""
    response.headers["Cache-Control"] = "no-store"
    try:
        a = await asyncio.wait_for(request.app.state.engine.analyze(body.url), ANALYZE_BUDGET_S)
    except asyncio.TimeoutError:
        raise HTTPException(504, "analysis timeout")
    except lexical.BadURL:
        raise HTTPException(422, "invalid url")
    except net.UnsafeTarget:
        raise HTTPException(422, "private address")
    return AnalyzeResponse(
        score=a.score, verdict=a.verdict, host=a.host, finalUrl=a.final_url, partial=a.partial,
        signals=_signals_out(a.signals),
    )


@router.post("/report", status_code=202, dependencies=[Depends(limit_report)])
def report(body: ReportRequest, response: Response, db: Session = Depends(get_db)):
    response.headers["Cache-Control"] = "no-store"
    h = bytes.fromhex(body.urlHash)
    pending = db.scalar(
        select(func.count()).select_from(Report).where(Report.url_hash == h, Report.status == "pending")
    )
    if pending < MAX_PENDING_PER_HASH:
        db.add(Report(url_hash=h, created_at=utcnow(), status="pending", comment=body.comment or None))
        try:
            db.commit()
        except OperationalError:  # base verrouillée trop longtemps (ingestion) : l'app réessaiera
            raise HTTPException(503, "database busy", headers={"Retry-After": "30"})
    return {"status": "accepted"}


@router.post("/report/visual", status_code=202, dependencies=[Depends(limit_report)])
def report_visual(body: VisualReportRequest, request: Request, response: Response, db: Session = Depends(get_db)):
    """Signalement à revoir par un humain : adresse normalisée (sans paramètres) + capture facultative.
    `claim` dit ce que la personne affirme : site dangereux, ou site sûr (alerte à lever après revue).

    Envoyé uniquement quand la personne appuie sur « Signaler » ; la capture seulement si elle l'accepte.
    """
    response.headers["Cache-Control"] = "no-store"
    if not re.match(r"(?i)https?://[^/?#]", body.url):  # seulement des pages web, jamais javascript:, data:…
        raise HTTPException(422, "invalid url")
    try:
        url = normalize_url(body.url)  # retire paramètres, fragment et identifiants : souvent des données perso
    except InvalidInput:
        raise HTTPException(422, "invalid url")
    image = None
    if body.screenshot is not None:
        try:
            image = base64.b64decode(body.screenshot, validate=True)
        except binascii.Error:
            raise HTTPException(422, "invalid screenshot")
        if not image.startswith(JPEG_MAGIC) or len(image) > SCREENSHOT_MAX_BYTES:
            raise HTTPException(422, "invalid screenshot")

    pending = db.scalar(
        select(func.count()).select_from(VisualReport)
        .where(VisualReport.url == url, VisualReport.claim == body.claim, VisualReport.status == "pending")
    )
    if pending >= MAX_PENDING_PER_URL:
        return {"status": "accepted"}

    name = None
    if image is not None:
        folder = request.app.state.settings.reports_dir
        folder.mkdir(parents=True, exist_ok=True)
        name = secrets.token_hex(16) + ".jpg"  # nom aléatoire : rien ne relie le fichier à la personne
        fd = os.open(folder / name, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "wb") as f:
            f.write(image)
    db.add(VisualReport(url=url, claim=body.claim, created_at=utcnow(), status="pending", screenshot=name,
                        comment=body.comment or None))
    try:
        db.commit()
    except Exception as e:  # quelle que soit l'erreur, pas de capture sans ligne qui la référence
        if name:
            (request.app.state.settings.reports_dir / name).unlink(missing_ok=True)
        if isinstance(e, OperationalError):
            raise HTTPException(503, "database busy", headers={"Retry-After": "30"})
        raise
    return {"status": "accepted"}
