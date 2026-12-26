"""Orchestration de l'analyse d'un lien → Analysis (score de confiance + signaux expliqués).

Ordre : listes (lien déjà connu comme dangereux : réponse immédiate) → adresse (lexical) → DNS (+ garde anti-SSRF) →
en parallèle rendu de la page, âge du domaine, TLS, et ceux de la destination dès qu'elle est connue → listes → score."""

import asyncio
import hashlib
import json
import logging
import os
import re
import time
from collections import OrderedDict
from collections.abc import Awaitable, Callable
from dataclasses import dataclass, replace
from datetime import UTC, datetime
from urllib.parse import unquote, urlsplit

import httpx

from app.analyze import lexical, net
from app.analyze.brands import BRANDS
from app.analyze.flight import SingleFlight
from app.analyze.lexical import ParsedURL
from app.analyze.signals import Analysis, Signal, score

log = logging.getLogger("charles.analyze")

RENDER_TIMEOUT = 26.0
# Durée maximale d'une analyse complète (la route renvoie 504 au-delà). L'app attend un peu plus (50 s).
ANALYZE_BUDGET_S = 35.0
RECENT_TTL_S = 600
RECENT_MAX = 5_000

# (hôtes, URLs) → (verdict de liste noire le plus grave ou None, hôte final dans l'allowlist ?)
ListsLookup = Callable[[list[str], list[str], str], Awaitable[tuple[str | None, bool]]]


@dataclass
class Page:
    ok: bool
    error: str | None = None
    status: int | None = None
    final_url: str | None = None
    redirects: tuple[str, ...] = ()
    title: str = ""
    text: str = ""
    has_password: bool = False
    has_card: bool = False
    form_actions: tuple[str, ...] = ()


class Engine:
    def __init__(self, client: httpx.AsyncClient, renderer_url: str | None, lists: ListsLookup, clock=time.monotonic):
        self.client, self.renderer_url, self.lists = client, renderer_url, lists
        self.rdap = net.RDAP(client)
        self._analyses, self._host_checks = SingleFlight(), SingleFlight()
        self._recent = RecentAnalyses(clock)

    async def render(self, url: str, on_landing: Callable[[str], None], known: bool) -> Page | None:
        """Ouvre la page. `on_landing` reçoit l'adresse atteinte dès le chargement, avant la fin de l'examen."""
        if not self.renderer_url:
            return None
        d, buffer = None, b""
        try:
            async with asyncio.timeout(RENDER_TIMEOUT), self.client.stream(
                "POST", f"{self.renderer_url}/render", json={"url": url, "known": known}, timeout=RENDER_TIMEOUT,
            ) as resp:
                # Pas aiter_lines() : il couperait aussi sur U+2028 ou U+0085, qu'une page peut glisser dans son texte.
                async for chunk in resp.raise_for_status().aiter_bytes():
                    *lines, buffer = (buffer + chunk).split(b"\n")
                    for line in lines:
                        d = json.loads(line)
                        if "landed" in d:
                            on_landing(d["landed"])
            if d is None or "ok" not in d:
                raise ValueError("incomplete answer")
        except (httpx.HTTPError, ValueError, TimeoutError) as exc:
            log.warning("renderer unavailable: %s", type(exc).__name__)  # jamais l'URL dans les journaux
            return None
        return Page(ok=d["ok"], error=d.get("error"), status=d.get("status"), final_url=d.get("finalUrl"),
                    redirects=tuple(d.get("redirects", ())), title=d.get("title", ""), text=d.get("text", ""),
                    has_password=d.get("hasPassword", False), has_card=d.get("hasCard", False),
                    form_actions=tuple(d.get("formActions", ())))

    async def host_checks(self, p: ParsedURL, ips: list[str]) -> tuple[list[Signal], bool]:
        """Âge du domaine + certificat. Retourne (signaux, partiel ?)."""
        created, tls = await asyncio.gather(
            self.rdap.created(p.registrable) if not p.is_ip else _none(),
            net.tls_info(p.host, ips[0], p.port or 443) if p.scheme == "https" else _none(),
        )
        out = age_signals(p.registrable, created)
        if p.scheme == "https":
            if tls is None:
                out.append(Signal("tls_unreachable", -10, "Pas de connexion sécurisée",
                                  "Le site ne répond pas en https : pas de cadenas possible."))
            elif not tls.valid:
                out.append(Signal("tls_invalid", -35, "Cadenas cassé",
                                  f"Son certificat de sécurité est faux ou périmé ({tls.error}). Un site sérieux n'a jamais ça."))
            else:
                out.append(Signal("tls_ok", 5, "Cadenas valide",
                                  f"Connexion bien chiffrée{f' (certificat {tls.issuer})' if tls.issuer else ''}. "
                                  "Mais attention, les faux sites aussi peuvent avoir un cadenas !"))
        return out, (created is None and not p.is_ip)

    async def _checked_host(self, p: ParsedURL, ips: list[str]) -> tuple[list[Signal], bool]:
        """`host_checks`, partagé entre l'aperçu et l'analyse complète du même lien."""
        return await self._host_checks.run((p.host, *_site(p)), lambda: self.host_checks(p, ips))

    async def _checked_destination(self, p: ParsedURL) -> tuple[list[Signal], bool]:
        try:
            return await self._checked_host(p, await net.resolve(p.host))
        except (net.NoSuchDomain, net.UnsafeTarget, net.DNSUnavailable):
            # Jamais l'âge ou le cadenas du site de départ pour juger la destination (ex. bit.ly → arnaque).
            return [Signal("destination_unchecked", 0, "Destination non vérifiée",
                           f"Je n'ai pas pu examiner {p.host} en détail : prudence.")], True

    async def _start_lists(self, p: ParsedURL) -> tuple[str | None, bool]:
        blocklisted, allowlisted = await self.lists(_hosts(p), [p.url], p.host)
        return blocklisted, allowlisted and not lexical.is_storage(p.host)

    async def preview(self, raw: str) -> tuple[str, list[Signal]]:
        """Premiers indices (adresse, listes, âge, cadenas) sans attendre la page : (hôte, signaux). Pas de verdict :
        seule l'analyse complète, qui sait où mène vraiment le lien, peut en donner un."""
        p = lexical.parse(raw)
        signals = lexical.signals(p)
        blocklisted, allowlisted = await self._start_lists(p)
        if blocklisted != "malicious":
            try:
                host_sigs, _ = await self._checked_host(p, await net.resolve(p.host))
                signals += _about_author(host_sigs, p)
            except (net.NoSuchDomain, net.DNSUnavailable) as exc:
                signals.append(_dns_signal(exc))
                allowlisted = False
        return p.host, _before_opening(_temper_brand_signals(_list_signals(blocklisted, allowlisted, p) + signals), p)

    async def analyze(self, raw: str) -> Analysis:
        p = lexical.parse(raw)  # lève lexical.BadURL
        blocklisted, allowlisted = await self._start_lists(p)
        if blocklisted == "malicious":  # déjà connu : réponse immédiate, sans même ouvrir la page
            signals = _before_opening(_list_signals(blocklisted, False, p) + lexical.signals(p), p)
            total, verdict = score(signals, blocklisted=blocklisted, allowlisted=False)
            return Analysis(total, verdict, p.host, None, signals, partial=False)
        if (recent := self._recent.get(raw)) and not await self._newly_listed(recent):
            return recent

        async def work() -> Analysis:
            async with asyncio.timeout(ANALYZE_BUDGET_S):
                result = await self._analyze(p, blocklisted, allowlisted)
            self._recent.put(raw, p, result)
            return result
        return await self._analyses.run(raw, work)

    async def _newly_listed(self, recent: Analysis) -> bool:
        """La destination d'un résultat récent est-elle entrée dans une liste noire depuis ?"""
        if recent.final_url is None:
            return False
        final = lexical.parse(recent.final_url)
        return (await self.lists(_hosts(final), [final.url], final.host))[0] is not None

    async def _analyze(self, p: ParsedURL, blocklisted: str | None, allowlisted: bool) -> Analysis:
        signals = lexical.signals(p)
        partial = False
        try:
            ips = await net.resolve(p.host)  # lève net.UnsafeTarget
        except (net.NoSuchDomain, net.DNSUnavailable) as exc:
            missing = isinstance(exc, net.NoSuchDomain)
            signals.append(_dns_signal(exc))
            total, verdict = score(signals, blocklisted=blocklisted, allowlisted=allowlisted and not missing)
            return Analysis(total, verdict, p.host, None, signals, partial=not missing)

        # Domaine très connu lui-même, pas un sous-domaine : sites.google.com héberge les pages de n'importe qui.
        known = allowlisted and p.host == p.registrable
        # Un contrôle (âge, cadenas) par site rencontré ; celui de la destination part dès qu'elle est connue.
        checks = {_site(p): asyncio.create_task(self._checked_host(p, ips))}

        def check(site: ParsedURL) -> asyncio.Task:
            # Ailleurs que sur le site de départ, chaque hôte a son contrôle : le cadenas de a.x ne dit rien de b.x.
            key = _site(site) if _site(site) == _site(p) else (site.host, *_site(site))
            if key not in checks:
                checks[key] = asyncio.create_task(self._checked_destination(site))
            return checks[key]

        def landed(url: str) -> None:
            try:
                check(lexical.parse(url))
            except lexical.BadURL:
                pass

        try:
            page = await self.render(p.url, landed, known)
            # Adresse tapée sans schéma et https refusé net : on tente http. Pas après un délai dépassé (budget).
            if not p.had_scheme and page is not None and not page.ok and page.error == "unreachable":
                page = await self.render("http://" + p.url.removeprefix("https://"), landed, known)
            final = p
            if page is None or not page.ok:
                partial = True
                if page is not None and page.error == "blocked":
                    signals.append(Signal("redirect_internal", -40, "Il essaie de m'envoyer ailleurs",
                                          "Le site tente de rediriger vers un réseau privé. Ça, ce n'est pas normal du tout."))
                elif page is not None:
                    signals.append(Signal("unreachable", 0, "La page ne répond pas",
                                          "Je n'ai pas pu l'ouvrir pour l'examiner : mon avis repose sur l'adresse seule."))
            elif page.final_url:
                try:
                    final = lexical.parse(page.final_url)
                except lexical.BadURL:
                    final = p
            host_sigs, host_partial = await check(final)
        finally:  # contrôles devenus inutiles (site de départ d'un lien qui redirige)
            for task in checks.values():
                task.cancel()
            await asyncio.gather(*checks.values(), return_exceptions=True)

        if final.registrable != p.registrable:
            hidden = p.registrable in lexical.SHORTENERS  # déjà compté comme lien raccourci
            brand = lexical.official_brand(final.registrable)
            detail = f"Le lien ne reste pas sur {p.host} : il file vers {final.host}. " + (
                f"Bonne nouvelle, c'est bien le vrai site de « {brand} ». Mais retiens qu'eux utilisent leur propre "
                "adresse : un message sérieux t'y envoie directement, sans détour."
                if brand else lexical.OWN_DOMAIN_TIP)
            # Vers le site officiel d'une marque : information, pas de plafond (le plafond « suspect » vise l'inconnu).
            signals.append(Signal("redirect_official" if brand else "redirect_other_site", 0 if hidden or brand else -10,
                                  f"Il t'emmène vers {final.host}", detail))
            seen = {s.id for s in signals}
            signals += [s for s in lexical.signals(final) if s.id not in seen]
        signals += _about_author(host_sigs, final)
        partial = partial or host_partial
        hops = list(page.redirects) if page else []
        hosts = _hosts(p) + _hosts(final) + [h for u in hops if (h := lexical.parse_host_safe(u))]
        blocklisted, allowlisted = await self.lists(hosts, [p.url, final.url, *hops], final.host)
        # « Site très connu » vaut pour l'hébergeur, pas pour ce qu'on y dépose.
        allowlisted = allowlisted and not lexical.is_storage(final.host)
        if page is not None and page.ok:
            signals = _fix_http(signals, p, final)
            signals += page_signals(page, final, allowlisted)
        signals = _temper_brand_signals(_list_signals(blocklisted, allowlisted, final) + signals)
        total, verdict = score(signals, blocklisted=blocklisted, allowlisted=allowlisted)
        return Analysis(total, verdict, p.host, final.url if final is not p else None, signals, partial)


class RecentAnalyses:
    """Résultats récents, en mémoire vive seulement : un lien envoyé à beaucoup de monde n'est examiné qu'une fois.

    Vie privée : la clé est une empreinte salée (sel propre au processus) et rien n'est gardé si l'adresse de départ ou
    d'arrivée porte des paramètres, un fragment, ou un chemin qui ressemble à un identifiant, un code ou un e-mail."""

    def __init__(self, clock=time.monotonic):
        self.clock, self._salt = clock, os.urandom(32)
        self._items: OrderedDict[bytes, tuple[float, Analysis]] = OrderedDict()  # du plus ancien au plus récent

    def _key(self, raw: str) -> bytes:
        return hashlib.blake2b(raw.encode("utf-8", "surrogatepass"), key=self._salt, digest_size=16).digest()

    def _purge(self) -> None:
        while self._items and (len(self._items) > RECENT_MAX
                               or self.clock() - next(iter(self._items.values()))[0] >= RECENT_TTL_S):
            self._items.popitem(last=False)

    def get(self, raw: str) -> Analysis | None:
        self._purge()
        item = self._items.get(self._key(raw))
        return item[1] if item else None

    def put(self, raw: str, start: ParsedURL, result: Analysis) -> None:
        if result.partial or _personal(start) or (result.final_url and _personal(lexical.parse(result.final_url))):
            return
        key = self._key(raw)
        self._items.pop(key, None)
        self._items[key] = item = (self.clock(), result)
        self._purge()
        # Effacé à l'heure dite même si plus personne n'utilise le service.
        asyncio.get_running_loop().call_later(RECENT_TTL_S, self._drop, key, item)

    def _drop(self, key: bytes, item: tuple[float, Analysis]) -> None:
        if self._items.get(key) is item:
            del self._items[key]


def _personal(p: ParsedURL) -> bool:
    if p.query or p.fragment or p.has_userinfo:
        return True
    segments = unquote(urlsplit(p.url).path).split("/")  # casse d'origine : le base64 y est sensible
    return any("@" in s or lexical.has_b64_email(s) or _looks_like_code(s) for s in segments)


def _looks_like_code(segment: str) -> bool:
    """Jeton, UUID, numéro de dossier… Large exprès : au pire, un lien banal est simplement analysé à nouveau."""
    if re.search(r"\d{5}|[A-Za-z0-9]{20}", segment):
        return True
    word = re.sub(r"[-_.]", "", segment)
    return len(word) >= 10 and bool(re.search(r"\d", word) and re.search(r"[A-Za-z]", word)
                                    or re.search(r"[a-z][A-Z]", word))


def _site(p: ParsedURL) -> tuple[str, str, int | None]:
    """Deux adresses du même site partagent le contrôle d'âge et de cadenas (www., sous-domaine…)."""
    return p.registrable, p.scheme, p.port


def _about_author(host_sigs: list[Signal], site: ParsedURL) -> list[Signal]:
    """Espace de stockage : l'âge du domaine et le cadenas sont ceux de Google, Amazon… pas de l'auteur du fichier."""
    return [s for s in host_sigs if s.weight <= 0] if lexical.is_storage(site.host) else host_sigs


def _before_opening(signals: list[Signal], p: ParsedURL) -> list[Signal]:
    """Lien raccourci pas encore ouvert : la bonne réputation du raccourcisseur ne dit rien de la destination."""
    if p.registrable not in lexical.SHORTENERS:
        return signals
    return [replace(s, detail="La vraie destination est cachée. " + lexical.OWN_DOMAIN_TIP) if s.id == "shortener" else s
            for s in signals if s.weight <= 0]


def _dns_signal(exc: Exception) -> Signal:
    if isinstance(exc, net.NoSuchDomain):
        return Signal("no_dns", -40, "Ce site n'existe pas (ou plus)",
                      "Ce nom ne mène nulle part : lien mort, faute de frappe, ou arnaque déjà fermée.")
    return Signal("dns_unavailable", 0, "Je n'ai pas pu joindre ce site",
                  "Petit souci réseau de mon côté : mon avis repose sur l'adresse seule. Réessaie dans un instant.")


def _list_signals(blocklisted: str | None, allowlisted: bool, site: ParsedURL) -> list[Signal]:
    if blocklisted:
        bad = blocklisted == "malicious"
        return [Signal("blocklist", -60 if bad else -30,
                       "Déjà signalé comme dangereux" if bad else "Déjà signalé comme suspect",
                       "Il est dans mes listes de sites d'arnaque et de piratage. Je le connais bien, celui-là.")]
    if allowlisted:
        return [Signal("allowlist", 25, "Site très connu",
                       f"{site.registrable} fait partie des sites les plus visités au monde.")]
    return []


async def _none():
    return None


# Indices qui confirment qu'un nom proche d'une marque sert bien à tromper.
_CORROBORATING = {"asks_password", "asks_card", "impersonation", "form_elsewhere", "bait_words", "young_domain",
                  "recent_domain", "risky_tld", "blocklist", "tls_invalid", "hidden_email", "storage_page"}


def _temper_brand_signals(signals: list[Signal]) -> list[Signal]:
    """Un nom proche d'une marque sur un domaine ANCIEN, sans aucun autre indice, est le plus souvent un site
    légitime (revolt.tv, finance.fr…) : simple mise en garde au lieu d'une alerte rouge."""
    ids = {s.id for s in signals}
    if "old_domain" not in ids or ids & _CORROBORATING:
        return signals
    return [Signal(s.id, -5, s.title.replace("Copie du nom", "Nom proche de").replace("Il se fait passer pour", "Évoque"),
                   "Le nom rappelle une marque connue, mais ce site existe depuis longtemps et rien d'autre "
                   "ne cloche. Vérifie quand même que c'est bien le site que tu voulais.")
            if s.id in ("typosquat", "brand_in_host") else s for s in signals]


def _hosts(p: ParsedURL) -> list[str]:
    return [p.host, p.registrable]


def _fix_http(signals: list[Signal], start: ParsedURL, final: ParsedURL) -> list[Signal]:
    """Lien http qui bascule tout seul en https : risque bien moindre que http de bout en bout."""
    if start.scheme == "http" and final.scheme == "https":
        return [Signal("http_upgraded", -5, "Pas de cadenas au départ, puis si",
                       "Le lien commence en http, mais le site passe tout seul en connexion sécurisée. Ouf !")
                if s.id == "http" else s for s in signals]
    if start.scheme == "https" and final.scheme == "http" and not any(s.id == "http" for s in signals):
        return signals + [Signal("http", -25, "Arrive sur une page sans cadenas",
                                 "La page finale n'est pas sécurisée : n'y mets aucune info perso.")]
    return signals


def age_signals(domain: str, created: datetime | None) -> list[Signal]:
    if created is None:
        return []
    days = (datetime.now(UTC) - created).days
    if days < 30:
        return [Signal("young_domain", -35, f"Site créé il y a {max(days, 0)} jour{'s' if days > 1 else ''}",
                       "Les sites d'arnaque ne vivent que quelques jours. Un site aussi jeune, ça m'inquiète beaucoup.")]
    if days < 180:
        return [Signal("recent_domain", -15, f"Site créé il y a {days // 30} mois",
                       "Il est tout récent : méfiance s'il prétend être un grand service.")]
    years = days // 365
    if years >= 5:
        return [Signal("old_domain", 15, f"Site en ligne depuis {years} ans", f"{domain} existe depuis {created.year}. Les arnaques, elles, durent rarement si longtemps.")]
    if years >= 2:
        return [Signal("old_domain", 8, f"Site en ligne depuis {years} ans", f"{domain} existe depuis {created.year}.")]
    return []


# Marques simplement citées par un vrai site : reCAPTCHA, Google Play…
_NOISE = re.compile(r"\bgoogle recaptcha\b|\brecaptcha\b[^.]{0,80}\bgoogle\b|\bgoogle play\b")
# … et connexion par un autre compte : « Continuer avec Google ou Apple » (mais pas « Payer avec PayPal »).
_ANY_BRAND = "(?:" + "|".join(map(re.escape, BRANDS)) + ")"
_OTHER_ACCOUNT = re.compile(
    r"\b(?:continu(?:e|er|ez)|sign[ -]?(?:in|up)|log[ -]?in|connect(?:er|ez-vous)?|connexion|identifi(?:er|ez-vous)"
    r"|inscri(?:re|vez-vous|ption)|register)\s+(?:avec|with|via|using)\s+"
    rf"{_ANY_BRAND}\b(?:\s*(?:,|/|\bou\b|\bor\b|\bet\b|\band\b)\s*{_ANY_BRAND}\b)*"
)


def _brand_on_page(page: Page, *, other_accounts: bool = False) -> str | None:
    """Marque dont la page se réclame. `other_accounts` : compter aussi les « Continuer avec Google »."""
    hay = (page.title + " " + page.text[:3000]).lower()
    hay = _NOISE.sub(" ", hay)
    if not other_accounts:
        hay = _OTHER_ACCOUNT.sub(" ", hay)
    for brand in BRANDS:
        if len(brand) >= 4 and re.search(rf"\b{re.escape(brand)}\b", hay):
            return brand
    return None


def page_signals(page: Page, final: ParsedURL, allowlisted: bool) -> list[Signal]:
    out: list[Signal] = []
    if len(page.redirects) >= 3:
        out.append(Signal("many_redirects", -10, f"{len(page.redirects)} redirections",
                          "Le lien rebondit de page en page avant d'arriver : une ruse pour semer les filtres."))
    asks = page.has_password or page.has_card
    if page.has_card:
        out.append(Signal("asks_card", -20, "Il veut ta carte bancaire",
                          "La page demande un numéro de carte ou un IBAN."))
    if page.has_password:
        out.append(Signal("asks_password", -15, "Il demande un mot de passe",
                          "La page affiche un formulaire de connexion."))
    brand = _brand_on_page(page) if asks else None
    if brand and not lexical.official_brand_domain(final.registrable, brand):
        out.append(Signal("impersonation", -45, f"Déguisé en « {brand} »",
                          f"La page se présente comme « {brand} » et te demande des infos, mais elle n'est pas sur "
                          f"{BRANDS[brand][0]}. C'est la signature d'une arnaque !"))
    elif asks and not brand and not allowlisted and not lexical.official_brand(final.registrable) \
            and (other := _brand_on_page(page, other_accounts=True)):
        out.append(Signal("other_account", -10, f"Connexion proposée avec « {other} »",
                          f"Beaucoup de vrais sites le font, mais vérifie que la fenêtre qui s'ouvre est bien sur {BRANDS[other][0]}."))
    if asks:
        foreign = {lexical.registrable_of(h) for a in page.form_actions
                   if (h := lexical.parse_host_safe(a)) and lexical.registrable_of(h) != final.registrable}
        if foreign:
            out.append(Signal("form_elsewhere", -15, "Tes infos partiraient ailleurs",
                              f"Ce que tu tapes serait envoyé à {', '.join(sorted(foreign)[:2])}, pas au site affiché."))
    return out
