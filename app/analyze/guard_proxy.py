"""Mandataire local imposé à Chromium (service renderer) : la seule porte du navigateur vers le réseau.

Chaque nom est résolu UNE fois, toute IP non publique est refusée (403) et la connexion part vers l'IP vérifiée :
pas de « DNS rebinding » possible, WebSockets et redirections compris. Ports limités aux ports web."""

import asyncio
from urllib.parse import urlsplit

from app.analyze import net
from app.analyze.net import NoSuchDomain, UnsafeTarget

PROXY_PORTS = {80, 443, 8080, 8443}   # pas de balayage d'autres ports, même sur des IP publiques
PROXY_IDLE_S = 30


class GuardProxy:
    """Mandataire HTTP minimal (CONNECT pour https/wss, requêtes absolues pour http) qui épingle l'IP vérifiée."""

    def __init__(self):
        self.server: asyncio.base_events.Server | None = None
        self.port = 0

    async def start(self) -> None:
        self.server = await asyncio.start_server(self._handle, "127.0.0.1", 0)
        self.port = self.server.sockets[0].getsockname()[1]

    async def close(self) -> None:
        if self.server:
            self.server.close()

    @staticmethod
    async def _open(host: str, port: int):
        if port not in PROXY_PORTS:
            raise UnsafeTarget(host)
        ip = (await net.resolve(host))[0]  # lève UnsafeTarget / NoSuchDomain
        return await asyncio.wait_for(asyncio.open_connection(ip, port), 8)

    async def _handle(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        upstream = None
        try:
            head = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), PROXY_IDLE_S)
            lines = head.decode("latin-1").split("\r\n")
            method, target, version = lines[0].split(" ", 2)
            if method == "CONNECT":
                host, _, port = target.rpartition(":")
                upstream = await self._open(host.strip("[]"), int(port))
                writer.write(b"HTTP/1.1 200 Connection Established\r\n\r\n")
                await writer.drain()
            else:
                parts = urlsplit(target)
                if parts.scheme != "http" or not parts.hostname:
                    raise UnsafeTarget(target)
                upstream = await self._open(parts.hostname, parts.port or 80)
                path = (parts.path or "/") + (f"?{parts.query}" if parts.query else "")
                # Une requête par connexion : on ne réutilise jamais un tunnel épinglé pour un autre hôte.
                kept = [l for l in lines[1:] if l and not l.lower().startswith(("proxy-connection:", "connection:", "keep-alive:"))]
                upstream[1].write(f"{method} {path} {version}\r\n".encode("latin-1")
                                  + "\r\n".join(kept + ["Connection: close", "", ""]).encode("latin-1"))
                await upstream[1].drain()
            # Dès qu'un côté se ferme, on ferme tout (Chromium garde sa connexion ouverte en http).
            tasks = [asyncio.create_task(self._pipe(reader, upstream[1])),
                     asyncio.create_task(self._pipe(upstream[0], writer))]
            _, pending = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
            for t in pending:
                t.cancel()
        except (UnsafeTarget, NoSuchDomain):
            writer.write(b"HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        except (OSError, ValueError, asyncio.TimeoutError, asyncio.IncompleteReadError, asyncio.LimitOverrunError):
            pass
        finally:
            for w in (writer, upstream[1] if upstream else None):
                if w is not None:
                    w.close()

    @staticmethod
    async def _pipe(src: asyncio.StreamReader, dst: asyncio.StreamWriter) -> None:
        try:
            while data := await asyncio.wait_for(src.read(65536), PROXY_IDLE_S):
                dst.write(data)
                await dst.drain()
        except (OSError, asyncio.TimeoutError):
            pass
        finally:
            if dst.can_write_eof():
                try:
                    dst.write_eof()
                except OSError:
                    pass
