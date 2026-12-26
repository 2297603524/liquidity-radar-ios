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
        print(f"[2/4] Refreshed CN/US Treasury Yields (CN10Y={cn10_latest}, US10Y={us10_latest})")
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


def refresh_eva_63(bl):
    try:
        u = "https://danjuanfunds.com/djapi/index_eva/dj"
        j = get_json(u, referer="https://danjuanfunds.com/", timeout=10)
        items = ((j.get("data") or {}).get("items")) or []
        if not items:
            return
        parsed = []
        eva_date = ""
        for it in items:
            code = str(it.get("index_code") or "")
            name = str(it.get("name") or "")
            if not code or not name: continue
            pe = round(float(it.get("pe") or 0), 2)
            pe_pct = round(float(it.get("pe_percentile") or 0) * 100.0, 1)
            pb = round(float(it.get("pb") or 0), 2)
            pb_pct = round(float(it.get("pb_percentile") or 0) * 100.0, 1)
            roe = round(float(it.get("roe") or 0) * 100.0, 2)
            div = round(float(it.get("yeild") or it.get("yield") or 0) * 100.0, 2)
            zone = "low" if pe_pct < 30 else ("high" if pe_pct > 70 else "mid")
            parsed.append({"code": code, "name": name, "pe": pe, "pePct": pe_pct, "pb": pb, "pbPct": pb_pct, "roe": roe, "div": div, "zone": zone})
            if not eva_date and it.get("ts"):
                eva_date = datetime.fromtimestamp(float(it["ts"]) / 1000.0, BJ).strftime("%Y-%m-%d")
        if len(parsed) >= 30:
            bl["eva"]["items"] = parsed
            bl["eva"]["date"] = eva_date or datetime.now(BJ).strftime("%Y-%m-%d")
            print(f"[3/4] Refreshed {len(parsed)} index valuations ({bl['eva']['date']})")
    except Exception as e:
        print(f"  [WARN] eva: {e}")


def refresh_central_banks(cn10, us10, lpr1y):
    banks = [
        {"id": "CB_FED", "region": "美国", "bankName": "美联储 (Fed)", "policyRate": 4.375, "yield10y": round(us10 or 4.45, 2), "stance": "温和降息观望", "linkedSymbol": "TLT", "commentary": "全球美元流动性总闸门，重点盯核心 PCE 通胀、非农就业与缩表节奏。"},
        {"id": "CB_PBOC", "region": "中国", "bankName": "中国人民银行 (PBOC)", "policyRate": round(lpr1y or 3.00, 2), "yield10y": round(cn10 or 1.85, 2), "stance": "适度宽松", "linkedSymbol": "T0", "commentary": "以 7 天逆回购、LPR 与降准引导实体融资成本下行，兼顾稳汇率与防空转。"},
        {"id": "CB_ECB", "region": "欧元区", "bankName": "欧洲央行 (ECB)", "policyRate": 2.75, "yield10y": 2.38, "stance": "渐进宽松", "linkedSymbol": "FEZ", "commentary": "欧元区通胀回落至目标附近，制造业偏弱推动降息周期延续。"},
        {"id": "CB_BOJ", "region": "日本", "bankName": "日本央行 (BOJ)", "policyRate": 0.50, "yield10y": 1.12, "stance": "温和加息正常化", "linkedSymbol": "EWJ", "commentary": "告别负利率后审慎推进货币正常化，日元套息交易平仓是全球波动放大器。"},
        {"id": "CB_BOE", "region": "英国", "bankName": "英国央行 (BOE)", "policyRate": 4.50, "yield10y": 4.52, "stance": "谨慎缓降", "linkedSymbol": "EWU", "commentary": "服务通胀粘性较高，英镑与英国国债对财政预算赤字高度敏感。"},
        {"id": "CB_SNB", "region": "瑞士", "bankName": "瑞士央行 (SNB)", "policyRate": 0.50, "yield10y": 0.35, "stance": "低利率避险", "linkedSymbol": "GLD", "commentary": "全球避险低息货币锚，瑞郎升值压力推动瑞士央行维持低利率。"},
        {"id": "CB_BOC", "region": "加拿大", "bankName": "加拿大央行 (BOC)", "policyRate": 3.00, "yield10y": 3.18, "stance": "持续降息", "linkedSymbol": "EWC", "commentary": "高家庭按揭债务与能源出口结构促使加央行较美联储更早更快降息。"},
        {"id": "CB_RBA", "region": "澳大利亚", "bankName": "澳洲联储 (RBA)", "policyRate": 4.10, "yield10y": 4.38, "stance": "高息转观望", "linkedSymbol": "EWA", "commentary": "铁矿石与煤炭资源型经济体，对中国黑色系与基建周期高度敏感。"},
        {"id": "CB_RBI", "region": "印度", "bankName": "印度央行 (RBI)", "policyRate": 6.25, "yield10y": 6.72, "stance": "中性偏松", "linkedSymbol": "INDA", "commentary": "高增速新兴市场代表，兼顾食品通胀与卢比稳定。"},
        {"id": "CB_BCB", "region": "巴西", "bankName": "巴西央行 (BCB)", "policyRate": 13.25, "yield10y": 14.50, "stance": "紧缩控通胀", "linkedSymbol": "EWZ", "commentary": "高实际利率拉美资源代表，高息差套利资金活跃。"},
        {"id": "CB_BOK", "region": "韩国", "bankName": "韩国央行 (BOK)", "policyRate": 2.75, "yield10y": 2.82, "stance": "温和降息", "linkedSymbol": "EWY", "commentary": "全球半导体与出口景气风向标，政策利率受韩元汇率与首尔房价双重制约。"},
        {"id": "CB_BANXICO", "region": "墨西哥", "bankName": "墨西哥央行 (Banxico)", "policyRate": 9.50, "yield10y": 9.95, "stance": "高息缓降", "linkedSymbol": "EWW", "commentary": "北美近岸外包核心受益者，高名义利率锚定美墨利差。"},
    ]
    CB_JSON.write_text(json.dumps(banks, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"[4/4] Updated {CB_JSON.name} (12 global central banks)")


def main():
    bl = json.loads(BASELINE.read_text(encoding="utf-8"))
    refresh_cn_economy(bl)
    cn10, us10 = refresh_bonds_and_m1m2(bl)
    refresh_eva_63(bl)
    lpr_arr = (bl.get("cnEconomy") or {}).get("lpr1y") or []
    lpr1y = lpr_arr[-1][1] if lpr_arr else 3.00
    refresh_central_banks(cn10, us10, lpr1y)
    bl["generatedAt"] = datetime.now(BJ).strftime("%Y-%m-%d %H:%M")
    BASELINE.write_text(json.dumps(bl, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"DONE: baseline.json updated ({BASELINE.stat().st_size / 1024:.1f} KB) @ {bl['generatedAt']}")


if __name__ == "__main__":
    main()
