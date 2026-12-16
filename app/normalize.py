"""Normalisation + hash8. SOURCE DE VÉRITÉ : l'app iOS doit reproduire EXACTEMENT ceci.

Domaine (entrée = un hôte, avec ou sans port) :
  1. trim des espaces, minuscules
  2. suppression du port (":digits" final ; les IPv6 restent entre crochets)
  3. suppression d'un seul "." final
  4. IDNA / punycode (UTS46, non transitionnel) si l'hôte contient du non-ASCII
  5. suppression d'un seul "www." de tête (si quelque chose le suit)

URL (entrée = URL complète ou sans schéma) :
  1. trim des espaces
  2. suppression du schéma ("xxx://" ou "//" de tête)
  3. autorité = jusqu'au premier de "/", "?", "#" ; userinfo ("...@") supprimé
  4. hôte normalisé comme un domaine
  5. chemin = de l'autorité jusqu'au premier "?" ou "#" ; conservé tel quel
     (casse et pourcentages inchangés), tous les "/" finaux supprimés
  6. résultat = hôte + chemin (query et fragment supprimés)

hash8 = 8 premiers octets de SHA-256 de la chaîne normalisée encodée en UTF-8.
"""

import hashlib
import re

import idna

_SCHEME = re.compile(r"^(?:[A-Za-z][A-Za-z0-9+.\-]*:)?//")
_PORT = re.compile(r":\d*$")


class InvalidInput(ValueError):
    pass


def _normalize_host(host: str) -> str:
    host = host.strip().lower()
    if host.startswith("["):  # IPv6 littérale : on garde "[...]" sans le port
        end = host.find("]")
        if end == -1:
            raise InvalidInput("invalid IPv6 host")
        return host[: end + 1]
    host = _PORT.sub("", host)
    host = host.removesuffix(".")
    if not host:
        raise InvalidInput("empty host")
    if not host.isascii():
        try:
            host = idna.encode(host, uts46=True, transitional=False).decode("ascii")
        except idna.IDNAError as exc:
            raise InvalidInput(f"invalid IDN host: {exc}") from exc
    if host.startswith("www.") and len(host) > 4:
        host = host[4:]
    return host


def normalize_domain(value: str) -> str:
    return _normalize_host(value)


def normalize_url(value: str) -> str:
    rest = _SCHEME.sub("", value.strip(), count=1)
    end = next((i for i, c in enumerate(rest) if c in "/?#"), len(rest))
    authority, remainder = rest[:end], rest[end:]
    host = _normalize_host(authority.rpartition("@")[2])
    path = re.split(r"[?#]", remainder, maxsplit=1)[0].rstrip("/")
    return host + path


def hash8(normalized: str) -> bytes:
    return hashlib.sha256(normalized.encode("utf-8")).digest()[:8]
