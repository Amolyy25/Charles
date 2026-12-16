"""Rate limiting en mémoire, fenêtre glissante. Aucune IP n'est conservée :
la clé client est un HMAC(sel aléatoire du processus, IP) qui n'existe que dans la RAM."""

import hashlib
import hmac
import ipaddress
import math
import threading
import time
from collections import deque

from starlette.requests import Request


class RateLimiter:
    def __init__(self, limit: int, window_s: float, clock=time.monotonic):
        self.limit, self.window, self.clock = limit, window_s, clock
        self._hits: dict[str, deque[float]] = {}
        self._lock = threading.Lock()
        self._last_sweep = clock()

    def hit(self, key: str) -> int:
        """0 si la requête passe, sinon le nombre de secondes avant de pouvoir réessayer."""
        now = self.clock()
        with self._lock:
            if now - self._last_sweep > self.window:
                self._sweep(now)
            q = self._hits.setdefault(key, deque())
            while q and q[0] <= now - self.window:
                q.popleft()
            if len(q) >= self.limit:
                return max(1, math.ceil(q[0] + self.window - now))
            q.append(now)
            return 0

    def _sweep(self, now: float) -> None:
        stale = [k for k, q in self._hits.items() if not q or q[-1] <= now - self.window]
        for k in stale:
            del self._hits[k]
        self._last_sweep = now


def client_key(request: Request, salt: bytes, trust_proxy_headers: bool) -> str:
    ip = request.client.host if request.client else ""
    if trust_proxy_headers:
        # Dernière valeur = celle ajoutée par le proxy de confiance (Caddy).
        forwarded = request.headers.get("x-forwarded-for", "").split(",")[-1].strip()
        ip = forwarded or ip
    try:
        addr = ipaddress.ip_address(ip)
        if addr.version == 6:  # un client IPv6 contrôle tout son /64 : on limite par préfixe
            addr = ipaddress.ip_network(f"{ip}/64", strict=False).network_address
        ip = str(addr)
    except ValueError:
        pass
    return hmac.new(salt, ip.encode(), hashlib.sha256).hexdigest()
