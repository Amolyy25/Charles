"""Règles d'admission d'une entrée brute : validité, allowlist, hébergeurs partagés."""

import re

from app.ingest.shared_hosts import SHARED_HOSTS
from app.normalize import InvalidInput, normalize_domain, normalize_url

_HOST = re.compile(r"^(?:\[[0-9a-f:.]+\]|[a-z0-9_-]+(?:\.[a-z0-9_-]+)+)$")
MAX_HOST = 253
MAX_VALUE = 2048


def _suffixes(host: str):
    labels = host.split(".")
    for i in range(len(labels)):
        yield i, ".".join(labels[i:])


def shared_suffix(host: str) -> str | None:
    return next((s for _, s in _suffixes(host) if s in SHARED_HOSTS), None)


def allowlist_candidates(host: str) -> list[str]:
    """Suffixes de `host` qui, s'ils sont allowlistés, le couvrent. On s'arrête à un hébergeur partagé :
    `evil.github.io` n'hérite pas de l'allowlist de `github.io`."""
    out = []
    for i, cand in _suffixes(host):
        if i and cand in SHARED_HOSTS:
            break
        out.append(cand)
    return out


def is_allowlisted(host: str, allow: set[str]) -> bool:
    """Domaine allowlisté ou sous-domaine d'un allowlisté (voir allowlist_candidates)."""
    return any(c in allow for c in allowlist_candidates(host))


def classify(kind: str, raw: str, allow: set[str]) -> tuple[str, str] | None:
    """Retourne (kind, valeur normalisée) à stocker, ou None si l'entrée est rejetée."""
    try:
        value = normalize_domain(raw) if kind == "domain" else normalize_url(raw)
    except InvalidInput:
        return None
    host = value.split("/", 1)[0]
    if len(host) > MAX_HOST or len(value) > MAX_VALUE or not _HOST.fullmatch(host):
        return None
    suffix = shared_suffix(host)
    if kind == "url" and suffix:
        # URL exacte sur un hébergeur partagé : admise même si l'hébergeur est allowlisté
        # (ex. raw.githubusercontent.com/...), mais jamais la page d'accueil de l'hébergeur.
        return None if value == suffix else (kind, value)
    if is_allowlisted(host, allow):
        return None
    if suffix:
        # Le domaine de l'hébergeur lui-même : jamais. Un sous-domaine d'utilisateur : URL exacte seulement.
        return None if host == suffix else ("url", value)
    return kind, value
