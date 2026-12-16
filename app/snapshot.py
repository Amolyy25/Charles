"""Snapshot binaire LNKSF1.

  "LNKSF1" (6 o) | version u32 BE (timestamp unix) | nDomains u32 BE | nUrls u32 BE
  | nDomains x 8 o (hash8 triés, ordre lexicographique des octets)
  | nUrls    x 8 o (idem)
"""

import calendar
import hashlib
import os
import struct
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import Entry

MAGIC = b"LNKSF1"
HASH_LEN = 8
_HEADER = struct.Struct(">6sIII")


class InvalidSnapshot(ValueError):
    pass


@dataclass(frozen=True)
class SnapshotMeta:
    version: int
    n_domains: int
    n_urls: int
    size_bytes: int
    sha256: str


def build(domains, urls, version: int) -> bytes:
    d, u = sorted(set(domains)), sorted(set(urls))
    if any(len(h) != HASH_LEN for h in (*d, *u)):
        raise ValueError("every hash must be 8 bytes")
    return _HEADER.pack(MAGIC, version, len(d), len(u)) + b"".join(d) + b"".join(u)


class Snapshot:
    """Lecture + recherche dichotomique sur le buffer, sans le décompresser en objets."""

    def __init__(self, data: bytes):
        if len(data) < _HEADER.size:
            raise InvalidSnapshot("truncated header")
        magic, self.version, self.n_domains, self.n_urls = _HEADER.unpack_from(data)
        if magic != MAGIC:
            raise InvalidSnapshot("bad magic")
        if len(data) != _HEADER.size + HASH_LEN * (self.n_domains + self.n_urls):
            raise InvalidSnapshot("size does not match header")
        self._data = data
        self._domains_at = _HEADER.size
        self._urls_at = self._domains_at + HASH_LEN * self.n_domains

    def _search(self, start: int, count: int, h: bytes) -> bool:
        lo, hi = 0, count
        while lo < hi:
            mid = (lo + hi) // 2
            at = start + mid * HASH_LEN
            cur = self._data[at : at + HASH_LEN]
            if cur == h:
                return True
            if cur < h:
                lo = mid + 1
            else:
                hi = mid
        return False

    def has_domain(self, h: bytes) -> bool:
        return self._search(self._domains_at, self.n_domains, h)

    def has_url(self, h: bytes) -> bool:
        return self._search(self._urls_at, self.n_urls, h)


def meta_of(data: bytes) -> SnapshotMeta:
    snap = Snapshot(data)
    return SnapshotMeta(
        version=snap.version,
        n_domains=snap.n_domains,
        n_urls=snap.n_urls,
        size_bytes=len(data),
        sha256=hashlib.sha256(data).hexdigest(),
    )


def build_from_db(session: Session, now: datetime) -> bytes:
    """`now` : UTC naïf (cf. app.db.utcnow). Les entrées expirées sont exclues."""
    rows = session.execute(select(Entry.kind, Entry.hash8).where(Entry.expires_at > now)).all()
    return build(
        (h for k, h in rows if k == "domain"),
        (h for k, h in rows if k == "url"),
        version=calendar.timegm(now.timetuple()),
    )


def write_atomic(path: Path, data: bytes) -> None:
    """Écriture atomique : l'API ne voit jamais un fichier à moitié écrit."""
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{path.name}.tmp")
    with open(tmp, "wb") as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)


def generate(session: Session, path: Path, now: datetime) -> SnapshotMeta:
    """Réécrit le fichier seulement si le contenu change (la `version` seule ne compte pas),
    pour que les clients ne retéléchargent pas un snapshot identique chaque heure."""
    data = build_from_db(session, now)
    if path.exists():
        old = path.read_bytes()
        if old[10:] == data[10:] and old[:6] == MAGIC:  # saute magic + version
            return meta_of(old)
    write_atomic(path, data)
    return meta_of(data)
