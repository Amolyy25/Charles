"""Signaux tirés de l'adresse seule (aucun accès réseau) : schéma, hôte, marques imitées, mots-appâts."""

import ipaddress
import re
from dataclasses import dataclass
from urllib.parse import unquote, urlsplit

import idna
import tldextract

from app.analyze.brands import BRANDS, WHOLE_LABEL_ONLY
from app.analyze.signals import Signal
from app.normalize import InvalidInput, normalize_domain

_extract = tldextract.TLDExtract(suffix_list_urls=())  # liste des suffixes embarquée : aucun téléchargement

ALLOWED_PORTS = {None, 80, 443, 8080, 8443}

RISKY_TLDS = frozenset(
    "zip mov xyz top click loan work gq tk ml cf ga icu cyou rest buzz cfd sbs monster lol quest bond "
    "vip win bid country stream download racing review kim men date party trade accountant science "
    "cricket faith webcam pw su".split()
)
SHORTENERS = frozenset(
    "bit.ly tinyurl.com t.co goo.gl ow.ly is.gd buff.ly cutt.ly rebrand.ly shorturl.at rb.gy t.ly "
    "tiny.cc bl.ink lnkd.in s.id v.gd qrco.de urlz.fr shorturl.asia u.to clck.ru".split()
)
BAIT_WORDS = (
    "login", "signin", "verify", "verif", "secure", "account", "compte", "update", "confirm", "banking",
    "password", "unlock", "debloq", "suspend", "colis", "livraison", "parcel", "delivery", "paiement",
    "payment", "rembours", "refund", "amende", "facture", "invoice", "wallet", "gift", "cadeau", "bonus",
    "gagnant", "winner", "urgent", "authenticat", "identif", "validation", "reactiv",
)
# Caractères latins imités par d'autres alphabets (cyrillique, grec) : sous-ensemble suffisant pour les marques.
_CONFUSABLES = str.maketrans("аеорсухіјѕԁɡһӏαονρτυ", "aeopcyxijsdghlaovptu")
_LEET = str.maketrans("013457@$", "oleastas")


class BadURL(ValueError):
    pass


@dataclass(frozen=True)
class ParsedURL:
    url: str            # URL à visiter (schéma ajouté si absent)
    scheme: str
    host: str           # normalisé (minuscules, punycode, sans « www. »)
    registrable: str    # domaine enregistrable (ex. impots.gouv.fr) ; l'hôte lui-même pour une IP
    is_ip: bool
    port: int | None    # port explicite de l'URL (None = port par défaut du schéma)
    had_scheme: bool
    has_userinfo: bool
    path_and_query: str


def parse(raw: str) -> ParsedURL:
    raw = raw.strip()
    had_scheme = bool(re.match(r"^[a-zA-Z][a-zA-Z0-9+.\-]*://", raw))
    url = raw if had_scheme else "https://" + raw.removeprefix("//")
    try:
        parts = urlsplit(url)
        port = parts.port
    except ValueError as exc:
        raise BadURL(str(exc)) from exc
    if parts.scheme.lower() not in ("http", "https") or not parts.hostname:
        raise BadURL("only http(s) links with a host")
    if port not in ALLOWED_PORTS:
        raise BadURL("port not allowed")
    # urlsplit retire les crochets d'une IPv6 : on les remet, sinon « :1111 » final passerait pour un port.
    hostname = f"[{parts.hostname}]" if ":" in parts.hostname else parts.hostname
    try:
        host = normalize_domain(hostname)
    except InvalidInput as exc:
        raise BadURL(str(exc)) from exc
    is_ip = _is_ip(host)
    ext = _extract(host)
    registrable = host if is_ip else (ext.top_domain_under_public_suffix or host)
    return ParsedURL(
        url=url, scheme=parts.scheme.lower(), host=host, registrable=registrable, is_ip=is_ip, port=port,
        had_scheme=had_scheme, has_userinfo="@" in parts.netloc,
        path_and_query=unquote(parts.path + ("?" + parts.query if parts.query else "")).lower(),
    )


def parse_host_safe(url: str) -> str | None:
    """Hôte normalisé d'une URL http(s) absolue, ou None (javascript:, relative, invalide…)."""
    try:
        return parse(url).host if re.match(r"^https?://", url, re.I) else None
    except BadURL:
        return None


def registrable_of(host: str) -> str:
    return host if _is_ip(host) else (_extract(host).top_domain_under_public_suffix or host)


def _is_ip(host: str) -> bool:
    try:
        ipaddress.ip_address(host.strip("[]"))
        return True
    except ValueError:
        return False


def official_brand_domain(registrable: str, brand: str) -> bool:
    return any(registrable == d or registrable.endswith("." + d) for d in BRANDS[brand])


def _distance(a: str, b: str) -> int:
    """Damerau-Levenshtein (transpositions adjacentes), suffisant pour des libellés courts."""
    d = [[0] * (len(b) + 1) for _ in range(len(a) + 1)]
    for i in range(len(a) + 1):
        d[i][0] = i
    for j in range(len(b) + 1):
        d[0][j] = j
    for i in range(1, len(a) + 1):
        for j in range(1, len(b) + 1):
            cost = a[i - 1] != b[j - 1]
            d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
            if i > 1 and j > 1 and a[i - 1] == b[j - 2] and a[i - 2] == b[j - 1]:
                d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1)
    return d[len(a)][len(b)]


def _unicode_host(host: str) -> str:
    try:
        return idna.decode(host)
    except idna.IDNAError:
        return host


# Mots que les faux sites collent à une marque (« paypal-secure », « ameliremboursement », « amazon24 »).
BRAND_AFFIXES = frozenset(
    "login signin secure securite support service services client clients verif verify verification account compte "
    "comptes update maj help aide info infos online enligne web app connect connexion mon my espace assistance "
    "rembours remboursement fr france officiel official auth id pay paiement payment suivi tracking colis livraison "
    "delivery sms mobile portail acces access confirm confirmation alert alerte bank banque".split()
)


def _cites(token: str, key: str) -> bool:
    """Le jeton EST la marque, ou la marque collée à un mot-appât / des chiffres (pas « amelie », « outlookindia »)."""
    if token == key:
        return True
    for rest in (token[len(key):] if token.startswith(key) else None, token[:-len(key)] if token.endswith(key) else None):
        if rest and (rest.isdigit() or rest in BRAND_AFFIXES):
            return True
    return False


# Rappel affiché dès qu'un lien cache ou change sa vraie destination.
OWN_DOMAIN_TIP = ("Rappel : une banque, La Poste, les impôts ou l'Assurance Maladie utilisent toujours leur propre "
                  "adresse (comme laposte.fr ou impots.gouv.fr), jamais un lien raccourci ni un site qui redirige ailleurs.")


def official_brand(registrable: str) -> str | None:
    """Marque suivie dont ce domaine est l'un des sites officiels, s'il y en a une."""
    return next((b for b in BRANDS if official_brand_domain(registrable, b)), None)


def brand_signals(p: ParsedURL) -> list[Signal]:
    """Marque citée dans l'hôte hors de ses domaines officiels, ou nom de domaine qui en est une copie à 1-2 lettres près."""
    if p.is_ip or official_brand(p.registrable):
        return []  # le site EST une marque suivie (ou l'une de ses filiales listées)
    skeleton = _unicode_host(p.host).translate(_CONFUSABLES)
    tokens = [t for t in re.split(r"[.\-_]", skeleton) if t]
    sld = _extract(p.host).domain
    sld_skeleton = _unicode_host(sld).translate(_CONFUSABLES).translate(_LEET).replace("rn", "m").replace("vv", "w")
    sld_flat = sld_skeleton.replace("-", "")
    for brand in BRANDS:
        key = brand.replace("-", "")
        if brand in WHOLE_LABEL_ONLY:
            cited = key in tokens
        else:
            cited = any(_cites(t, key) for t in tokens) or ("-" in brand and brand in skeleton)
        if cited:
            return [Signal("brand_in_host", -40, f"Il se fait passer pour « {brand} »",
                           f"L'adresse parle de « {brand} », mais ce n'est pas leur site ! "
                           f"Le vrai, c'est {BRANDS[brand][0]}.")]
        # Copie à une ou deux lettres près : seulement pour des noms assez longs (« steam »/« stream » est un vrai mot).
        if len(key) >= 6 and sld_flat != key and _distance(sld_flat, key) <= (1 if len(key) < 8 else 2):
            return [Signal("typosquat", -45, f"Copie du nom « {brand} »",
                           f"Regarde bien : « {p.registrable} » ressemble à {BRANDS[brand][0]} à une ou deux lettres près. "
                           "C'est le vieux truc des faux sites.")]
        if sld != sld_skeleton and sld_flat == key:
            return [Signal("typosquat", -45, f"Copie du nom « {brand} »",
                           f"« {p.registrable} » maquille ses lettres (un « rn » pour un « m », un « 1 » pour un « l »…) "
                           f"pour ressembler à {BRANDS[brand][0]}. Malin, mais je l'ai vu !")]
    return []


def signals(p: ParsedURL) -> list[Signal]:
    out: list[Signal] = []
    if p.scheme == "http":
        out.append(Signal("http", -25, "Pas de cadenas (http)",
                          "Le lien commence par « http:// » : ce que tu tapes sur ce site peut être lu en chemin. "
                          "N'y mets jamais de mot de passe ni de carte bancaire."))
    if p.is_ip:
        out.append(Signal("ip_host", -35, "Des chiffres au lieu d'un nom",
                          "Les vrais services ont un nom (comme laposte.fr), pas une suite de chiffres. Ça cache quelque chose."))
    if p.has_userinfo:
        out.append(Signal("userinfo", -30, "Adresse piégée avec un « @ »",
                          "Tout ce qui est avant le « @ » ne compte pas : le vrai site, c'est ce qui vient après."))
    if "xn--" in p.host:
        out.append(Signal("idn", -20, "Des lettres déguisées",
                          f"Son vrai nom est « {p.host} » : des lettres d'autres alphabets imitent parfois un site connu."))
    out += brand_signals(p)
    if p.registrable in SHORTENERS:
        out.append(Signal("shortener", -10, "Lien raccourci",
                          "La vraie destination est cachée. Je suis allé voir où il mène pour toi. " + OWN_DOMAIN_TIP))
    tld = p.registrable.rsplit(".", 1)[-1]
    if not p.is_ip and tld in RISKY_TLDS:
        out.append(Signal("risky_tld", -15, f"Terminaison « .{tld} » à risque",
                          "Cette fin d'adresse coûte presque rien : les arnaqueurs l'adorent."))
    sub = p.host.removesuffix(p.registrable).rstrip(".")
    if sub.count(".") >= 3:
        out.append(Signal("deep_subdomains", -10, "Nom à rallonge",
                          "Plein de morceaux dans le nom : une astuce pour cacher le vrai site au milieu."))
    if _unicode_host(p.registrable).count("-") >= 3:
        out.append(Signal("hyphens", -10, "Beaucoup de tirets",
                          "Les faux sites aiment enchaîner les mots, du genre service-client-remboursement."))
    haystack = p.host + p.path_and_query
    baits = sorted({w for w in BAIT_WORDS if w in haystack})
    if baits:
        out.append(Signal("bait_words", -15 if len(baits) >= 2 else -8, "Des mots-appâts",
                          "J'ai repéré : " + ", ".join(baits[:4]) + ". Les arnaques adorent ces mots-là."))
    if len(p.url) > 150:
        out.append(Signal("long_url", -5, "Adresse très longue", "Une adresse interminable sert souvent à noyer le vrai site."))
    return out
