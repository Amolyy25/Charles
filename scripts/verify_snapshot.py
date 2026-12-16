#!/usr/bin/env python3
"""Vérifie un snapshot LNKSF1 (indépendant du code de l'app, stdlib uniquement).

  python scripts/verify_snapshot.py snapshot.bin
  python scripts/verify_snapshot.py snapshot.bin --domain 0123456789abcdef --url fedcba9876543210

Contrôle : magic, taille, tri strict (sans doublon), puis recherche dichotomique de
chaque entrée (doit toutes les retrouver) et de hashs aléatoires absents.
Accepte aussi un corps gzip (ex. `curl -o snap.gz ...`). Code retour 0 si tout est OK.
"""

import argparse
import gzip
import os
import struct
import sys

MAGIC = b"LNKSF1"
HEADER = struct.Struct(">6sIII")
N = 8


def load(path: str) -> bytes:
    with open(path, "rb") as f:
        data = f.read()
    return gzip.decompress(data) if data[:2] == b"\x1f\x8b" else data


def bsearch(data: bytes, start: int, count: int, h: bytes) -> bool:
    lo, hi = 0, count
    while lo < hi:
        mid = (lo + hi) // 2
        cur = data[start + mid * N : start + (mid + 1) * N]
        if cur == h:
            return True
        lo, hi = (mid + 1, hi) if cur < h else (lo, mid)
    return False


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("file")
    ap.add_argument("--domain", action="append", default=[], metavar="HEX16")
    ap.add_argument("--url", action="append", default=[], metavar="HEX16")
    args = ap.parse_args()

    data = load(args.file)
    if len(data) < HEADER.size:
        sys.exit("FAIL: fichier trop court")
    magic, version, nd, nu = HEADER.unpack_from(data)
    if magic != MAGIC:
        sys.exit(f"FAIL: magic {magic!r} != {MAGIC!r}")
    if len(data) != HEADER.size + N * (nd + nu):
        sys.exit("FAIL: taille incohérente avec l'en-tête")
    print(f"OK en-tête  version={version} domaines={nd} urls={nu} taille={len(data)}")

    sections = {"domains": (HEADER.size, nd), "urls": (HEADER.size + N * nd, nu)}
    for name, (start, count) in sections.items():
        hashes = [data[start + i * N : start + (i + 1) * N] for i in range(count)]
        if any(a >= b for a, b in zip(hashes, hashes[1:])):
            sys.exit(f"FAIL: {name} non trié strictement")
        missing = sum(not bsearch(data, start, count, h) for h in hashes)
        if missing:
            sys.exit(f"FAIL: {missing} {name} introuvables par dichotomie")
        present = set(hashes)
        false_pos = sum(
            h not in present and bsearch(data, start, count, h)
            for h in (os.urandom(N) for _ in range(2000))
        )
        if false_pos:
            sys.exit(f"FAIL: {false_pos} faux positifs sur hashs aléatoires ({name})")
        print(f"OK {name:8} trié, {count} retrouvés par dichotomie, 0 faux positif")

    for kind, values in (("domains", args.domain), ("urls", args.url)):
        for hx in values:
            found = bsearch(data, *sections[kind], bytes.fromhex(hx))
            print(f"{'TROUVÉ ' if found else 'absent '} {kind[:-1]} {hx}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
