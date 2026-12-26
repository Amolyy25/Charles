"""Vérifications réseau : résolution DNS (avec garde anti-SSRF), certificat TLS, âge du domaine (RDAP).

Garde anti-SSRF : on ne contacte jamais une adresse non publique (boucle locale, réseau privé, métadonnées
du fournisseur cloud, réseau Docker…). La connexion TLS est faite vers l'IP déjà vérifiée (pas de 2e résolution)."""

import asyncio
import ipaddress
import socket
import ssl
import time
from dataclasses import dataclass
from datetime import UTC, datetime
from functools import lru_cache

import certifi
import httpx

DNS_TIMEOUT = 4.0
TLS_TIMEOUT = 6.0
RDAP_TIMEOUT = 6.0
RDAP_BOOTSTRAP = "https://data.iana.org/rdap/dns.json"
RDAP_CACHE_TTL = 24 * 3600


class NoSuchDomain(Exception):
    pass


class UnsafeTarget(Exception):
    pass


class DNSUnavailable(OSError):
    """Résolution impossible pour l'instant (panne, délai dépassé) : on ne sait PAS si le site existe."""


# Seules ces réponses veulent dire « ce nom n'existe pas » ; les autres erreurs sont passagères.
_NO_SUCH_NAME = {getattr(socket, n) for n in ("EAI_NONAME", "EAI_NODATA") if hasattr(socket, n)}


def is_public(ip: str) -> bool:
    addr = ipaddress.ip_address(ip.split("%", 1)[0])
    if isinstance(addr, ipaddress.IPv6Address) and addr.ipv4_mapped:
        addr = addr.ipv4_mapped
    return addr.is_global and not addr.is_multicast


async def resolve(host: str) -> list[str]:
    """IPs du nom (ou l'IP littérale). Lève NoSuchDomain si le nom n'existe pas, DNSUnavailable si la résolution
    échoue pour l'instant, UnsafeTarget si une IP est privée."""
    host = host.strip("[]")
    try:
        ips = [str(ipaddress.ip_address(host))]
    except ValueError:
        loop = asyncio.get_running_loop()
        try:
            infos = await asyncio.wait_for(loop.getaddrinfo(host, None, type=socket.SOCK_STREAM), DNS_TIMEOUT)
        except socket.gaierror as exc:
            if exc.errno in _NO_SUCH_NAME:
                raise NoSuchDomain(host) from exc
            raise DNSUnavailable(host) from exc
        except asyncio.TimeoutError as exc:
            raise DNSUnavailable(host) from exc
        ips = list(dict.fromkeys(info[4][0] for info in infos))
    if not ips or not all(is_public(ip) for ip in ips):
        raise UnsafeTarget(host)
    return ips


@dataclass(frozen=True)
class TLSInfo:
    valid: bool
    error: str | None = None
    issuer: str | None = None
    not_before: datetime | None = None


@lru_cache(maxsize=1)
def _tls_context() -> ssl.SSLContext:
    """Partagé : relire tous les certificats racines à chaque lien bloquerait la boucle ~10 ms."""
    return ssl.create_default_context(cafile=certifi.where())


async def tls_info(host: str, ip: str, port: int = 443) -> TLSInfo | None:
    """Poignée de main TLS vers `ip` en présentant `host` (SNI) et en vérifiant le certificat. None si injoignable."""
    ctx = _tls_context()
    try:
        _, writer = await asyncio.wait_for(
            asyncio.open_connection(ip, port, ssl=ctx, server_hostname=host.strip("[]")), TLS_TIMEOUT
        )
    except ssl.SSLCertVerificationError as exc:
        return TLSInfo(valid=False, error=exc.verify_message or "certificate verify failed")
    except (OSError, asyncio.TimeoutError, ssl.SSLError):
        return None
    try:
        cert = writer.get_extra_info("peercert") or {}
        issuer = dict(x[0] for x in cert.get("issuer", ())).get("organizationName")
        nb = cert.get("notBefore")
        not_before = datetime.fromtimestamp(ssl.cert_time_to_seconds(nb), UTC) if nb else None
        return TLSInfo(valid=True, issuer=issuer, not_before=not_before)
    finally:
        writer.close()


class RDAP:
    """Date de création d'un domaine via RDAP (successeur de WHOIS), serveur du registre trouvé par l'amorce IANA.
    Cache mémoire 24 h (une date de création ne change pas) ; aucune URL envoyée, seulement le domaine."""

    def __init__(self, client: httpx.AsyncClient, clock=time.monotonic):
        self.client, self.clock = client, clock
        self._bootstrap: tuple[float, dict[str, str]] | None = None
        self._cache: dict[str, tuple[float, datetime | None]] = {}

    async def _servers(self) -> dict[str, str]:
        if self._bootstrap and self.clock() - self._bootstrap[0] < RDAP_CACHE_TTL:
            return self._bootstrap[1]
        data = (await self.client.get(RDAP_BOOTSTRAP, timeout=RDAP_TIMEOUT)).raise_for_status().json()
        servers = {tld: urls[0].rstrip("/") + "/" for tlds, urls in data["services"] for tld in tlds if urls}
        self._bootstrap = (self.clock(), servers)
        return servers

    async def created(self, domain: str) -> datetime | None:
        hit = self._cache.get(domain)
        if hit and self.clock() - hit[0] < RDAP_CACHE_TTL:
            return hit[1]
        try:
            base = (await self._servers()).get(domain.rsplit(".", 1)[-1])
            if base is None:
                return None
            resp = await self.client.get(f"{base}domain/{domain}", timeout=RDAP_TIMEOUT,
                                         headers={"Accept": "application/rdap+json"})
            if resp.status_code != 200:
                return None
            events = resp.json().get("events", [])
            date = next((e.get("eventDate") for e in events if e.get("eventAction") == "registration"), None)
            created = datetime.fromisoformat(date.replace("Z", "+00:00")) if date else None
        except (httpx.HTTPError, ValueError, KeyError):
            return None  # registre muet : on ne met pas en cache, on réessaiera
        if created and created.tzinfo is None:
            created = created.replace(tzinfo=UTC)
        self._cache[domain] = (self.clock(), created)
        if len(self._cache) > 50_000:
            self._cache.clear()
        return created
