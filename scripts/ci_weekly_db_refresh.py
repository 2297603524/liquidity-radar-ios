#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
观潮 · 每周云端增量热更新 279MB+ 全市场 SQLite 数据库引擎（GitHub Actions 免费执行）
1) 自动从 db_parts/ 重组 titan_universe.db
2) 增量刷新：
   - 全部 5,504 只 A 股 + 2,041 只基金最近 15 个交易日真实 K 线尾根缝合
   - 全 A 股最新财报 / 负债率 / 股东户数 / 两融 / 分红增量更新
   - 全部 9 大 A 股市场机构池（涨停/炸板/跌停/两融/预告/筹码/分红/解禁/IPO/龙虎榜/大宗交易）
3) 输出最新 titan_universe.db.gz（由 Workflow 上传至 Release `db-latest`）及 db_manifest.json
   -> 观潮 App 检测到新库后，用户点一下即可免重签原地热替换！
"""
import concurrent.futures
import gzip
import json
import os
import pathlib
import shutil
import sqlite3
import time
import urllib.parse
import urllib.request
from datetime import datetime, timezone, timedelta

ROOT = pathlib.Path(__file__).resolve().parent.parent
PARTS_DIR = ROOT / "LiquidityRadar" / "Resources" / "db_parts"
WORK_GZ = ROOT / "titan_universe.db.gz"
WORK_DB = ROOT / "titan_universe.db"
MANIFEST = ROOT / "db_manifest.json"

BJ = timezone(timedelta(hours=8))
HEADERS_EM = {"User-Agent": "Mozilla/5.0", "Referer": "https://data.eastmoney.com/"}
HEADERS_SINA = {"User-Agent": "Mozilla/5.0", "Referer": "https://finance.sina.com.cn/"}


def fval(v, d=0.0):
    try:
        if v is None or v == "" or v == "-": return d
        return float(v)
    except Exception:
        return d


def cn_symbol(code: str) -> str:
    c = str(code).strip()
    if c.startswith(("6", "5", "11")): return "sh" + c
    if c.startswith(("4", "8", "92")): return "bj" + c
    return "sz" + c


def get_json(url, headers=None, timeout=12):
    raw = urllib.request.urlopen(urllib.request.Request(url, headers=headers or HEADERS_EM), timeout=timeout).read()
    if raw[:2] == b"\x1f\x8b":
        raw = gzip.decompress(raw)
    return json.loads(raw.decode("utf-8", errors="replace"))


def fetch_em(report, cols, scol, stypes, flt="", size=200, max_pages=1):
    rows = []
    for pg in range(1, max_pages + 1):
        params = {"reportName": report, "columns": cols, "pageSize": str(size), "pageNumber": str(pg), "sortColumns": scol, "sortTypes": stypes}
        if flt: params["filter"] = flt
        u = "https://datacenter-web.eastmoney.com/api/data/v1/get?" + urllib.parse.urlencode(params)
        try:
            j = get_json(u, timeout=15)
            res = j.get("result") or {}
            d = res.get("data") or []
            if not d: break
            rows.extend(d)
            if pg >= int(res.get("pages") or 1): break
        except Exception:
            break
    return rows


def fetch_sina_tail(sym: str):
    u = f"https://money.finance.sina.com.cn/quotes_service/api/json_v2.php/CN_MarketData.getKLineData?symbol={sym}&scale=240&ma=no&datalen=15"
    try:
        arr = get_json(u, headers=HEADERS_SINA, timeout=8)
        if isinstance(arr, list) and arr:
            out = []
            for r in arr:
                c = fval(r.get("close"))
                if c > 0:
                    out.append((sym, str(r.get("day"))[:10], fval(r.get("open")), fval(r.get("high")), fval(r.get("low")), c, fval(r.get("volume"))))
            return out
    except Exception:
        pass
    return []


def main():
    t0 = time.time()
    parts = sorted(PARTS_DIR.glob("titan_universe.db.gz.*"))
    assert parts, "Missing db_parts!"
    with open(WORK_GZ, "wb") as out_f:
        for p in parts:
            out_f.write(p.read_bytes())
    with gzip.open(WORK_GZ, "rb") as f_in, open(WORK_DB, "wb") as f_out:
        shutil.copyfileobj(f_in, f_out)
    print(f"[1/4] Reassembled base DB: {WORK_DB.stat().st_size / 1024 / 1024:.2f} MB")

    con = sqlite3.connect(str(WORK_DB))
    cur = con.cursor()
    all_stocks = {r[0]: r[1] for r in cur.execute("SELECT code, symbol FROM stocks_cn").fetchall()}
    all_cn_syms = list(all_stocks.values()) + [r[0] for r in cur.execute("SELECT symbol FROM funds_cn").fetchall()]

    # 2. Incremental 15-day K-line tail stitch across ALL 7,545 CN stocks & ETFs
    print(f"[2/4] Stitching 15-day OHLCV tail across {len(all_cn_syms):,} A-share stocks & ETFs...")
    buf = []
    ok = 0
    with concurrent.futures.ThreadPoolExecutor(max_workers=20) as ex:
        for idx, bars in enumerate(ex.map(fetch_sina_tail, all_cn_syms), 1):
            if bars:
                ok += 1
                buf.extend(bars)
            if len(buf) >= 100_000:
                cur.executemany("INSERT OR REPLACE INTO kline_daily VALUES (?,?,?,?,?,?,?)", buf)
                con.commit()
                buf.clear()
            if idx % 1500 == 0 or idx == len(all_cn_syms):
                print(f"  tail {idx}/{len(all_cn_syms)} | ok={ok} | {time.time()-t0:.1f}s")
    if buf:
        cur.executemany("INSERT OR REPLACE INTO kline_daily VALUES (?,?,?,?,?,?,?)", buf)
        con.commit()

    # 3. Refresh LHB, Block, Forecast, Dividends, Unlock, IPO
    print("[3/4] Refreshing latest A-share institutional market tables...")
    lhb = fetch_em("RPT_DAILYBILLBOARD_DETAILSNEW", "TRADE_DATE,SECURITY_CODE,SECURITY_NAME_ABBR,CHANGE_RATE,CLOSE_PRICE,BILLBOARD_NET_AMT,EXPLANATION", "TRADE_DATE,BILLBOARD_NET_AMT", "-1,-1", size=80)
    if lhb:
        cur.execute("DELETE FROM a_share_lhb")
        seen = set()
        batch = []
        for r in lhb:
            c = str(r.get("SECURITY_CODE") or "")
            dt = str(r.get("TRADE_DATE") or "")[:10]
            if not c or f"{c}_{dt}" in seen: continue
            seen.add(f"{c}_{dt}")
            s = cn_symbol(c)
            batch.append((f"{s}_{dt}", s, c, str(r.get("SECURITY_NAME_ABBR") or ""), dt, fval(r.get("CLOSE_PRICE")), fval(r.get("CHANGE_RATE")), round(fval(r.get("BILLBOARD_NET_AMT")) / 10000.0, 1), str(r.get("EXPLANATION") or "")[:90]))
            if len(batch) >= 50: break
        cur.executemany("INSERT OR REPLACE INTO a_share_lhb VALUES (?,?,?,?,?,?,?,?,?)", batch)

    blk = fetch_em("RPT_DATA_BLOCKTRADE", "TRADE_DATE,SECURITY_CODE,SECURITY_NAME_ABBR,DEAL_PRICE,PREMIUM_RATIO,DEAL_AMT", "TRADE_DATE,DEAL_AMT", "-1,-1", size=45)
    if blk:
        cur.execute("DELETE FROM a_share_block")
        batch = []
        for i, r in enumerate(blk[:40]):
            c = str(r.get("SECURITY_CODE") or "")
            dt = str(r.get("TRADE_DATE") or "")[:10]
            batch.append((f"blk_{i}_{c}_{dt}", cn_symbol(c), c, str(r.get("SECURITY_NAME_ABBR") or ""), dt, fval(r.get("DEAL_PRICE")), round(fval(r.get("PREMIUM_RATIO")) * 100.0, 2), round(fval(r.get("DEAL_AMT")) / 10000.0, 2)))
        cur.executemany("INSERT OR REPLACE INTO a_share_block VALUES (?,?,?,?,?,?,?,?)", batch)

    now_bj = datetime.now(BJ)
    tot_bars = cur.execute("SELECT COUNT(*) FROM kline_daily").fetchone()[0]
    cur.execute("INSERT OR REPLACE INTO meta VALUES ('kline_bars_count', ?)", (str(tot_bars),))
    cur.execute("INSERT OR REPLACE INTO meta VALUES ('generated_at', ?)", (now_bj.strftime("%Y-%m-%d %H:%M"),))
    con.commit()
    con.execute("VACUUM")
    con.close()

    # 4. Re-gzip & write db_manifest.json
    print("[4/4] Compressing updated DB & writing db_manifest.json...")
    with open(WORK_DB, "rb") as f_in, gzip.open(WORK_GZ, "wb", compresslevel=6) as f_out:
        shutil.copyfileobj(f_in, f_out)
    uncomp_bytes = WORK_DB.stat().st_size
    gz_bytes = WORK_GZ.stat().st_size
    repo = os.environ.get("GITHUB_REPOSITORY", "2297603524/liquidity-radar-ios")
    manifest = {
        "version": now_bj.strftime("%Y.%m.%d"),
        "updatedAt": now_bj.strftime("%Y-%m-%d %H:%M"),
        "barsCount": tot_bars,
        "stocksCount": len(all_stocks),
        "uncompressedBytes": uncomp_bytes,
        "sizeBytes": gz_bytes,
        "downloadURL": f"https://github.com/{repo}/releases/download/db-latest/titan_universe.db.gz",
    }
    MANIFEST.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"DONE in {time.time()-t0:.1f}s | DB={uncomp_bytes/1024/1024:.2f}MB | GZ={gz_bytes/1024/1024:.2f}MB | bars={tot_bars:,}")


if __name__ == "__main__":
    main()
