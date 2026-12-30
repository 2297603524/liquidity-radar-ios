"""Assemble the tested DB snapshot for release and generate a versioned manifest."""
from pathlib import Path
from contextlib import closing
from datetime import datetime
import gzip
import hashlib
import json
import re
import shutil
import sqlite3
import sys


def digest(handle):
    hasher = hashlib.sha256()
    for piece in iter(lambda: handle.read(1024 * 1024), b""):
        hasher.update(piece)
    return hasher.hexdigest()


def prepare(resources, output, version):
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise ValueError("Unexpected version")
    gz = output / "titan_universe.db.gz"
    db = resources / "titan_universe.db"
    parts = sorted((resources / "db_parts").glob(gz.name + ".*"))
    if not parts:
        raise ValueError("Missing database")
    with gz.open("wb") as dest:
        for index, src in enumerate(parts):
            if src.name != f"{gz.name}.{index:02d}" or not src.stat().st_size:
                raise ValueError("Non-contiguous database parts")
            with src.open("rb") as source:
                shutil.copyfileobj(source, dest, 1024 * 1024)
    with gzip.open(gz, "rb") as stream, db.open("rb") as bundle:
        if digest(stream) != digest(bundle):
            raise ValueError("Package mismatch")
    with closing(sqlite3.connect(db.resolve().as_uri() + "?mode=ro", uri=True)) as con:
        def scalar(sql):
            return con.execute(sql).fetchone()[0]
        if scalar("PRAGMA quick_check") != "ok":
            raise ValueError("Database integrity check failed")
        generated = scalar("SELECT v FROM meta WHERE k='generated_at'")
        day = datetime.strptime(generated, "%Y-%m-%d %H:%M")
        with gz.open("rb") as stream:
            checksum = digest(stream)
        manifest = dict(version=day.strftime("%Y.%m.%d.0"), updatedAt=generated,
            barsCount=scalar("SELECT COUNT(*) FROM kline_daily"), stocksCount=scalar("SELECT COUNT(*) FROM stocks_cn"),
            filingsCount=scalar("SELECT COUNT(*) FROM a_share_filing_history"),
            uncompressedBytes=db.stat().st_size, sizeBytes=gz.stat().st_size, sha256=checksum,
            downloadURL=f"https://github.com/2297603524/liquidity-radar-ios/releases/download/v{version}/{gz.name}")
    if manifest["filingsCount"] < 100000 or manifest["barsCount"] < 5400000:
        raise ValueError("Unexpected loss of research data")
    target = output / "db_manifest.json"
    prior = json.loads(target.read_bytes()) if target.exists() else {}
    if prior.get("updatedAt", "") < generated:
        target.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("Verified offline database", manifest)


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    prepare(root / "LiquidityRadar" / "Resources", root, sys.argv[1])
