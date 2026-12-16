"""Téléchargement tolérant aux pannes + définition d'une source (liste ligne par ligne)."""

import logging
import time
from collections.abc import Callable
from dataclasses import dataclass

import httpx

# httpx journalise l'URL de chaque requête : elle peut contenir une clé d'API (URLhaus).
logging.getLogger("httpx").setLevel(logging.WARNING)
logging.getLogger("httpcore").setLevel(logging.WARNING)

RETRIES = 3
MAX_BYTES = 150 * 1024 * 1024
_sleep = time.sleep  # remplaçable dans les tests

# Client partagé : timeouts explicites, UA générique (aucune info perso).
CLIENT_KWARGS = dict(
    timeout=httpx.Timeout(60.0, connect=10.0),
    follow_redirects=True,
    headers={"User-Agent": "Charles-Ingest/1.0"},
)


class FeedTooLarge(Exception):
    pass


class _Retryable(Exception):
    pass


def fetch_bytes(client: httpx.Client, url: str, headers: dict[str, str] | None = None) -> bytes:
    """GET avec 3 essais (erreurs réseau, 429, 5xx). Les autres 4xx échouent immédiatement."""
    for attempt in range(1, RETRIES + 1):
        try:
            with client.stream("GET", url, headers=headers) as resp:
                if resp.status_code == 429 or resp.status_code >= 500:
                    raise _Retryable(resp.status_code)
                resp.raise_for_status()
                buf = bytearray()
                for chunk in resp.iter_bytes():
                    buf += chunk
                    if len(buf) > MAX_BYTES:
                        raise FeedTooLarge("feed too large")
                return bytes(buf)
        except (httpx.TransportError, _Retryable):
            if attempt == RETRIES:
                raise
            _sleep(2**attempt)
    raise AssertionError("unreachable")


def parse_lines(raw: bytes) -> list[str]:
    lines = (ln.strip() for ln in raw.decode("utf-8", errors="replace").splitlines())
    return [ln for ln in lines if ln and not ln.startswith("#")]


@dataclass(frozen=True)
class Source:
    name: str
    base_score: int
    feeds: tuple[tuple[str, str], ...]  # (url, kind) ; kind = 'domain' | 'url'
    needs_key: bool = False  # les URLs contiennent "{key}", remplacé par la clé API
    parse: Callable[[bytes], list[str]] = parse_lines

    def fetch(self, client: httpx.Client, api_key: str = "") -> list[tuple[str, str]]:
        """Tout ou rien : si un des flux échoue, la source entière est en échec."""
        return [
            (kind, line)
            for url, kind in self.feeds
            for line in self.parse(fetch_bytes(client, url.format(key=api_key)))
        ]
