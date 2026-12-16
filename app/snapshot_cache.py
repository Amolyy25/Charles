import gzip
import logging
import threading
from dataclasses import dataclass
from pathlib import Path

from app.snapshot import InvalidSnapshot, SnapshotMeta, meta_of

log = logging.getLogger("charles.api")


@dataclass(frozen=True)
class LoadedSnapshot:
    data: bytes
    gz: bytes
    meta: SnapshotMeta


class SnapshotCache:
    """Garde le snapshot (et sa version gzip, compressée une seule fois) en mémoire ;
    recharge dès que le fichier est remplacé par l'ingestion."""

    def __init__(self, path: Path):
        self.path = path
        self._key: tuple[int, int] | None = None
        self._loaded: LoadedSnapshot | None = None
        self._lock = threading.Lock()

    def get(self) -> LoadedSnapshot | None:
        try:
            st = self.path.stat()
        except FileNotFoundError:
            return None
        key = (st.st_mtime_ns, st.st_size)
        if key == self._key:  # déjà vu (valide ou non) : pas de relecture
            return self._loaded
        with self._lock:
            if key == self._key:
                return self._loaded
            data = self.path.read_bytes()
            try:
                meta = meta_of(data)
            except InvalidSnapshot:
                log.error("snapshot file is invalid, keeping the previous one")
                self._key = key  # mémorise l'échec ; on continue de servir le dernier snapshot valide
                return self._loaded
            self._loaded = LoadedSnapshot(data, gzip.compress(data, compresslevel=6, mtime=0), meta)
            self._key = key
            return self._loaded
