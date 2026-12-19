"""Orchestration de l'analyse d'un lien → Analysis (score de confiance + signaux expliqués).

Ordre : adresse (lexical) → DNS (+ garde anti-SSRF) → en parallèle rendu de la page, âge du domaine, TLS →
si le lien redirige vers un autre site, ce site final est évalué à son tour → listes → score."""

import asyncio
import logging
import re
from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from datetime import UTC, datetime

import httpx

from app.analyze import lexical, net
from app.analyze.brands import BRANDS
from app.analyze.lexical import ParsedURL
from app.analyze.signals import Analysis, Signal, score

log = logging.getLogger("charles.analyze")

RENDER_TIMEOUT = 26.0
# Durée maximale d'une analyse complète (la route renvoie 504 au-delà). L'app attend un peu plus (50 s).
ANALYZE_BUDGET_S = 35.0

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
    def __init__(self, client: httpx.AsyncClient, renderer_url: str | None, lists: ListsLookup):
        self.client, self.renderer_url, self.lists = client, renderer_url, lists
        self.rdap = net.RDAP(client)

    async def render(self, url: str) -> Page | None:
        if not self.renderer_url:
            return None
        try:
            resp = await self.client.post(f"{self.renderer_url}/render", json={"url": url}, timeout=RENDER_TIMEOUT)
            d = resp.raise_for_status().json()
        except (httpx.HTTPError, ValueError) as exc:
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

    async def analyze(self, raw: str) -> Analysis:
        p = lexical.parse(raw)  # lève lexical.BadURL
        signals = lexical.signals(p)
        partial = False
        try:
            ips = await net.resolve(p.host)  # lève net.UnsafeTarget
        except (net.NoSuchDomain, net.DNSUnavailable) as exc:
            missing = isinstance(exc, net.NoSuchDomain)
            signals.append(
                Signal("no_dns", -40, "Ce site n'existe pas (ou plus)",
                       "Ce nom ne mène nulle part : lien mort, faute de frappe, ou arnaque déjà fermée.") if missing else
                Signal("dns_unavailable", 0, "Je n'ai pas pu joindre ce site",
                       "Petit souci réseau de mon côté : mon avis repose sur l'adresse seule. Réessaie dans un instant."))
            blocklisted, allowlisted = await self.lists(_hosts(p), [p.url], p.host)
            total, verdict = score(signals, blocklisted=blocklisted, allowlisted=allowlisted and not missing)
            return Analysis(total, verdict, p.host, None, signals, partial=not missing)

        page, (host_sigs, host_partial) = await asyncio.gather(self.render(p.url), self.host_checks(p, ips))
        # Adresse tapée sans schéma et https refusé net : on tente http. Pas après un délai dépassé (budget).
        if not p.had_scheme and page is not None and not page.ok and page.error == "unreachable":
            page = await self.render("http://" + p.url.removeprefix("https://"))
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
        if (final.registrable, final.scheme, final.port) != (p.registrable, p.scheme, p.port):  # autre site, https…
            try:
                host_sigs, host_partial = await self.host_checks(final, await net.resolve(final.host))
            except (net.NoSuchDomain, net.UnsafeTarget, net.DNSUnavailable):
                # Jamais l'âge ou le cadenas du site de départ pour juger la destination (ex. bit.ly → arnaque).
                host_sigs, host_partial = [Signal(
                    "destination_unchecked", 0, "Destination non vérifiée",
                    f"Je n'ai pas pu examiner {final.host} en détail : prudence.")], True
        storage = lexical.is_storage(final.host)
        if storage:  # l'âge du domaine et le cadenas sont ceux de Google, Amazon, Oracle… pas de l'auteur du fichier
            host_sigs = [s for s in host_sigs if s.weight <= 0]
        signals += host_sigs
        partial = partial or host_partial
        if page is not None and page.ok:
            signals = _fix_http(signals, p, final)
            signals += page_signals(page, final)

        hops = list(page.redirects) if page else []
        hosts = _hosts(p) + _hosts(final) + [h for u in hops if (h := lexical.parse_host_safe(u))]
        blocklisted, allowlisted = await self.lists(hosts, [p.url, final.url, *hops], final.host)
        allowlisted = allowlisted and not storage  # « site très connu » vaut pour l'hébergeur, pas pour ce qu'on y dépose
        if blocklisted:
            signals.insert(0, Signal("blocklist", -60 if blocklisted == "malicious" else -30,
                                     "Déjà signalé comme dangereux" if blocklisted == "malicious" else "Déjà signalé comme suspect",
                                     "Il est dans mes listes de sites d'arnaque et de piratage. Je le connais bien, celui-là."))
        elif allowlisted:
            signals.insert(0, Signal("allowlist", 25, "Site très connu",
                                     f"{final.registrable} fait partie des sites les plus visités au monde."))
        signals = _temper_brand_signals(signals)
        total, verdict = score(signals, blocklisted=blocklisted, allowlisted=allowlisted)
        return Analysis(total, verdict, p.host, final.url if final is not p else None, signals, partial)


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


def _brand_on_page(page: Page) -> str | None:
    hay = (page.title + " " + page.text[:3000]).lower()
    for brand in BRANDS:
        if len(brand) >= 4 and re.search(rf"\b{re.escape(brand)}\b", hay):
            return brand
    return None


def page_signals(page: Page, final: ParsedURL) -> list[Signal]:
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
    if asks:
        foreign = {lexical.registrable_of(h) for a in page.form_actions
                   if (h := lexical.parse_host_safe(a)) and lexical.registrable_of(h) != final.registrable}
        if foreign:
            out.append(Signal("form_elsewhere", -15, "Tes infos partiraient ailleurs",
                              f"Ce que tu tapes serait envoyé à {', '.join(sorted(foreign)[:2])}, pas au site affiché."))
    return out
