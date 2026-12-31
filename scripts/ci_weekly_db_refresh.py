#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
观潮 · 每周云端增量热更新 全市场 SQLite 数据库引擎（GitHub Actions 免费执行）
1) 优先拉取上一版 db-latest 滚动底座（避免静态 db_parts/ 长期运行产生 K 线断层），校验表数后回退 db_parts/
2) 增量刷新：
   - 全部 5,504 只 A 股 + 2,041 只基金最近 20 个交易日真实 K 线尾根缝合，并同步回填 stocks_cn / funds_cn 最新价
   - 龙虎榜 / 大宗交易改用 按交易标识去重并保留历史
3) 输出最新 titan_universe.db.gz（由 Workflow 上传至 Release `db-latest`）及 db_manifest.json（YYYY.MM.DD.<run_number>）
"""
import concurrent.futures
import gzip
import hashlib
import math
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
    u = f"https://money.finance.sina.com.cn/quotes_service/api/json_v2.php/CN_MarketData.getKLineData?symbol={sym}&scale=240&ma=no&datalen=20"
    try:
        arr = get_json(u, headers=HEADERS_SINA, timeout=8)
        if isinstance(arr, list) and arr:
            out = []
            for r in arr:
                o = fval(r.get("open"))
                h = fval(r.get("high"))
                l = fval(r.get("low"))
                c = fval(r.get("close"))
                day = str(r.get("day"))[:10]
                volume = fval(r.get("volume"))
                try:
                    d = datetime.strptime(day, "%Y-%m-%d").date()
                except ValueError:
                    continue
                if d > datetime.now(BJ).date() or d.weekday() >= 5: continue
                if volume > 0 and l > 0 and l <= o <= h and l <= c <= h and all(map(math.isfinite, (o,h,l,c,volume))):
                    out.append((sym, day, o, h, l, c, volume))
            return sorted({bar[1]:bar for bar in out}.values(), key=lambda bar:bar[1])
    except Exception:
        pass
    return []


def prepare_base_db(repo: str):
    """GC-020: 优先拉取上一版 db-latest 滚动底座，若不存在或表数落后于 db_parts/ 则从 db_parts/ 重组。"""
    parts = sorted(PARTS_DIR.glob("titan_universe.db.gz.*"))
    assert parts, "Missing db_parts!"
    # 先从 db_parts/ 确认当前仓库随包表数基线
    with open(WORK_GZ, "wb") as out_f:
        for p in parts:
            out_f.write(p.read_bytes())
    with gzip.open(WORK_GZ, "rb") as f_in, open(WORK_DB, "wb") as f_out:
        shutil.copyfileobj(f_in, f_out)
    con_b = sqlite3.connect(str(WORK_DB))
    bundle_tables = con_b.execute("SELECT COUNT(*) FROM sqlite_master WHERE type='table'").fetchone()[0]
    bundle_gen = (con_b.execute("SELECT v FROM meta WHERE k='generated_at'").fetchone() or [""])[0]
    con_b.close()

    # 尝试下载上一版 db-latest，若表数>=随包且生成时间更新则以其作为滚动底座，防止 K 线断层
    prev_gz = ROOT / "prev_db_latest.db.gz"
    prev_db = ROOT / "prev_db_latest.db"
    try:
        url = f"https://github.com/{repo}/releases/download/db-latest/titan_universe.db.gz"
        req = urllib.request.Request(url, headers={"User-Agent": "GuanChao-CI"})
        with urllib.request.urlopen(req, timeout=60) as resp, open(prev_gz, "wb") as fout:
            shutil.copyfileobj(resp, fout)
        with gzip.open(prev_gz, "rb") as f_in, open(prev_db, "wb") as f_out:
            shutil.copyfileobj(f_in, f_out)
        con_p = sqlite3.connect(str(prev_db))
        prev_tables = con_p.execute("SELECT COUNT(*) FROM sqlite_master WHERE type='table'").fetchone()[0]
        prev_gen = (con_p.execute("SELECT v FROM meta WHERE k='generated_at'").fetchone() or [""])[0]
        con_p.close()
        if prev_tables >= bundle_tables and prev_gen > bundle_gen:
            shutil.move(str(prev_db), str(WORK_DB))
            print(f"[1/4] Loaded rolling db-latest base ({prev_tables} tables, gen={prev_gen})")
            return
    except Exception as ex:
        print(f"  [INFO] Rolling db-latest unavailable ({ex}), using db_parts/ base")
    finally:
        for tmp in (prev_gz, prev_db):
            if tmp.exists():
                tmp.unlink(missing_ok=True)
    print(f"[1/4] Reassembled db_parts/ base DB: {WORK_DB.stat().st_size / 1024 / 1024:.2f} MB ({bundle_tables} tables)")


def main():
    t0 = time.time()
    repo = os.environ.get("GITHUB_REPOSITORY", "2297603524/liquidity-radar-ios")
    prepare_base_db(repo)

    con = sqlite3.connect(str(WORK_DB))
    try:
        cur = con.cursor()
        all_stocks = {r[0]: r[1] for r in cur.execute("SELECT code, symbol FROM stocks_cn").fetchall()}
        all_funds = [r[0] for r in cur.execute("SELECT symbol FROM funds_cn").fetchall()]
        all_cn_syms = list(all_stocks.values()) + all_funds

        # 2. Incremental 20-day K-line tail stitch across ALL 7,545 CN stocks & ETFs + update latest prices
        print(f"[2/4] Stitching 20-day OHLCV tail across {len(all_cn_syms):,} A-share stocks & ETFs...")
        buf = []
        stock_px_updates = []
        fund_px_updates = []
        fund_set = set(all_funds)
        ok = 0
        prior = dict(cur.execute("SELECT symbol, max(dt) FROM kline_daily GROUP BY symbol"))
        advanced = 0
        with concurrent.futures.ThreadPoolExecutor(max_workers=20) as ex:
            for idx, bars in enumerate(ex.map(fetch_sina_tail, all_cn_syms), 1):
                if bars and bars[-1][1] >= prior.get(bars[-1][0],""):
                    if bars[-1][1] > prior.get(bars[-1][0],""): advanced += 1
                    ok += 1
                    buf.extend(bars)
                    last = bars[-1]
                    # A one-bar response contains today's open, not yesterday's close.
                    if len(bars) > 1:
                        prev_c = bars[-2][5]
                    else:
                        prior_row = cur.execute("""SELECT close FROM kline_daily
                            WHERE symbol=? AND dt<? AND low>0 AND low<=min(open,close)
                              AND high>=max(open,close) AND volume>=0 ORDER BY dt DESC LIMIT 1""",
                            (last[0], last[1])).fetchone()
                        if not prior_row:
                            continue
                        prev_c = prior_row[0]
                    pct = round((last[5] / prev_c - 1.0) * 100.0, 2) if prev_c > 0 else 0.0
                    if last[0] in fund_set:
                        fund_px_updates.append((last[5], pct, last[0]))
                    else:
                        stock_px_updates.append((last[5], pct, last[2], last[3], last[4], prev_c, last[0]))
                if len(buf) >= 100_000:
                    cur.executemany("INSERT OR REPLACE INTO kline_daily VALUES (?,?,?,?,?,?,?)", buf)
                    buf.clear()
                if idx % 1500 == 0 or idx == len(all_cn_syms):
                    print(f"  tail {idx}/{len(all_cn_syms)} | ok={ok} | {time.time()-t0:.1f}s")
        if buf:
            cur.executemany("INSERT OR REPLACE INTO kline_daily VALUES (?,?,?,?,?,?,?)", buf)
        if ok < len(all_cn_syms)*0.8 or advanced < len(all_cn_syms)*0.5:
            raise RuntimeError(f"Insufficient fresh coverage: {ok} valid, {advanced} advancing. Retaining published database.")
        if stock_px_updates:
            cur.executemany("UPDATE stocks_cn SET price=?, pct=?, open=?, high=?, low=?, prev_close=? WHERE symbol=?", stock_px_updates)
            cur.executemany("UPDATE a_share_quant_factors SET price=?, pct=? WHERE symbol=?", [(p, pc, sym) for p, pc, _, _, _, _, sym in stock_px_updates])
        if fund_px_updates:
            cur.executemany("UPDATE funds_cn SET price=?, pct=? WHERE symbol=?", fund_px_updates)
        con.commit()

        # 2.5 Refresh a_share_margin_top + a_share_cbonds conversion terms (strictly validated)
        mg_rows = fetch_em(
            "RPTA_WEB_RZRQ_GGMX",
            "SCODE,SECNAME,DATE,SPJ,ZDF,RZYE,RZJME,RQYL",
            "DATE,RZYE", "-1,-1", size=400, max_pages=2
        )
        if mg_rows:
            mg_batch = []
            seen_mg = set()
            for r in mg_rows:
                c = str(r.get("SCODE") or "").strip()
                dt = str(r.get("DATE") or "")[:10]
                if not c or not dt or c in seen_mg:
                    continue
                seen_mg.add(c)
                mg_batch.append((
                    c, cn_symbol(c), str(r.get("SECNAME") or ""), dt,
                    fval(r.get("SPJ")), fval(r.get("ZDF")),
                    round(fval(r.get("RZYE")) / 1e8, 2),
                    round(fval(r.get("RZJME")) / 1e4, 1),
                    round(fval(r.get("RQYL")) / 1e4, 1)
                ))
            if len(mg_batch) >= 50:
                prev_margin = cur.execute("SELECT MAX(trade_date) FROM a_share_margin_top").fetchone()[0] or ""
                fresh_margin = [row for row in mg_batch if row[3] >= prev_margin and row[0] in all_stocks]
                if len(fresh_margin) >= 50:
                    cur.execute("DELETE FROM a_share_margin_top")
                    cur.executemany("INSERT OR REPLACE INTO a_share_margin_top VALUES (?,?,?,?,?,?,?,?,?)", fresh_margin)

        cb_terms = fetch_em(
            "RPT_BOND_CB_LIST",
            "SECURITY_CODE,CONVERT_STOCK_CODE,SECURITY_SHORT_NAME,RATING,TRANSFER_PRICE,TRANSFER_VALUE,ACTUAL_ISSUE_SCALE,EXPIRE_DATE",
            "LISTING_DATE", "-1", size=500, max_pages=2
        )
        if cb_terms:
            px_map = {r[0]: float(r[1] or 0.0) for r in cur.execute("SELECT code, price FROM stocks_cn")}
            cb_existing = {r[0]: r for r in cur.execute("SELECT code, price FROM a_share_cbonds")}
            for r in cb_terms:
                code = str(r.get("SECURITY_CODE") or "").strip()
                if code not in cb_existing:
                    continue
                bpx = float(cb_existing[code][1] or 0.0)
                cpx = fval(r.get("TRANSFER_PRICE"))
                scode = str(r.get("CONVERT_STOCK_CODE") or "").strip()
                sname = str(r.get("SECURITY_SHORT_NAME") or "").strip()
                rating = str(r.get("RATING") or "--").strip()
                exp_dt = str(r.get("EXPIRE_DATE") or "")[:10]
                if cpx > 0.01 and bpx > 0:
                    spx = px_map.get(scode, 0.0)
                    cval = round((100.0 / cpx) * spx, 2) if spx > 0 else round(fval(r.get("TRANSFER_VALUE")), 2)
                    if cval > 0.01:
                        prem = round((bpx / cval - 1.0) * 100.0, 2)
                        dl = round(bpx + prem, 2)
                        cur.execute(
                            "UPDATE a_share_cbonds SET stock_code=?, stock_symbol=?, stock_name=?, rating=?, conv_price=?, conv_value=?, premium_pct=?, double_low=?, expire_date=? WHERE code=?",
                            (scode, cn_symbol(scode) if scode else "", sname, rating, round(cpx, 2), cval, prem, dl, exp_dt, code)
                        )
        con.commit()

        # 3. Keep earlier records. Match the keys of the bundled database.
        print("[3/4] Updating A-share institutional history...")
        lhb = fetch_em("RPT_DAILYBILLBOARD_DETAILSNEW", "TRADE_DATE,SECURITY_CODE,SECURITY_NAME_ABBR,CHANGE_RATE,CLOSE_PRICE,BILLBOARD_NET_AMT,EXPLANATION", "TRADE_DATE,BILLBOARD_NET_AMT", "-1,-1", size=120, max_pages=2)
        if lhb:
            batch = []
            for r in lhb:
                c = str(r.get("SECURITY_CODE") or "")
                dt = str(r.get("TRADE_DATE") or "")[:10]
                reason = str(r.get("EXPLANATION") or "")[:90]
                if c not in all_stocks or len(dt)!=10 or not reason:continue
                batch.append((f"{c}_{dt}_{reason[:10]}", all_stocks[c], c, str(r.get("SECURITY_NAME_ABBR") or ""), dt,
                    fval(r.get("CLOSE_PRICE")), fval(r.get("CHANGE_RATE")), round(fval(r.get("BILLBOARD_NET_AMT")) / 10000.0, 2), reason))
            cur.executemany("INSERT OR REPLACE INTO a_share_lhb VALUES (?,?,?,?,?,?,?,?,?)", batch)

        blk = fetch_em("RPT_DATA_BLOCKTRADE", "TRADE_DATE,SECURITY_CODE,SECURITY_NAME_ABBR,DEAL_PRICE,PREMIUM_RATIO,DEAL_AMT", "TRADE_DATE,DEAL_AMT", "-1,-1", size=120, max_pages=2)
        if blk:
            batch = []
            for r in blk:
                c = str(r.get("SECURITY_CODE") or "")
                dt = str(r.get("TRADE_DATE") or "")[:10]
                amount = round(fval(r.get("DEAL_AMT")) / 10000.0, 2)
                price = fval(r.get("DEAL_PRICE"))
                if c not in all_stocks or len(dt)!=10 or amount<=0 or price<=0:continue
                batch.append((f"{c}_{dt}_{amount}", all_stocks[c], c, str(r.get("SECURITY_NAME_ABBR") or ""), dt,
                              price, round(fval(r.get("PREMIUM_RATIO")) * 100.0, 2), amount))
            cur.executemany("INSERT OR REPLACE INTO a_share_block VALUES (?,?,?,?,?,?,?,?)", batch)
        for key,table in (("lhb_count","a_share_lhb"),("block_count","a_share_block"),("kline_bars","kline_daily")):
            cur.execute(f"INSERT OR REPLACE INTO meta SELECT ?, CAST(COUNT(*) AS TEXT) FROM {table}",(key,))

        now_bj = datetime.now(BJ)
        tot_bars = cur.execute("SELECT COUNT(*) FROM kline_daily").fetchone()[0]
        cur.execute("INSERT OR REPLACE INTO meta VALUES ('kline_bars_count', ?)", (str(tot_bars),))
        cur.execute("INSERT OR REPLACE INTO meta VALUES ('generated_at', ?)", (now_bj.strftime("%Y-%m-%d %H:%M"),))
        con.commit()
        con.execute("VACUUM")
        if con.execute("PRAGMA quick_check").fetchall()!=[("ok",)]:
            raise RuntimeError("DB integrity failed")
    finally:
        con.close()

    # 4. Re-gzip & write db_manifest.json with monotonically increasing YYYY.MM.DD.<run_number>
    print("[4/4] Compressing updated DB & writing db_manifest.json...")
    with open(WORK_DB, "rb") as f_in, gzip.open(WORK_GZ, "wb", compresslevel=6) as f_out:
        shutil.copyfileobj(f_in, f_out)
    uncomp_bytes = WORK_DB.stat().st_size
    gz_bytes = WORK_GZ.stat().st_size
    run_num = os.environ.get("GITHUB_RUN_NUMBER", "1")
    checksum = hashlib.sha256()
    with WORK_GZ.open("rb") as f:
        for piece in iter(lambda:f.read(1024*1024),b""):checksum.update(piece)
    manifest = {
        "sha256": checksum.hexdigest(),
        "version": f"{now_bj.strftime('%Y.%m.%d')}.{run_num}",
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
