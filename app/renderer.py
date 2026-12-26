"""Service interne de rendu : ouvre un lien dans Chromium (Playwright) et décrit la page.

Lancement : uvicorn app.renderer:app --host 0.0.0.0 --port 8001 --no-access-log
Jamais exposé publiquement : seul le service `api` le joint (réseau Docker dédié).

Sécurité (anti-SSRF) : Chromium ne touche JAMAIS le réseau lui-même. Il est forcé (boucle locale comprise) à
passer par GuardProxy, un mandataire local qui résout chaque nom UNE fois, refuse toute IP non publique, puis se
connecte à CETTE IP : pas de 2e résolution, donc pas de « DNS rebinding », et WebSockets compris. En plus, une
garde Playwright signale les navigations refusées et écarte images, médias et polices ; les WebSockets sont coupés.
Contexte neuf et jetable par analyse ; pas de téléchargement ; durée bornée. Aucune URL journalisée."""

import asyncio
import json
import logging
from collections.abc import AsyncIterator, Callable
from contextlib import asynccontextmanager
from urllib.parse import urlsplit

from fastapi import FastAPI, HTTPException
from fastapi.responses import StreamingResponse
from playwright.async_api import Browser, Error as PlaywrightError, Page, Playwright, Request, Route, WebSocketRoute, async_playwright
from pydantic import BaseModel, ConfigDict, Field

from app.analyze.guard_proxy import GuardProxy
from app.analyze.lexical import parse_host_safe
from app.analyze.net import NoSuchDomain, UnsafeTarget, resolve

log = logging.getLogger("charles.renderer")

CONCURRENCY = 4
NAV_TIMEOUT_MS = 12_000
# Après le chargement : on attend que la page se pose (redirections JavaScript, formulaire injecté), jamais plus longtemps
# que SETTLE_MAX_S. Posée = contenu inchangé depuis QUIET_S et aucun script ni appel de données en cours ou à peine fini.
# Cette 2e condition n'est levée que tant qu'on reste sur l'hôte très connu de départ (ses mesures d'audience n'en
# finissent pas), jamais ailleurs : un inconnu ne doit pas pouvoir cacher une redirection ou un formulaire tardif.
SETTLE_MAX_S = 3.0
QUIET_S = 0.5
GRACE_S = 0.2
POLL_S = 0.1
TOTAL_TIMEOUT_S = 22
MAX_TEXT = 20_000
USER_AGENT = (
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 "
    "(KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"
)
SKIPPED_TYPES = {"image", "media", "font"}
ACTIVE_TYPES = {"document", "script", "xhr", "fetch"}  # requêtes capables de changer la page ou de rediriger

_PAGE_STATE = """() => [document.getElementsByTagName('*').length, (document.body?.textContent || '').length]"""

_PAGE_FEATURES = """() => {
  const field = i => [i.name, i.id, i.autocomplete, i.placeholder, i.getAttribute('aria-label')].join(' ');
  const inputs = [...document.querySelectorAll('input')];
  return {
    title: document.title || '',
    text: ((document.body && document.body.innerText) || '').slice(0, %d),
    hasPassword: inputs.some(i => i.type === 'password'),
    hasCard: inputs.some(i => /(card|carte|cc-?(num|csc|exp)|cvv|cvc|crypto|expir|iban)/i.test(field(i))),
    formActions: [...document.forms].map(f => f.action).filter(Boolean).slice(0, 20),
  };
}""" % MAX_TEXT


class RenderRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    url: str = Field(max_length=2048)
    known: bool = False  # hôte de départ très connu (allowlist, hors sous-domaines)


class RenderResult(BaseModel):
    ok: bool
    error: str | None = None          # "timeout" | "unreachable" | "blocked"
    status: int | None = None
    finalUrl: str | None = None
    redirects: list[str] = []
    title: str = ""
    text: str = ""
    hasPassword: bool = False
    hasCard: bool = False
    formActions: list[str] = []


async def _close_websocket(ws: WebSocketRoute) -> None:
    await ws.close(code=1008, reason="blocked")  # jamais de connexion au serveur


class Activity:
    """Requêtes de la page capables de la changer : en cours, et date de la dernière terminée."""

    def __init__(self, page: Page):
        self.pending: set[Request] = set()
        self.last_done = 0.0
        page.on("request", lambda r: self.pending.add(r) if r.resource_type in ACTIVE_TYPES else None)
        page.on("requestfinished", self._done)
        page.on("requestfailed", self._done)

    def _done(self, req: Request) -> None:
        if req in self.pending:
            self.pending.discard(req)
            self.last_done = asyncio.get_running_loop().time()


async def settle(page: Page, activity: Activity, known_host: str | None) -> None:
    """Rend la main dès que la page est posée. L'horloge est ici, pas dans la page : elle ne peut pas la truquer."""
    clock = asyncio.get_running_loop().time
    end = clock() + SETTLE_MAX_S
    seen, since = None, clock()
    while (left := end - clock()) > 0:
        try:
            now = (page.url, await asyncio.wait_for(page.evaluate(_PAGE_STATE), left))
        except (PlaywrightError, asyncio.TimeoutError):  # page en train de naviguer, ou bloquée par son script
            now = None
        if now is None or now != seen:
            seen, since = now, clock()
        elif clock() - since >= QUIET_S:
            on_known_host = known_host is not None and parse_host_safe(now[0]) == known_host
            if on_known_host or (not activity.pending and clock() - activity.last_done >= GRACE_S):
                return
        await asyncio.sleep(POLL_S)


class Renderer:
    def __init__(self, pw: Playwright):
        self.pw = pw
        self.browser: Browser | None = None
        self.sem = asyncio.Semaphore(CONCURRENCY)
        self.proxy = GuardProxy()

    async def ensure_browser(self) -> Browser:
        """(Re)lance Chromium s'il n'existe pas ou s'il a planté."""
        if self.proxy.server is None:
            await self.proxy.start()
        if self.browser is None or not self.browser.is_connected():
            self.browser = await self.pw.chromium.launch(
                # « <-loopback> » : même localhost passe par le mandataire (Chromium l'exempte sinon).
                proxy={"server": f"http://127.0.0.1:{self.proxy.port}", "bypass": "<-loopback>"},
                args=["--disable-dev-shm-usage", "--no-first-run"],
            )
        return self.browser

    async def render(self, url: str, on_landing: Callable[[str], None] | None = None, known: bool = False) -> RenderResult:
        """`on_landing` reçoit l'adresse atteinte dès le chargement, avant que la page ne soit posée."""
        async with self.sem:
            await self.ensure_browser()
            try:
                return await asyncio.wait_for(self._render(url, on_landing, known), TOTAL_TIMEOUT_S)
            except asyncio.TimeoutError:
                return RenderResult(ok=False, error="timeout")

    async def _render(self, url: str, on_landing: Callable[[str], None] | None, known: bool) -> RenderResult:
        pinned: dict[str, str | None] = {}  # hôte → IP publique (None = refusé) : sert à repérer les navigations refusées
        blocked: list[str] = []

        async def guard(route: Route) -> None:
            req = route.request
            parts = urlsplit(req.url)
            if parts.scheme in ("data", "blob"):
                return await route.continue_()
            if parts.scheme not in ("http", "https") or not parts.hostname:
                return await route.abort("blockedbyclient")
            host = parts.hostname
            if host not in pinned:
                try:
                    pinned[host] = (await resolve(host))[0]
                except (UnsafeTarget, NoSuchDomain, OSError, asyncio.TimeoutError):
                    pinned[host] = None
            ip = pinned[host]
            if ip is None:
                if req.is_navigation_request():
                    blocked.append(host)
                return await route.abort("blockedbyclient")
            if req.resource_type in SKIPPED_TYPES:
                return await route.abort("blockedbyclient")
            await route.continue_()  # la connexion réelle passe par GuardProxy, épinglée sur l'IP vérifiée

        context = await self.browser.new_context(
            user_agent=USER_AGENT, locale="fr-FR", viewport={"width": 390, "height": 844},
            accept_downloads=False, ignore_https_errors=True, service_workers="block",
        )
        try:
            await context.route("**/*", guard)
            await context.route_web_socket("**/*", _close_websocket)
            page = await context.new_page()
            activity = Activity(page)
            try:
                response = await page.goto(url, wait_until="domcontentloaded", timeout=NAV_TIMEOUT_MS)
            except PlaywrightError as exc:
                msg = str(exc)
                if blocked:
                    return RenderResult(ok=False, error="blocked")
                return RenderResult(ok=False, error="timeout" if "Timeout" in msg else "unreachable")
            if on_landing:
                on_landing(page.url)
            await settle(page, activity, parse_host_safe(url) if known else None)
            chain: list[str] = []
            req = response.request if response else None
            while req is not None:
                chain.append(req.url)
                req = req.redirected_from
            chain.reverse()
            if page.url not in chain[-1:]:
                chain.append(page.url)
            try:
                features = await page.evaluate(_PAGE_FEATURES)
            except PlaywrightError:  # page qui navigue encore : on rend ce qu'on a
                features = {}
            return RenderResult(
                ok=True, status=response.status if response else None, finalUrl=page.url,
                redirects=chain[1:], **features,
            )
        finally:
            await context.close()


@asynccontextmanager
async def lifespan(app: FastAPI):
    async with async_playwright() as pw:
        app.state.renderer = Renderer(pw)
        await app.state.renderer.ensure_browser()
        yield
        await app.state.renderer.browser.close()
        await app.state.renderer.proxy.close()


app = FastAPI(title="Charles renderer", docs_url=None, redoc_url=None, openapi_url=None, lifespan=lifespan)


async def _render_lines(renderer: Renderer, url: str, known: bool) -> AsyncIterator[str]:
    events: asyncio.Queue[str | None] = asyncio.Queue()
    task = asyncio.create_task(renderer.render(url, events.put_nowait, known))
    task.add_done_callback(lambda _: events.put_nowait(None))
    try:
        while (landed := await events.get()) is not None:
            yield json.dumps({"landed": landed}) + "\n"
        yield (await task).model_dump_json() + "\n"
    finally:
        task.cancel()  # l'API n'attend plus : la place est rendue tout de suite


@app.post("/render")
async def render(body: RenderRequest) -> StreamingResponse:
    """Une ligne JSON {"landed": adresse} dès le chargement (l'API contrôle déjà la destination), puis RenderResult."""
    return StreamingResponse(_render_lines(app.state.renderer, body.url, body.known), media_type="application/x-ndjson")


@app.get("/healthz")
async def healthz():
    browser = app.state.renderer.browser
    if browser is None or not browser.is_connected():
        raise HTTPException(503, "browser down")
    return {"status": "ok"}
