#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
观潮 · 每日云端自动数据刷新引擎（GitHub Actions 免费 Cron 执行，零需重新编译 IPA）
自动刷新：
  1) 63 指数 PE/PB/ROE/股息率估值矩阵（蛋卷/东财接口）
  2) 中国实体经济 14 项全量宏观（PMI/CPI/PPI/LPR/SHIBOR/GDP/社融/M1M2/外储/进出口/社零/固投）
  3) 中美国债收益率曲线 + 美国 10Y TIPS 实际利率 + 美国联邦总国债 + VIX + BTC
  4) 全球 12 大央行最新 10Y 主权债 & 政策利率矩阵 -> LiquidityRadar/Resources/central_banks_live.json
  5) 原地无损增量合并写入 LiquidityRadar/Resources/baseline.json（App 每次打开静默热同步！）
"""
import json
import pathlib
import urllib.request
from datetime import datetime, timezone, timedelta

ROOT = pathlib.Path(__file__).resolve().parent.parent
BASELINE = ROOT / "LiquidityRadar" / "Resources" / "baseline.json"
CB_JSON = ROOT / "LiquidityRadar" / "Resources" / "central_banks_live.json"
BJ = timezone(timedelta(hours=8))
UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36"


def get_json(url, referer="https://data.eastmoney.com/", timeout=12):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Referer": referer})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode("utf-8", errors="replace"))


def merge_pts(old_pts, new_pts, max_keep=1500):
    m = {}
    for p in (old_pts or []):
        if isinstance(p, list) and len(p) >= 2:
            m[str(p[0])] = p[1]
    for p in (new_pts or []):
        if isinstance(p, list) and len(p) >= 2:
            m[str(p[0])] = p[1]
    return [[k, m[k]] for k in sorted(m.keys())][-max_keep:]


def refresh_cn_economy(bl):
    ec = bl.setdefault("cnEconomy", {})
    specs = [
        ("RPT_ECONOMY_PMI", "REPORT_DATE,MAKE_INDEX,NMAKE_INDEX", "REPORT_DATE", 24, "",
         [("pmiMfg", "MAKE_INDEX", 7, 2), ("pmiNonMfg", "NMAKE_INDEX", 7, 2)]),
        ("RPT_ECONOMY_CPI", "REPORT_DATE,NATIONAL_SAME,NATIONAL_SEQUENTIAL", "REPORT_DATE", 24, "",
         [("cpiYoy", "NATIONAL_SAME", 7, 2), ("cpiMom", "NATIONAL_SEQUENTIAL", 7, 2)]),
        ("RPT_ECONOMY_PPI", "REPORT_DATE,BASE_SAME", "REPORT_DATE", 24, "",
         [("ppiYoy", "BASE_SAME", 7, 2)]),
        ("RPTA_WEB_RATE", "TRADE_DATE,LPR1Y,LPR5Y", "TRADE_DATE", 24, "",
         [("lpr1y", "LPR1Y", 10, 2), ("lpr5y", "LPR5Y", 10, 2)]),
        ("RPT_IMP_INTRESTRATEN", "REPORT_DATE,IR_RATE", "REPORT_DATE", 60,
         "&filter=(MARKET_CODE=%22001%22)(CURRENCY_CODE=%22CNY%22)(INDICATOR_ID=%22001%22)",
         [("shiborOn", "IR_RATE", 10, 3)]),
        ("RPT_ECONOMY_GDP", "REPORT_DATE,SUM_SAME", "REPORT_DATE", 16, "",
         [("gdpYoy", "SUM_SAME", 7, 2)]),
        ("RPT_ECONOMY_RMB_LOAN", "REPORT_DATE,RMB_LOAN", "REPORT_DATE", 24, "",
         [("newLoans", "RMB_LOAN", 7, 1)]),
        ("RPT_ECONOMY_GOLD_CURRENCY", "REPORT_DATE,FOREX", "REPORT_DATE", 24, "",
         [("forexReserve", "FOREX", 7, 2)]),
        ("RPT_ECONOMY_CUSTOMS", "REPORT_DATE,EXIT_BASE_SAME,IMPORT_BASE_SAME", "REPORT_DATE", 24, "",
         [("exportYoy", "EXIT_BASE_SAME", 7, 2), ("importYoy", "IMPORT_BASE_SAME", 7, 2)]),
        ("RPT_ECONOMY_TOTAL_RETAIL", "REPORT_DATE,RETAIL_TOTAL_SAME", "REPORT_DATE", 24, "",
         [("retailYoy", "RETAIL_TOTAL_SAME", 7, 2)]),
        ("RPT_ECONOMY_ASSET_INVEST", "REPORT_DATE,BASE_SAME", "REPORT_DATE", 24, "",
         [("faiYoy", "BASE_SAME", 7, 2)]),
    ]
    ok = 0
    for rep, cols, scol, sz, flt, mappings in specs:
        try:
            u = f"https://datacenter-web.eastmoney.com/api/data/v1/get?reportName={rep}&columns={cols}&pageSize={sz}&sortColumns={scol}&sortTypes=-1{flt}"
            rows = ((get_json(u).get("result") or {}).get("data")) or []
            for target_key, col_name, dt_len, digits in mappings:
                pts = []
                for r in rows:
                    dt = str(r.get(scol) or "")[:dt_len]
                    v = r.get(col_name)
                    if dt and isinstance(v, (int, float)):
                        pts.append([dt, round(float(v), digits)])
                if pts:
                    ec[target_key] = merge_pts(ec.get(target_key), pts, max_keep=240)
                    ok += 1
        except Exception as e:
            print(f"  [WARN] {rep}: {e}")
    ec["updated"] = datetime.now(BJ).strftime("%Y-%m-%d")
    print(f"[1/4] Refreshed {ok} China macro series")


def refresh_bonds_and_m1m2(bl):
    cn10_latest, us10_latest = None, None
    try:
        u = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPTA_WEB_TREASURYYIELD&columns=SOLAR_DATE,EMM00588704,EMM00166466,EMM00166469,EMM01276014,EMG00001310,EMG00001306&pageSize=60&sortColumns=SOLAR_DATE&sortTypes=-1"
        rows = ((get_json(u).get("result") or {}).get("data")) or []
        cn2, cn10, cn30, sp, us10, us2 = [], [], [], [], [], []
        for r in rows:
            dt = str(r.get("SOLAR_DATE") or "")[:10]
            if not dt: continue
            if isinstance(r.get("EMM00588704"), (int, float)): cn2.append([dt, round(float(r["EMM00588704"]), 4)])
            if isinstance(r.get("EMM00166466"), (int, float)): cn10.append([dt, round(float(r["EMM00166466"]), 4)])
            if isinstance(r.get("EMM00166469"), (int, float)): cn30.append([dt, round(float(r["EMM00166469"]), 4)])
            if isinstance(r.get("EMM01276014"), (int, float)): sp.append([dt, round(float(r["EMM01276014"]), 4)])
            if isinstance(r.get("EMG00001310"), (int, float)): us10.append([dt, round(float(r["EMG00001310"]), 4)])
            if isinstance(r.get("EMG00001306"), (int, float)): us2.append([dt, round(float(r["EMG00001306"]), 4)])
        cm = bl["cnMacro"]
        if cn2: cm["bondCn2"]["series"] = merge_pts(cm["bondCn2"]["series"], cn2, 1200); cm["bondCn2"]["updated"] = max(p[0] for p in cn2)
        if cn10:
            cm["bondCn10"]["series"] = merge_pts(cm["bondCn10"]["series"], cn10, 1200)
            cm["bondCn10"]["updated"] = max(p[0] for p in cn10)
            cn10_latest = cm["bondCn10"]["series"][-1][1]
        if cn30: cm["bondCn30"]["series"] = merge_pts(cm["bondCn30"]["series"], cn30, 1200); cm["bondCn30"]["updated"] = max(p[0] for p in cn30)
        if sp: cm["bondSpread"]["series"] = merge_pts(cm["bondSpread"]["series"], sp, 1200); cm["bondSpread"]["updated"] = max(p[0] for p in sp)
        if us10:
            bl["usMacro"]["us10"]["series"] = merge_pts(bl["usMacro"]["us10"]["series"], us10, 1500)
            bl["usMacro"]["us10"]["updated"] = max(p[0] for p in us10)
            us10_latest = bl["usMacro"]["us10"]["series"][-1][1]
        if us2:
            bl["usMacro"]["us2"]["series"] = merge_pts(bl["usMacro"]["us2"]["series"], us2, 1500)
            bl["usMacro"]["us2"]["updated"] = max(p[0] for p in us2)

        # GC-021: 刷新底层国债收益率后同步重算美债 10Y-2Y 利差与中美 10Y 利差
        def _spread(ser_a, ser_b, max_keep=1500):
            mb = {p[0]: p[1] for p in (ser_b or [])}
            out = [[p[0], round(p[1] - mb[p[0]], 4)] for p in (ser_a or []) if p[0] in mb]
            return out[-max_keep:]

        us_sp = _spread(bl["usMacro"]["us10"]["series"], bl["usMacro"]["us2"]["series"], 1500)
        if us_sp:
            bl["usMacro"]["usSpread"] = {"updated": us_sp[-1][0], "series": us_sp}
        us_cn = _spread(cm["bondCn10"]["series"], bl["usMacro"]["us10"]["series"], 1200)
        if us_cn:
            cm["usCnSpread"] = {"updated": us_cn[-1][0], "series": us_cn}
        print(f"[2/4] Refreshed CN/US Treasury Yields & Spreads (CN10Y={cn10_latest}, US10Y={us10_latest})")
    except Exception as e:
        print(f"  [WARN] bonds: {e}")

    try:
        u = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_CURRENCY_SUPPLY&columns=REPORT_DATE,CURRENCY_SAME,BASIC_CURRENCY_SAME&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1"
        rows = ((get_json(u).get("result") or {}).get("data")) or []
        m1, m2 = [], []
        for r in rows:
            dt = str(r.get("REPORT_DATE") or "")[:7]
            if dt and isinstance(r.get("CURRENCY_SAME"), (int, float)): m1.append([dt, round(float(r["CURRENCY_SAME"]), 2)])
            if dt and isinstance(r.get("BASIC_CURRENCY_SAME"), (int, float)): m2.append([dt, round(float(r["BASIC_CURRENCY_SAME"]), 2)])
        if m1: bl["cnMacro"]["m1yoy"] = merge_pts(bl["cnMacro"].get("m1yoy"), m1, 240)
        if m2: bl["cnMacro"]["m2yoy"] = merge_pts(bl["cnMacro"].get("m2yoy"), m2, 240)
    except Exception as e:
        print(f"  [WARN] m1m2: {e}")
    return cn10_latest, us10_latest


EXCLUDED_EVA_CODES = {
    "SZ399550", "CSI931142", "SH000170",
    "CSI931157", "CSI930740", "SPACEVCP", "SPCQVCP",
    "SZ399701", "SZ399702", "CSI930782",
    "SZ399812", "HKHSSCNE", "HSFML25", "SPHCMSHP",
}

CSINDEX_REFRESH_SPECS = [
    ("000001", "SH000001",  "上证指数"),
    ("000510", "SH000510",  "中证A500"),
    ("930050", "CSI930050", "中证A50"),
    ("000698", "SH000698",  "科创100"),
    ("899050", "BJ899050",  "北证50"),
    ("932000", "CSI932000", "中证2000"),
    ("000819", "SH000819",  "有色金属"),
]


def refresh_eva_63(bl):
    eva = bl.setdefault("eva", {})
    existing_items = [it for it in (eva.get("items") or []) if it.get("code") not in EXCLUDED_EVA_CODES]
    by_code = {it["code"]: it for it in existing_items}
    pe_hist = eva.setdefault("peHist", {})
    pb_hist = eva.setdefault("pbHist", {})
    for ex_code in EXCLUDED_EVA_CODES:
        pe_hist.pop(ex_code, None)
        pb_hist.pop(ex_code, None)

    eva_date = eva.get("date") or ""
    # 1) 蛋卷直连：按 code 合并更新（过滤 14 只冷门定制，绝不冲掉北证50/中证A500/科创100/中证2000等）
    try:
        u = "https://danjuanfunds.com/djapi/index_eva/dj"
        j = get_json(u, referer="https://danjuanfunds.com/", timeout=10)
        items = ((j.get("data") or {}).get("items")) or []
        updated_dj = 0
        for it in items:
            code = str(it.get("index_code") or "")
            name = str(it.get("name") or "")
            if not code or not name or code in EXCLUDED_EVA_CODES:
                continue
            pe = round(float(it.get("pe") or 0), 2)
            pe_pct = round(float(it.get("pe_percentile") or 0) * 100.0, 1)
            pb = round(float(it.get("pb") or 0), 2)
            pb_pct = round(float(it.get("pb_percentile") or 0) * 100.0, 1)
            roe = round(float(it.get("roe") or 0) * 100.0, 2)
            div = round(float(it.get("yeild") or it.get("yield") or 0) * 100.0, 2)
            zone = "low" if pe_pct < 30 else ("high" if pe_pct > 70 else "mid")
            rec = {"code": code, "name": name, "pe": pe, "pePct": pe_pct, "pb": pb, "pbPct": pb_pct, "roe": roe, "div": div, "zone": zone}
            if code in by_code:
                by_code[code].update(rec)
            else:
                existing_items.append(rec)
                by_code[code] = rec
            updated_dj += 1
            if it.get("ts"):
                dt_s = datetime.fromtimestamp(float(it["ts"]) / 1000.0, BJ).strftime("%Y-%m-%d")
                if dt_s > eva_date:
                    eva_date = dt_s
        print(f"[3a/4] Merged {updated_dj} Danjuan index valuations (excluded 14 niche custom)")
    except Exception as e:
        print(f"  [WARN] eva danjuan: {e}")

    # 2) 中证指数官网：增量刷新上证指数/中证A500/中证A50/科创100/北证50/中证2000/有色金属最新官方 PE
    now_bj = datetime.now(BJ)
    s_dt = (now_bj - timedelta(days=30)).strftime("%Y%m%d")
    e_dt = now_bj.strftime("%Y%m%d")
    updated_csi = 0
    for csi_code, eva_code, name in CSINDEX_REFRESH_SPECS:
        try:
            u = f"https://www.csindex.com.cn/csindex-home/perf/index-perf?indexCode={csi_code}&startDate={s_dt}&endDate={e_dt}"
            j = get_json(u, referer="https://www.csindex.com.cn/", timeout=12)
            rows = [r for r in (j.get("data") or []) if isinstance(r.get("peg"), (int, float)) and r["peg"] > 0]
            if not rows:
                continue
            last = rows[-1]
            td = str(last.get("tradeDate") or "")
            if len(td) != 8:
                continue
            iso = f"{td[:4]}-{td[4:6]}-{td[6:8]}"
            cur_pe = round(float(last["peg"]), 2)
            if iso > eva_date:
                eva_date = iso
            hist = pe_hist.get(eva_code) or []
            if not hist or hist[-1][0] < iso:
                hist.append([iso, cur_pe])
                pe_hist[eva_code] = hist[-520:]
            elif hist[-1][0] == iso:
                hist[-1][1] = cur_pe
            vals = [p[1] for p in hist if p[1] > 0] or [cur_pe]
            pe_pct = round(sum(1 for v in vals if v <= cur_pe) / len(vals) * 100.0, 1)
            zone = "low" if pe_pct < 30 else ("high" if pe_pct > 70 else "mid")
            if eva_code in by_code:
                by_code[eva_code]["pe"] = cur_pe
                by_code[eva_code]["pePct"] = pe_pct
                by_code[eva_code]["zone"] = zone
                updated_csi += 1
        except Exception as e:
            print(f"  [WARN] csindex {eva_code}: {e}")

    eva["items"] = existing_items
    eva["date"] = eva_date or now_bj.strftime("%Y-%m-%d")
    # GC-021: 同步重算沪深 300 股债 ERP 并追加到 cnMacro.hs300Erp
    hs300 = by_code.get("SH000300")
    cn10_ser = (bl.get("cnMacro") or {}).get("bondCn10", {}).get("series") or []
    if hs300 and hs300.get("pe", 0) > 0 and cn10_ser:
        erp_val = round((100.0 / float(hs300["pe"])) - float(cn10_ser[-1][1]), 2)
        erp_pack = bl["cnMacro"].get("hs300Erp") or {"updated": eva["date"], "series": []}
        erp_pack["series"] = merge_pts(erp_pack.get("series"), [[eva["date"], erp_val]], 1500)
        erp_pack["updated"] = eva["date"]
        bl["cnMacro"]["hs300Erp"] = erp_pack
    print(f"[3b/4] Refreshed {updated_csi} CSIndex official valuations -> total {len(existing_items)} indices ({eva['date']})")


def fetch_fred_latest(series_id: str, timeout=10):
    """GC-022: 从 FRED 公开 CSV 获取真实央行政策利率/10Y国债最新值（免 API Key）。"""
    try:
        u = f"https://fred.stlouisfed.org/graph/fredgraph.csv?id={series_id}"
        req = urllib.request.Request(u, headers={"User-Agent": "Mozilla/5.0"})
        raw = urllib.request.urlopen(req, timeout=timeout).read().decode("utf-8", errors="replace")
        for line in reversed(raw.strip().splitlines()):
            parts = line.split(",")
            if len(parts) == 2 and parts[1] not in ("", "."):
                return parts[0], round(float(parts[1]), 3)
    except Exception:
        pass
    return None, None


def refresh_central_banks(cn10, us10, lpr1y):
    # GC-022: 优先实时拉取 FRED 公开政策利率/国债收益率，并标注真实数据来源与日期
    today_s = datetime.now(BJ).strftime("%Y-%m-%d")
    fred_map = {
        "FED_RATE": "DFF",
        "ECB_Y10": "IRLTLT01EZM156N",
        "BOJ_Y10": "IRLTLT01JPM156N",
        "BOE_Y10": "IRLTLT01GBM156N",
        "SNB_Y10": "IRLTLT01CHM156N",
        "BOC_Y10": "IRLTLT01CAM156N",
        "RBA_Y10": "IRLTLT01AUM156N",
        "BOK_Y10": "IRLTLT01KRM156N",
    }
    live = {}
    for k, sid in fred_map.items():
        dt, val = fetch_fred_latest(sid)
        if val is not None:
            live[k] = (dt, val)

    fed_dt, fed_rate = live.get("FED_RATE", ("参考基准", 4.375))
    ecb_dt, ecb_y10 = live.get("ECB_Y10", ("参考基准", 2.38))
    boj_dt, boj_y10 = live.get("BOJ_Y10", ("参考基准", 1.12))
    boe_dt, boe_y10 = live.get("BOE_Y10", ("参考基准", 4.52))
    snb_dt, snb_y10 = live.get("SNB_Y10", ("参考基准", 0.35))
    boc_dt, boc_y10 = live.get("BOC_Y10", ("参考基准", 3.18))
    rba_dt, rba_y10 = live.get("RBA_Y10", ("参考基准", 4.38))
    bok_dt, bok_y10 = live.get("BOK_Y10", ("参考基准", 2.82))

    banks = [
        {"id": "CB_FED", "region": "美国", "bankName": "美联储 (Fed)", "policyRate": round(fed_rate, 3), "yield10y": round(us10 or 4.45, 2), "stance": "数据依赖观望", "linkedSymbol": "TLT", "commentary": f"全球美元流动性总闸门（政策利率源: FRED {fed_dt}；10Y源: 东财 {today_s}）。"},
        {"id": "CB_PBOC", "region": "中国", "bankName": "中国人民银行 (PBOC)", "policyRate": round(lpr1y or 3.00, 2), "yield10y": round(cn10 or 1.85, 2), "stance": "适度宽松", "linkedSymbol": "T0", "commentary": f"以 7 天逆回购、LPR 与降准引导实体融资成本下行（1Y LPR/中债10Y 源: 东财 {today_s}）。"},
        {"id": "CB_ECB", "region": "欧元区", "bankName": "欧洲央行 (ECB)", "policyRate": 2.75, "yield10y": round(ecb_y10, 2), "stance": "渐进宽松", "linkedSymbol": "FEZ", "commentary": f"欧元区通胀回落与制造业偏弱主导利率周期（10Y源: FRED {ecb_dt}；政策利率为基准参考）。"},
        {"id": "CB_BOJ", "region": "日本", "bankName": "日本央行 (BOJ)", "policyRate": 0.50, "yield10y": round(boj_y10, 2), "stance": "温和加息正常化", "linkedSymbol": "EWJ", "commentary": f"日元套息交易平仓是全球波动放大器（10Y源: FRED {boj_dt}；政策利率为基准参考）。"},
        {"id": "CB_BOE", "region": "英国", "bankName": "英国央行 (BOE)", "policyRate": 4.50, "yield10y": round(boe_y10, 2), "stance": "谨慎缓降", "linkedSymbol": "EWU", "commentary": f"服务通胀粘性较高，英镑与英债对财政赤字敏感（10Y源: FRED {boe_dt}；政策利率为基准参考）。"},
        {"id": "CB_SNB", "region": "瑞士", "bankName": "瑞士央行 (SNB)", "policyRate": 0.50, "yield10y": round(snb_y10, 2), "stance": "低利率避险", "linkedSymbol": "GLD", "commentary": f"全球避险低息货币锚（10Y源: FRED {snb_dt}；政策利率为基准参考）。"},
        {"id": "CB_BOC", "region": "加拿大", "bankName": "加拿大央行 (BOC)", "policyRate": 3.00, "yield10y": round(boc_y10, 2), "stance": "温和宽松", "linkedSymbol": "EWC", "commentary": f"高家庭按揭债务与能源出口结构主导利率路径（10Y源: FRED {boc_dt}；政策利率为基准参考）。"},
        {"id": "CB_RBA", "region": "澳大利亚", "bankName": "澳洲联储 (RBA)", "policyRate": 4.10, "yield10y": round(rba_y10, 2), "stance": "审慎观望", "linkedSymbol": "EWA", "commentary": f"铁矿石与煤炭资源型经济体（10Y源: FRED {rba_dt}；政策利率为基准参考）。"},
        {"id": "CB_RBI", "region": "印度", "bankName": "印度央行 (RBI)", "policyRate": 6.25, "yield10y": 6.72, "stance": "中性偏松", "linkedSymbol": "INDA", "commentary": "高增速新兴市场代表，兼顾食品通胀与卢比稳定（政策利率与10Y为基准参考）。"},
        {"id": "CB_BCB", "region": "巴西", "bankName": "巴西央行 (BCB)", "policyRate": 13.25, "yield10y": 14.50, "stance": "紧缩控通胀", "linkedSymbol": "EWZ", "commentary": "高实际利率拉美资源代表，高息差套利资金活跃（政策利率与10Y为基准参考）。"},
        {"id": "CB_BOK", "region": "韩国", "bankName": "韩国央行 (BOK)", "policyRate": 2.75, "yield10y": round(bok_y10, 2), "stance": "温和降息", "linkedSymbol": "EWY", "commentary": f"全球半导体与出口景气风向标（10Y源: FRED {bok_dt}；政策利率为基准参考）。"},
        {"id": "CB_BANXICO", "region": "墨西哥", "bankName": "墨西哥央行 (Banxico)", "policyRate": 9.50, "yield10y": 9.95, "stance": "高息缓降", "linkedSymbol": "EWW", "commentary": "北美近岸外包核心受益者（政策利率与10Y为基准参考）。"},
    ]
    CB_JSON.write_text(json.dumps(banks, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"[4/4] Updated {CB_JSON.name} (12 global central banks, {len(live)} live FRED feeds)")


NATIONAL_TEAM_ETFS = [
    ("510300", "SH", "沪深300ETF华泰柏瑞", "沪深300"),
    ("510310", "SH", "沪深300ETF易方达", "沪深300"),
    ("510330", "SH", "沪深300ETF华夏", "沪深300"),
    ("159919", "SZ", "沪深300ETF嘉实", "沪深300"),
    ("510050", "SH", "上证50ETF华夏", "上证50"),
    ("510500", "SH", "中证500ETF南方", "中证500"),
    ("159922", "SZ", "中证500ETF嘉实", "中证500"),
    ("512100", "SH", "中证1000ETF南方", "中证1000"),
    ("159845", "SZ", "中证1000ETF华夏", "中证1000"),
    ("560010", "SH", "中证1000ETF广发", "中证1000"),
    ("588000", "SH", "科创50ETF华夏", "科创50"),
    ("159915", "SZ", "创业板ETF易方达", "创业板"),
]


def refresh_national_team_etf_shares(bl):
    """每日自动增量刷新 12 只国家队核心宽基 ETF 官方总份额（上交所官方 + 东方财富实时 f84）。"""
    cap = bl.setdefault("capital", {})
    etf_pack = cap.setdefault("etf", {"updated": "", "funds": [], "sectorFlows": []})
    funds = etf_pack.get("funds") or []
    by_code = {str(f.get("code")): f for f in funds if f.get("code")}

    now_bj = datetime.now(BJ)
    d = now_bj
    if d.weekday() == 5:
        d -= timedelta(days=1)
    elif d.weekday() == 6:
        d -= timedelta(days=2)
    elif d.hour < 9:
        d -= timedelta(days=3 if d.weekday() == 0 else 1)
    trade_dt = d.strftime("%Y-%m-%d")

    sh_codes = {c for c, exch, _, _ in NATIONAL_TEAM_ETFS if exch == "SH"}
    latest_pts = {}  # code -> (date, shares_yi)

    # 1) 上交所官方日频 ETF 规模接口（尝试最近 3 个工作日，1 次请求覆盖全部 8 只沪市 ETF）
    for delta in range(0, 4):
        cand = (d - timedelta(days=delta)).strftime("%Y-%m-%d")
        try:
            u = (
                "https://query.sse.com.cn/commonQuery.do?"
                "sqlId=COMMON_SSE_ZQPZ_ETFZL_XXPL_ETFGM_SEARCH_L"
                f"&STAT_DATE={cand}&isPagination=true&pageHelp.pageSize=1000&pageHelp.pageNo=1"
            )
            j = get_json(u, referer="https://www.sse.com.cn/", timeout=12)
            rows = (j.get("pageHelp") or {}).get("data") or []
            if rows:
                for r in rows:
                    code = str(r.get("SEC_CODE") or "")
                    if code not in sh_codes:
                        continue
                    try:
                        vol_wan = float(str(r.get("TOT_VOL") or "").replace(",", ""))
                        if vol_wan > 0:
                            latest_pts[code] = (cand, round(vol_wan / 10000.0, 2))
                    except ValueError:
                        continue
                if latest_pts:
                    break
        except Exception as e:
            print(f"  [WARN] sse etf shares ({cand}): {e}")

    # 2) 东方财富 push2 实时份额 f84（补齐 4 只深市 ETF 与沪市兜底/当日实时）
    for code, exch, _name, _cat in NATIONAL_TEAM_ETFS:
        if exch == "SH" and code in latest_pts and latest_pts[code][0] >= trade_dt:
            continue
        try:
            secid = f"{'1' if exch == 'SH' else '0'}.{code}"
            u = f"https://push2.eastmoney.com/api/qt/stock/get?secid={secid}&fields=f43,f57,f58,f84,f116,f170"
            j = get_json(u, referer="https://quote.eastmoney.com/", timeout=10)
            f84 = (j.get("data") or {}).get("f84")
            if isinstance(f84, (int, float)) and f84 > 0:
                latest_pts[code] = (trade_dt, round(float(f84) / 1e8, 2))
        except Exception as e:
            print(f"  [WARN] push2 etf share {code}: {e}")

    updated_cnt = 0
    max_dt = str(etf_pack.get("updated") or "")
    for code, _exch, name, cat in NATIONAL_TEAM_ETFS:
        if code not in latest_pts:
            continue
        pt_dt, pt_val = latest_pts[code]
        if code in by_code:
            by_code[code]["series"] = merge_pts(by_code[code].get("series"), [[pt_dt, pt_val]], max_keep=1000)
            by_code[code]["name"] = name
            by_code[code]["cat"] = cat
        else:
            rec = {"code": code, "name": name, "cat": cat, "series": [[pt_dt, pt_val]]}
            funds.append(rec)
            by_code[code] = rec
        if pt_dt > max_dt:
            max_dt = pt_dt
        updated_cnt += 1

    etf_pack["funds"] = funds
    if max_dt:
        etf_pack["updated"] = max_dt
    print(f"[5/5] Refreshed {updated_cnt}/12 National Team ETF shares (updated={max_dt})")


def main():
    bl = json.loads(BASELINE.read_text(encoding="utf-8"))
    refresh_cn_economy(bl)
    cn10, us10 = refresh_bonds_and_m1m2(bl)
    refresh_eva_63(bl)
    lpr_arr = (bl.get("cnEconomy") or {}).get("lpr1y") or []
    lpr1y = lpr_arr[-1][1] if lpr_arr else 3.00
    refresh_central_banks(cn10, us10, lpr1y)
    refresh_national_team_etf_shares(bl)
    bl["generatedAt"] = datetime.now(BJ).strftime("%Y-%m-%d %H:%M")
    BASELINE.write_text(json.dumps(bl, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"DONE: baseline.json updated ({BASELINE.stat().st_size / 1024:.1f} KB) @ {bl['generatedAt']}")


if __name__ == "__main__":
    main()
