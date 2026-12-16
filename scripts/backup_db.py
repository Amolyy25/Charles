#!/usr/bin/env python3
"""Sauvegarde à chaud de la base SQLite (API de backup : cohérente même pendant une ingestion).

  python scripts/backup_db.py [--keep 7]     # DATA_DIR/charles.db -> DATA_DIR/backups/

Vérifie l'intégrité de la copie, puis ne garde que les N plus récentes.
"""

import argparse
import os
import sqlite3
import sys
from datetime import datetime
from pathlib import Path


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--keep", type=int, default=7)
    args = ap.parse_args()
    if args.keep < 1:
        ap.error("--keep doit être >= 1")

    data_dir = Path(os.environ.get("DATA_DIR", "data"))
    src_path = data_dir / "charles.db"
    if not src_path.exists():
        sys.exit(f"base introuvable : {src_path}")
    out_dir = data_dir / "backups"
    out_dir.mkdir(parents=True, exist_ok=True)
    dest = out_dir / f"charles-{datetime.now():%Y%m%d-%H%M%S-%f}.db"

    src = sqlite3.connect(f"file:{src_path}?mode=ro", uri=True)
    dst = sqlite3.connect(dest)
    with dst:
        src.backup(dst)
    result = dst.execute("PRAGMA integrity_check").fetchone()[0]
    src.close()
    dst.close()
    if result != "ok":
        dest.unlink()
        sys.exit(f"copie corrompue : {result}")

    for old in sorted(out_dir.glob("charles-*.db"))[: -args.keep]:
        old.unlink()
    print(dest)
    return 0


if __name__ == "__main__":
    sys.exit(main())
