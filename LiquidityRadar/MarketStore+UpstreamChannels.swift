import Foundation

// MARK: - MarketStore 18 路实时直连与云端基线同步通道

extension MarketStore {

    nonisolated func fetchMargin() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPTA_RZRQ_LSHJ&columns=DIM_DATE,RZYE,RZJME,RZYEZB&pageSize=60&sortColumns=DIM_DATE&sortTypes=-1"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await fastSession.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]], !rows.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            var fin: [TimePoint] = [], net: [TimePoint] = [], rat: [TimePoint] = []
            for r in rows {
                guard let ds = (r["DIM_DATE"] as? String)?.prefix(10) else { continue }
                let d = String(ds)
                if let v = Self.numVal(r["RZYE"]) { fin.append(TimePoint(dateStr: d, value: ((v / 1e8) * 100).rounded() / 100)) }
                if let v = Self.numVal(r["RZJME"]) { net.append(TimePoint(dateStr: d, value: ((v / 1e8) * 100).rounded() / 100)) }
                if let v = Self.numVal(r["RZYEZB"]) { rat.append(TimePoint(dateStr: d, value: (v * 100).rounded() / 100)) }
            }
            let latest = fin.map(\.dateStr).max() ?? ""
            return (ChannelStatus(id: "01_margin", name: "A 股两融余额", ok: true, updated: latest, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "东财数据中心直连"), { [self] s in
                s.capital.margin.financing = self.merge(s.capital.margin.financing, fin, maxKeep: 1500)
                s.capital.margin.net = self.merge(s.capital.margin.net, net, maxKeep: 1500)
                s.capital.margin.ratio = self.merge(s.capital.margin.ratio, rat, maxKeep: 1500)
                if !latest.isEmpty { s.capital.margin.updated = latest }
            })
        } catch {
            return (ChannelStatus(id: "01_margin", name: "A 股两融余额", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    nonisolated func fetchSouthbound() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let base = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_MUTUAL_DEAL_HISTORY&columns=TRADE_DATE,NET_DEAL_AMT&pageSize=60&sortColumns=TRADE_DATE&sortTypes=-1&filter="
        do {
            guard let u1 = URL(string: base + "(MUTUAL_TYPE=%22002%22)"),
                  let u2 = URL(string: base + "(MUTUAL_TYPE=%22004%22)") else { throw URLError(.badURL) }
            async let b1 = fastSession.data(from: u1)
            async let b2 = fastSession.data(from: u2)
            let (d1, _) = try await b1; let (d2, _) = try await b2
            var agg: [String: Double] = [:]
            for bytes in [d1, d2] {
                if let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                   let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] {
                    for r in rows {
                        if let ds = (r["TRADE_DATE"] as? String)?.prefix(10), let v = r["NET_DEAL_AMT"] as? Double {
                            agg[String(ds), default: 0.0] += v / 100.0
                        }
                    }
                }
            }
            let pts = agg.keys.sorted().compactMap { k in agg[k].map { TimePoint(dateStr: k, value: ($0 * 100).rounded() / 100) } }
            guard let lastPt = pts.last else { throw URLError(.cannotParseResponse) }
            let sum20 = (pts.suffix(20).map(\.value).reduce(0, +) * 100).rounded() / 100
            return (ChannelStatus(id: "02_sb", name: "港股通南向资金", ok: true, updated: lastPt.dateStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "沪深港股通直连"), { s in
                s.capital.southbound = SouthboundPack(date: lastPt.dateStr, netYi: lastPt.value, sum20Yi: sum20, series: pts)
            })
        } catch {
            return (ChannelStatus(id: "02_sb", name: "港股通南向资金", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    nonisolated static func sanitizeAndMergeEva(_ target: inout EvaPack, fallback: EvaPack?) {
        let excluded = ValuationDCAEngine.excludedCodes
        target.items.removeAll { excluded.contains($0.code) }
        for code in excluded {
            target.peHist.removeValue(forKey: code)
            target.pbHist.removeValue(forKey: code)
        }
        guard let fb = fallback else { return }
        var existing = Set(target.items.map(\.code))
        for it in fb.items where !excluded.contains(it.code) && !existing.contains(it.code) {
            target.items.append(it)
            existing.insert(it.code)
        }
        for (k, v) in fb.peHist where !excluded.contains(k) {
            if (target.peHist[k]?.count ?? 0) < v.count {
                target.peHist[k] = v
            }
        }
        for (k, v) in fb.pbHist where !excluded.contains(k) {
            if (target.pbHist[k]?.count ?? 0) < v.count {
                target.pbHist[k] = v
            }
        }
    }

    nonisolated func fetchCSIndexLatestPE(csiCode: String, evaCode: String) async -> (evaCode: String, date: String, pe: Double)? {
        let endStr = FastDateFmt.ymdCompactShanghai(Date())
        let startStr = FastDateFmt.ymdCompactShanghai(Date().addingTimeInterval(-35 * 86400))
        guard let url = URL(string: "https://www.csindex.com.cn/csindex-home/perf/index-perf?indexCode=\(csiCode)&startDate=\(startStr)&endDate=\(endStr)") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.setValue("https://www.csindex.com.cn/", forHTTPHeaderField: "Referer")
        req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        guard let (bytes, _) = try? await fastSession.data(for: req),
              let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let rows = root["data"] as? [[String: Any]] else {
            return nil
        }
        for row in rows.reversed() {
            if let td = row["tradeDate"] as? String, td.count == 8,
               let peg = row["peg"] as? Double, peg > 0 {
                let y = td.prefix(4)
                let m = td.dropFirst(4).prefix(2)
                let d = td.suffix(2)
                return (evaCode, "\(y)-\(m)-\(d)", (peg * 100).rounded() / 100)
            }
        }
        return nil
    }

    nonisolated func fetchEva() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        do {
            guard let url = URL(string: "https://danjuanfunds.com/djapi/index_eva/dj") else { throw URLError(.badURL) }
            let (bytes, _) = try await fastSession.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let rawItems = (root["data"] as? [String: Any])?["items"] as? [[String: Any]], !rawItems.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            let excluded = ValuationDCAEngine.excludedCodes
            var items: [EvaItem] = []
            var maxDate = ""
            for it in rawItems {
                guard let code = it["index_code"] as? String, let name = it["name"] as? String else { continue }
                if excluded.contains(code) { continue }
                let pe = (it["pe"] as? Double) ?? 0
                let pb = (it["pb"] as? Double) ?? 0
                let pePct = ((it["pe_percentile"] as? Double) ?? 0) * 100
                let pbPct = ((it["pb_percentile"] as? Double) ?? 0) * 100
                let roe = ((it["roe"] as? Double) ?? 0) * 100
                let div = ((it["yeild"] as? Double) ?? 0) * 100
                let zone = (it["eva_type"] as? String) ?? (pePct < 30 ? "low" : (pePct > 70 ? "high" : "mid"))
                guard let dt = it["ts"] as? Double, dt.isFinite, dt > 0 else { continue }
                let observed = Date(timeIntervalSince1970: dt > 10_000_000_000 ? dt / 1000 : dt)
                guard observed.timeIntervalSinceNow <= 120 else { continue }
                let day = FastDateFmt.ymdShanghai(observed)
                maxDate = max(maxDate, day)
                items.append(EvaItem(code: code, name: name, pe: pe, pePct: pePct, pb: pb, pbPct: pbPct, roe: roe, div: div, peAsOf: day, zone: zone))
            }

            // 并行从中证指数官网刷新 7 只核心宽基/行业指数最新官方 PE（上证/中证A500/中证A50/科创100/北证50/中证2000/有色）
            let csiSpecs: [(String, String)] = [
                ("000001", "SH000001"),
                ("000510", "SH000510"),
                ("930050", "CSI930050"),
                ("000698", "SH000698"),
                ("899050", "BJ899050"),
                ("932000", "CSI932000"),
                ("000819", "SH000819")
            ]
            let csiUpdates: [(evaCode: String, date: String, pe: Double)] = await withTaskGroup(of: (evaCode: String, date: String, pe: Double)?.self) { group in
                for spec in csiSpecs {
                    group.addTask { [self] in
                        await self.fetchCSIndexLatestPE(csiCode: spec.0, evaCode: spec.1)
                    }
                }
                var out: [(evaCode: String, date: String, pe: Double)] = []
                for await res in group {
                    if let r = res { out.append(r) }
                }
                return out
            }
            let asOf = FastDateFmt.ymdShanghai()
            for u in csiUpdates where u.date > maxDate && u.date <= asOf { maxDate = u.date }
            guard !maxDate.isEmpty else { throw URLError(.cannotParseResponse) }

            let noteTxt = csiUpdates.isEmpty ? "蛋卷直连+内置扩展" : "蛋卷+中证官网(\(csiUpdates.count)只)"
            return (ChannelStatus(id: "03_eva", name: "核心指数实时估值", ok: true, updated: maxDate, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: noteTxt), { s in
                // 1) 按 code 合并蛋卷更新，绝不覆盖冲掉北证50/中证A500/中证A50/科创100/中证2000/国证2000/上证指数等扩展宽基
                var idxMap: [String: Int] = [:]
                s.eva.items.removeAll { excluded.contains($0.code) }
                for (i, it) in s.eva.items.enumerated() { idxMap[it.code] = i }
                for it in items {
                    if let idx = idxMap[it.code] {
                        let previous = s.eva.items[idx].peAsOf ?? s.eva.peHist[it.code]?.last?.dateStr ?? ""
                        if (it.peAsOf ?? "") >= previous { s.eva.items[idx] = it }
                    } else {
                        idxMap[it.code] = s.eva.items.count
                        s.eva.items.append(it)
                    }
                }
                // 2) 应用中证官网实时 PE 并更新历史分位与曲线尾点
                for u in csiUpdates where u.date <= asOf {
                    if let idx = idxMap[u.evaCode], (s.eva.items[idx].peAsOf ?? "") > u.date { continue }
                    guard (s.eva.peHist[u.evaCode]?.last?.dateStr ?? "") <= u.date else { continue }
                    var hist = s.eva.peHist[u.evaCode] ?? []
                    if let last = hist.last {
                        if last.dateStr < u.date {
                            hist.append(TimePoint(dateStr: u.date, value: u.pe))
                            if hist.count > 520 { hist = Array(hist.suffix(520)) }
                        } else if last.dateStr == u.date {
                            hist[hist.count - 1] = TimePoint(dateStr: u.date, value: u.pe)
                        }
                    } else {
                        hist = [TimePoint(dateStr: u.date, value: u.pe)]
                    }
                    s.eva.peHist[u.evaCode] = hist
                    let vals = hist.map(\.value).filter { $0 > 0 }
                    let pct = vals.isEmpty ? 50.0 : ((Double(vals.filter { $0 <= u.pe }.count) / Double(vals.count)) * 1000.0).rounded() / 10.0
                    let zone = pct < 30 ? "low" : (pct > 70 ? "high" : "mid")
                    if let idx = idxMap[u.evaCode] {
                        s.eva.items[idx].peAsOf = u.date
                        s.eva.items[idx].pe = u.pe
                        s.eva.items[idx].pePct = pct
                        s.eva.items[idx].zone = zone
                    }
                }
                if maxDate > s.eva.date { s.eva.date = maxDate }
            })
        } catch {
            return (ChannelStatus(id: "03_eva", name: "核心指数实时估值", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    nonisolated func fetchSinaFuture(sort: String, name: String, symbol: String, key: String) async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://stock2.finance.sina.com.cn/futures/api/jsonp.php/var%20x=/GlobalFuturesService.getGlobalFuturesDailyKLine?symbol=\(symbol)"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            var req = URLRequest(url: url); req.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
            let (bytes, _) = try await fastSession.data(for: req)
            guard let txt = String(data: bytes, encoding: .utf8),
                  let start = txt.firstIndex(of: "["), let end = txt.lastIndex(of: "]"),
                  let jsonData = String(txt[start...end]).data(using: .utf8),
                  let arr = try JSONSerialization.jsonObject(with: jsonData) as? [[String: Any]] else {
                throw URLError(.cannotParseResponse)
            }
            var pts: [TimePoint] = []
            var bars: [OHLCVBar] = []
            for row in arr.suffix(200) {
                guard let ds = row["date"] as? String,
                      let cStr = row["close"] as? String, var v = Double(cStr), v > 0 else { continue }
                var o = Double("\(row["open"] ?? "")") ?? v
                var h = Double("\(row["high"] ?? "")") ?? v
                var l = Double("\(row["low"] ?? "")") ?? v
                let vol = Double("\(row["volume"] ?? "0")") ?? 0
                if key == "copper" {
                    let mult = v < 20 ? 2204.62 : (v < 1500 ? 22.0462 : 1.0)
                    v *= mult; o *= mult; h *= mult; l *= mult
                }
                let dt = String(ds.prefix(10))
                pts.append(TimePoint(dateStr: dt, value: (v * 100).rounded() / 100))
                bars.append(OHLCVBar(dateStr: dt, open: (o * 100).rounded() / 100, high: (h * 100).rounded() / 100, low: (l * 100).rounded() / 100, close: (v * 100).rounded() / 100, volume: vol))
            }
            guard let last = pts.last else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: sort, name: name, ok: true, updated: last.dateStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "新浪全球期货+OHLCV"), { [self] s in
                switch key {
                case "gold":   s.markets.gold.series = self.merge(s.markets.gold.series, pts, maxKeep: 1500); s.markets.gold.updated = s.markets.gold.series.last?.dateStr ?? ""
                case "silver": s.markets.silver.series = self.merge(s.markets.silver.series, pts, maxKeep: 1000); s.markets.silver.updated = s.markets.silver.series.last?.dateStr ?? ""
                case "oil":    s.markets.oil.series = self.merge(s.markets.oil.series, pts, maxKeep: 1000); s.markets.oil.updated = s.markets.oil.series.last?.dateStr ?? ""
                case "copper": s.markets.copper.series = self.merge(s.markets.copper.series, pts, maxKeep: 1500); s.markets.copper.updated = s.markets.copper.series.last?.dateStr ?? ""
                default:
                    if s.markets.extraSeries == nil { s.markets.extraSeries = [:] }
                    let oldPts = s.markets.extraSeries?[key]?.series ?? []
                    s.markets.extraSeries?[key] = SeriesPack(updated: last.dateStr, series: self.merge(oldPts, pts, maxKeep: 1000))
                }
                if !bars.isEmpty {
                    var oldBars = s.ohlcv?[key] ?? []
                    var map = Dictionary(oldBars.map { ($0.dateStr, $0) }, uniquingKeysWith: { _, new in new })
                    for b in bars { map[b.dateStr] = b }
                    oldBars = map.keys.sorted().compactMap { map[$0] }
                    if s.ohlcv == nil { s.ohlcv = [:] }
                    s.ohlcv?[key] = Array(oldBars.suffix(550))
                }
            })
        } catch {
            return (ChannelStatus(id: sort, name: name, ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    nonisolated func fetchSinaFx(sort: String, name: String, symbol: String, key: String) async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://vip.stock.finance.sina.com.cn/forex/api/jsonp.php/var%20x=/NewForexService.getDayKLine?symbol=\(symbol)"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            var req = URLRequest(url: url); req.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
            let (bytes, _) = try await fastSession.data(for: req)
            guard let txt = String(data: bytes, encoding: .utf8),
                  let q1 = txt.firstIndex(of: "\""), let q2 = txt.lastIndex(of: "\""), q1 < q2 else {
                throw URLError(.cannotParseResponse)
            }
            let body = txt[txt.index(after: q1)..<q2]
            var pts: [TimePoint] = []
            for seg in body.split(separator: "|").suffix(180) {
                let cols = seg.split(separator: ",")
                if cols.count >= 5, let v = Double(cols[4]) {
                    pts.append(TimePoint(dateStr: String(cols[0].prefix(10)), value: v))
                }
            }
            guard let last = pts.last else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: sort, name: name, ok: true, updated: last.dateStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "新浪外汇直连"), { [self] s in
                if key == "dxy" {
                    s.markets.dxy.series = self.merge(s.markets.dxy.series, pts, maxKeep: 1000); s.markets.dxy.updated = s.markets.dxy.series.last?.dateStr ?? ""
                } else if key == "jpy" {
                    s.markets.jpy.series = self.merge(s.markets.jpy.series, pts, maxKeep: 1000); s.markets.jpy.updated = s.markets.jpy.series.last?.dateStr ?? ""
                } else if key == "usdcnh" {
                    s.markets.usdcnh.series = self.merge(s.markets.usdcnh.series, pts, maxKeep: 1200); s.markets.usdcnh.updated = s.markets.usdcnh.series.last?.dateStr ?? ""
                } else {
                    if s.markets.extraSeries == nil { s.markets.extraSeries = [:] }
                    let oldPts = s.markets.extraSeries?[key]?.series ?? []
                    s.markets.extraSeries?[key] = SeriesPack(updated: last.dateStr, series: self.merge(oldPts, pts, maxKeep: 1000))
                }
            })
        } catch {
            return (ChannelStatus(id: sort, name: name, ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    nonisolated func fetchTencentHs300AndIndices(previous: [String: [OHLCVBar]]) async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        // GC-015: 覆盖全部 27 支核心宽基与行业主题指数（含北证50/中证A500/科创100/国证2000/10大行业/港美核心指数）
        let pairs: [(id: String, code: String)] = [
            ("hs300", "sh000300"), ("sh000001", "sh000001"), ("sh000510", "sh000510"),
            ("bj899050", "bj899050"), ("sz399006", "sz399006"), ("sh000688", "sh000688"),
            ("sh000698", "sh000698"), ("sz399303", "sz399303"), ("sh000016", "sh000016"),
            ("sz399001", "sz399001"), ("sh000905", "sh000905"), ("sh000852", "sh000852"),
            ("sh000922", "sh000922"), ("sh000993", "sh000993"), ("sz399417", "sz399417"),
            ("sz399967", "sz399967"), ("sz399997", "sz399997"), ("sh000932", "sh000932"),
            ("sz399989", "sz399989"), ("sh000991", "sh000991"), ("sz399975", "sz399975"),
            ("sz399986", "sz399986"), ("sh000819", "sh000819"),
            ("hkHSI", "hkHSI"), ("hkHSTECH", "hkHSTECH"),
            ("nasdaq", "us.NDX"), ("usINX", "us.INX"), ("usDJI", "us.DJI")
        ]
        var fetchedBars: [String: [OHLCVBar]] = [:]
        var latestDt = ""
        await withTaskGroup(of: (String, [OHLCVBar]).self) { g in
            for (aid, code) in pairs {
                g.addTask {
                    let endpoint = code.hasPrefix("us.") ? "usfqkline" : "fqkline"
                    guard let url = URL(string: "https://web.ifzq.gtimg.cn/appstock/app/\(endpoint)/get?param=\(code),day,,,120,qfq") else { return (aid, []) }
                    guard let (bytes, _) = try? await self.fastSession.data(from: url),
                          let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                          let node = (root["data"] as? [String: Any])?[code] as? [String: Any],
                          let rows = (node["day"] as? [[Any]]) ?? (node["qfqday"] as? [[Any]]) else { return (aid, []) }
                    let bars: [OHLCVBar] = rows.compactMap { r in
                        guard r.count >= 5, let ds = r[0] as? String,
                              let o = Double("\(r[1])"), let c = Double("\(r[2])"),
                              let h = Double("\(r[3])"), let l = Double("\(r[4])"), c > 0 else { return nil }
                        let v = r.count > 5 ? (Double("\(r[5])") ?? 0) : 0
                        return OHLCVBar(dateStr: String(ds.prefix(10)), open: o, high: h, low: l, close: c, volume: v)
                    }
                    return (aid, MarketPriceGuard.bars(bars, id: aid, prior: previous[aid] ?? [], today: FastDateFmt.ymdShanghai()))
                }
            }
            for await (aid, bars) in g {
                if !bars.isEmpty {
                    fetchedBars[aid] = bars
                    if let d = bars.last?.dateStr, d > latestDt { latestDt = d }
                }
            }
        }
        guard !fetchedBars.isEmpty else {
            return (ChannelStatus(id: "11_idx", name: "中美港核心宽基与行业日K线", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "使用本地快照"), nil)
        }
        return (ChannelStatus(id: "11_idx", name: "中美港核心宽基与行业日K线", ok: true, updated: latestDt, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "腾讯财经 OHLCV 直连 (\(fetchedBars.count)支)"), { [self] s in
            for (aid, bars) in fetchedBars {
                let pts = bars.map { TimePoint(dateStr: $0.dateStr, value: $0.close) }
                let upd = bars.last?.dateStr ?? ""
                if aid == "hs300" {
                    s.markets.hs300.series = self.merge(s.markets.hs300.series, pts, maxKeep: 1200)
                    s.markets.hs300.updated = s.markets.hs300.series.last?.dateStr ?? upd
                } else if aid == "nasdaq" {
                    s.markets.nasdaq.series = self.merge(s.markets.nasdaq.series, pts, maxKeep: 1500)
                    s.markets.nasdaq.updated = s.markets.nasdaq.series.last?.dateStr ?? upd
                } else {
                    if s.markets.extraSeries == nil { s.markets.extraSeries = [:] }
                    let oldPts = s.markets.extraSeries?[aid]?.series ?? []
                    s.markets.extraSeries?[aid] = SeriesPack(updated: upd, series: self.merge(oldPts, pts, maxKeep: 800))
                }
                if s.ohlcv == nil { s.ohlcv = [:] }
                var map = Dictionary((s.ohlcv?[aid] ?? []).map { ($0.dateStr, $0) }, uniquingKeysWith: { _, new in new })
                for b in bars { map[b.dateStr] = b }
                s.ohlcv?[aid] = Array(map.keys.sorted().compactMap { map[$0] }.suffix(550))
            }
        })
    }

    nonisolated func fetchGlobalQuotes() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        do {
            guard let uTx = URL(string: "https://qt.gtimg.cn/q=sh000300,hkHSI,usDJI,usINX,usNDX"),
                  let uSn = URL(string: "https://hq.sinajs.cn/list=hf_GC,hf_SI,hf_CL,hf_HG,fx_susdcnh,DINIW") else {
                throw URLError(.badURL)
            }
            var rTx = URLRequest(url: uTx); rTx.setValue("https://gu.qq.com/", forHTTPHeaderField: "Referer")
            var rSn = URLRequest(url: uSn); rSn.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
            let reqTx = rTx, reqSn = rSn
            async let bTx = fastSession.data(for: reqTx)
            async let bSn = fastSession.data(for: reqSn)
            let (dTx, _) = try await bTx; let (dSn, _) = try await bSn

            var updates: [String: (Double, Double)] = [:]
            let txStr = String(data: dTx, encoding: .isoLatin1) ?? ""
            let txKeys: [(key: String, code: String)] = [
                ("v_sh000300=", "000300"), ("v_hkHSI=", "HSI"),
                ("v_usDJI=", "DJIA"), ("v_usINX=", "SPX"), ("v_usNDX=", "NDX")
            ]
            for line in txStr.split(separator: ";") {
                let s = String(line)
                for item in txKeys where s.contains(item.key) {
                    let cols = s.split(separator: "~", omittingEmptySubsequences: false)
                    if cols.count > 32, MarketPriceGuard.matchesQuote(String(item.key.dropFirst(2).dropLast()), response: String(cols[2])),
                       let px = Double(cols[3]), let prev = Double(cols[4]), prev > 0,
                       let pct = Double(cols[32]), abs((px / prev - 1) * 100 - pct) < 0.15,
                       MarketPriceGuard.accepts(px, relativeTo: prev, id: MarketPriceGuard.indexQuotes[item.code] ?? item.code) {
                        updates[item.code] = ((px * 100).rounded() / 100, (pct * 100).rounded() / 100)
                    }
                }
            }
            let snStr = String(data: dSn, encoding: .isoLatin1) ?? ""
            for line in snStr.split(separator: "\n") {
                let s = String(line)
                guard let eqRange = s.range(of: "=\"") else { continue }
                let lhs = String(s[..<eqRange.lowerBound])
                let body = String(s[eqRange.upperBound...]).split(separator: "\"", maxSplits: 1).first.map(String.init) ?? ""
                let cols = body.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                if lhs.hasSuffix("hf_GC") || lhs.hasSuffix("hf_SI") || lhs.hasSuffix("hf_CL") || lhs.hasSuffix("hf_HG") {
                    if cols.count >= 8, let px = Double(cols[0]), let prev = Double(cols[7]), px > 0, prev > 0 {
                        let pct = (((px / prev) - 1.0) * 10000).rounded() / 100
                        if lhs.hasSuffix("hf_GC") { updates["GC00Y"] = ((px * 100).rounded() / 100, pct) }
                        else if lhs.hasSuffix("hf_SI") { updates["SI00Y"] = ((px * 100).rounded() / 100, pct) }
                        else if lhs.hasSuffix("hf_CL") { updates["CL00Y"] = ((px * 100).rounded() / 100, pct) }
                        else if lhs.hasSuffix("hf_HG") {
                            // GC-008: 与 fetchSinaFuture 一致，区分美元/磅 (<20 -> ×2204.62) 与美分/磅 (<1500 -> ×22.0462)
                            let mult = px < 20 ? 2204.62 : (px < 1500 ? 22.0462 : 1.0)
                            let scaled = ((px * mult) * 10).rounded() / 10
                            updates["HG00Y"] = (scaled, pct)
                        }
                    }
                } else if lhs.hasSuffix("fx_susdcnh"), cols.count >= 4, let px = Double(cols[1]), let prev = Double(cols[3]), px > 0, prev > 0 {
                    updates["USDCNH"] = ((px * 10000).rounded() / 10000, (((px / prev) - 1.0) * 10000).rounded() / 100)
                } else if lhs.hasSuffix("DINIW"), cols.count >= 4, let px = Double(cols[1]), let prev = Double(cols[3]), px > 0, prev > 0 {
                    updates["UDI"] = ((px * 100).rounded() / 100, (((px / prev) - 1.0) * 10000).rounded() / 100)
                }
            }
            guard !updates.isEmpty else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: "12_quotes", name: "全球 15 跨资产盘口", ok: true, updated: "抓取 " + FastDateFmt.ymdHmsShanghai(), latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "腾讯+新浪零限流直连"), { s in
                for i in s.markets.quotes.indices {
                    if let (px, pct) = updates[s.markets.quotes[i].code] {
                        s.markets.quotes[i].price = px; s.markets.quotes[i].pct = pct
                    }
                }
            })
        } catch {
            return (ChannelStatus(id: "12_quotes", name: "全球 15 跨资产盘口", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "使用快照回填"), nil)
        }
    }

    /// 精确实时 A 股宽度（腾讯大盘成交 + 新浪 5,504 股二分法精确涨跌家数与涨跌停数）
    nonisolated func fetchAShareBreadth() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        do {
            guard let url = URL(string: "https://qt.gtimg.cn/q=sh000001,sz399001,sz399006,sh000688") else { throw URLError(.badURL) }
            var req = URLRequest(url: url); req.setValue("https://gu.qq.com/", forHTTPHeaderField: "Referer")
            let (bytes, _) = try await fastSession.data(for: req)
            let txt = String(data: bytes, encoding: .isoLatin1) ?? ""
            let meta: [(key: String, code: String, name: String)] = [
                ("v_sh000001=", "000001", "上证指数"), ("v_sz399001=", "399001", "深证成指"),
                ("v_sz399006=", "399006", "创业板指"), ("v_sh000688=", "000688", "科创50")
            ]
            var turnover = 0.0
            var tradingDays = Set<String>()
            var idxRows: [BreadthIndexRow] = []
            for line in txt.split(whereSeparator: { $0.isNewline || $0 == ";" }) {
                let s = String(line)
                for m in meta where s.contains(m.key) {
                    let cols = s.split(separator: "~", omittingEmptySubsequences: false)
                    if cols.count > 37, String(cols[2]) == m.code,
                       let px = Double(cols[3]), let pct = Double(cols[32]), let previous = Double(cols[4]),
                       MarketPriceGuard.coherent(price: px, previous: previous, change: pct, id: String(m.key.dropFirst(2).dropLast())),
                       let stamp = QuoteClock.parse(String(cols[30])), stamp.timeIntervalSinceNow <= 120 {
                        tradingDays.insert(FastDateFmt.ymdShanghai(stamp))
                        idxRows.append(BreadthIndexRow(code: m.code, name: m.name, price: px, pct: pct))
                        if (m.code == "000001" || m.code == "399001"), let amtWan = Double(cols[37]), amtWan.isFinite, amtWan >= 0 {
                            turnover += amtWan / 10000.0
                        }
                    }
                }
            }

            // GC-009: 二分法精确统计全市场 A 股实时上涨/下跌/平盘家数（网络中断绝不写回假 50%，极端普涨/普跌正确识别）
            var exactUp: Int? = nil, exactDown: Int? = nil, exactFlat: Int? = nil, exactRatio: Double? = nil
            if let cntURL = URL(string: "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/Market_Center.getHQNodeStockCount?node=hs_a"),
               let (cntBytes, _) = try? await fastSession.data(from: cntURL),
               let cntStr = String(data: cntBytes, encoding: .utf8)?.replacingOccurrences(of: "\"", with: "").trimmingCharacters(in: .whitespacesAndNewlines),
               let total = Int(cntStr), total > 1000 {
                let perPage = 80
                let totalPages = max(1, (total + perPage - 1) / perPage)
                var lo = 1, hi = totalPages
                var upCnt = 0, flatCnt = 0
                var foundBoundary = false
                var netFailed = false

                func fetchPage(_ page: Int) async -> [[String: Any]]? {
                    guard page >= 1 && page <= totalPages,
                          let pURL = URL(string: "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/Market_Center.getHQNodeData?page=\(page)&num=\(perPage)&sort=changepercent&asc=0&node=hs_a"),
                          let (pBytes, _) = try? await fastSession.data(from: pURL),
                          let pStr = String(data: pBytes, encoding: .isoLatin1)?.data(using: .utf8),
                          let rows = try? JSONSerialization.jsonObject(with: pStr) as? [[String: Any]], !rows.isEmpty else { return nil }
                    return rows
                }

                for _ in 0..<10 where lo <= hi {
                    let mid = (lo + hi) / 2
                    guard let rows = await fetchPage(mid) else {
                        netFailed = true
                        break
                    }
                    let firstP = Self.numVal(rows.first?["changepercent"]) ?? 0
                    let lastP = Self.numVal(rows.last?["changepercent"]) ?? 0
                    if firstP > 0 && lastP > 0 {
                        lo = mid + 1
                    } else if firstP <= 0 && lastP <= 0 {
                        hi = mid - 1
                    } else {
                        let posIn = rows.filter { (Self.numVal($0["changepercent"]) ?? 0) > 0 }.count
                        var zeroIn = rows.filter { abs(Self.numVal($0["changepercent"]) ?? 0) < 1e-6 }.count
                        upCnt = (mid - 1) * perPage + posIn
                        // 若该页末尾仍为平盘，向后扩展最多 2 页补齐跨页平盘家数
                        if abs(lastP) < 1e-6 && mid < totalPages {
                            for extraPage in (mid + 1)...min(totalPages, mid + 2) {
                                guard let nextRows = await fetchPage(extraPage) else { break }
                                let z = nextRows.filter { abs(Self.numVal($0["changepercent"]) ?? 0) < 1e-6 }.count
                                zeroIn += z
                                if z < nextRows.count { break }
                            }
                        }
                        flatCnt = zeroIn
                        foundBoundary = true
                        break
                    }
                }
                if !netFailed {
                    if !foundBoundary {
                        // 极端普涨(lo > totalPages)或极端普跌(hi < 1)
                        if lo > totalPages {
                            upCnt = total; flatCnt = 0; foundBoundary = true
                        } else if hi < 1 {
                            upCnt = 0; flatCnt = 0; foundBoundary = true
                        }
                    }
                    if foundBoundary {
                        exactUp = min(total, max(0, upCnt))
                        exactFlat = min(total - (exactUp ?? 0), max(0, flatCnt))
                        exactDown = max(0, total - (exactUp ?? 0) - (exactFlat ?? 0))
                        exactRatio = ((Double(exactUp ?? 0) / Double(total)) * 1000).rounded() / 10
                    }
                }
            }

            guard tradingDays.count == 1, let nowStr = tradingDays.first, turnover > 100, exactUp != nil else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: "13_breadth", name: "A 股实时涨跌宽度", ok: true, updated: nowStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "腾讯成交 + 新浪5504股二分"), { s in
                guard String(s.capital.breadth.updated.prefix(10)).count != 10 || nowStr >= String(s.capital.breadth.updated.prefix(10)) else { return }
                if turnover > 100 { s.capital.breadth.turnoverYi = (turnover * 10).rounded() / 10 }
                if !idxRows.isEmpty { s.capital.breadth.indices = idxRows }
                if let u = exactUp, let d = exactDown, let f = exactFlat, let r = exactRatio {
                    s.capital.breadth.up = u; s.capital.breadth.down = d; s.capital.breadth.flat = f; s.capital.breadth.upRatio = r
                }
                s.capital.breadth.updated = nowStr
            })
        } catch {
            return (ChannelStatus(id: "13_breadth", name: "A 股实时涨跌宽度", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "使用快照"), nil)
        }
    }

    nonisolated func fetchTitanSectorAndStockFlow() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        do {
            guard let uInd = URL(string: "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/MoneyFlow.ssl_bkzj_bk?page=1&num=50&sort=netamount&asc=0&fenlei=0"),
                  let uCon = URL(string: "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/MoneyFlow.ssl_bkzj_bk?page=1&num=30&sort=netamount&asc=0&fenlei=1"),
                  let uSin = URL(string: "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/MoneyFlow.ssl_bkzj_ssggzj?page=1&num=20&sort=netamount&asc=0&bankuai=&shichang="),
                  let uSout = URL(string: "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/MoneyFlow.ssl_bkzj_ssggzj?page=1&num=20&sort=netamount&asc=1&bankuai=&shichang=") else {
                throw URLError(.badURL)
            }
            @Sendable func req(_ u: URL) -> URLRequest { var r = URLRequest(url: u); r.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer"); return r }
            async let bInd = fastSession.data(for: req(uInd))
            async let bCon = fastSession.data(for: req(uCon))
            async let bSin = fastSession.data(for: req(uSin))
            async let bSout = fastSession.data(for: req(uSout))
            let (dInd, _) = try await bInd; let (dCon, _) = try await bCon
            let (dSin, _) = try await bSin; let (dSout, _) = try await bSout

            func parseBk(_ data: Data) -> [TitanSectorRow] {
                guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
                return arr.compactMap { r in
                    guard let name = r["name"] as? String, let net = Self.numVal(r["netamount"]) else { return nil }
                    return TitanSectorRow(
                        code: (r["category"] as? String) ?? name, name: name,
                        pct: ((Self.numVal(r["avg_changeratio"]) ?? 0) * 10000).rounded() / 100,
                        netYi: ((net / 1e8) * 100).rounded() / 100,
                        netPct: ((Self.numVal(r["ratioamount"]) ?? 0) * 10000).rounded() / 100,
                        leadStock: r["ts_name"] as? String,
                        leadPct: Self.numVal(r["ts_changeratio"]).map { ($0 * 10000).rounded() / 100 }
                    )
                }
            }
            func parseStk(_ data: Data) -> [StockFlowRow] {
                guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
                return arr.compactMap { r in
                    guard let code = r["symbol"] as? String, let name = r["name"] as? String,
                          let net = Self.numVal(r["netamount"]) else { return nil }
                    return StockFlowRow(
                        code: code, name: name,
                        price: Self.numVal(r["trade"]) ?? 0,
                        pct: ((Self.numVal(r["changeratio"]) ?? 0) * 10000).rounded() / 100,
                        netYi: ((net / 1e8) * 100).rounded() / 100,
                        amountYi: (((Self.numVal(r["amount"]) ?? 0) / 1e8) * 100).rounded() / 100,
                        mainRatio: ((Self.numVal(r["ratioamount"]) ?? 0) * 1000).rounded() / 10
                    )
                }
            }
            let inds = parseBk(dInd), cons = parseBk(dCon), sIn = parseStk(dSin), sOut = parseStk(dSout)
            guard !inds.isEmpty else { throw URLError(.cannotParseResponse) }
            let nowStr = "抓取 " + FastDateFmt.ymdHmsShanghai()
            return (ChannelStatus(id: "14_titanflow", name: "50行业/30概念/个股主力", ok: true, updated: nowStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "新浪全市场资金直连"), { s in
                s.capital.sectorFlow.inflow = inds.prefix(10).map { SectorFlowRow(code: $0.code, name: $0.name, pct: $0.pct, netYi: $0.netYi, netPct: $0.netPct) }
                s.capital.sectorFlow.outflow = inds.reversed().prefix(10).map { SectorFlowRow(code: $0.code, name: $0.name, pct: $0.pct, netYi: $0.netYi, netPct: $0.netPct) }
                s.capital.sectorFlow.updated = nowStr
                if s.capital.titanFlow != nil {
                    s.capital.titanFlow?.updated = nowStr
                    s.capital.titanFlow?.industriesAll = inds
                    if !cons.isEmpty { s.capital.titanFlow?.concepts = cons }
                    if !sIn.isEmpty { s.capital.titanFlow?.stockInflow = sIn }
                    if !sOut.isEmpty { s.capital.titanFlow?.stockOutflow = sOut }
                }
            })
        } catch {
            return (ChannelStatus(id: "14_titanflow", name: "50行业/30概念/个股主力", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "使用快照"), nil)
        }
    }

    nonisolated func fetchChinaBondsAndUSRates() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPTA_WEB_TREASURYYIELD&columns=SOLAR_DATE,EMM00588704,EMM00166466,EMM00166469,EMM01276014,EMG00001310,EMG00001306&pageSize=120&sortColumns=SOLAR_DATE&sortTypes=-1"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await fastSession.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]], !rows.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            var cn2: [TimePoint] = [], cn10: [TimePoint] = [], cn30: [TimePoint] = [], sp: [TimePoint] = [], us10: [TimePoint] = [], us2: [TimePoint] = []
            for r in rows {
                guard let ds = (r["SOLAR_DATE"] as? String)?.prefix(10) else { continue }
                let d = String(ds)
                if let v = Self.numVal(r["EMM00588704"]) { cn2.append(TimePoint(dateStr: d, value: v)) }
                if let v = Self.numVal(r["EMM00166466"]) { cn10.append(TimePoint(dateStr: d, value: v)) }
                if let v = Self.numVal(r["EMM00166469"]) { cn30.append(TimePoint(dateStr: d, value: v)) }
                if let v = Self.numVal(r["EMM01276014"]) { sp.append(TimePoint(dateStr: d, value: v)) }
                if let v = Self.numVal(r["EMG00001310"]) { us10.append(TimePoint(dateStr: d, value: v)) }
                if let v = Self.numVal(r["EMG00001306"]) { us2.append(TimePoint(dateStr: d, value: v)) }
            }
            let latest = cn10.map(\.dateStr).max() ?? ""
            guard !latest.isEmpty else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: "15_bonds", name: "中美国债收益率曲线", ok: true, updated: latest, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "东财国债收益率直连"), { [self] s in
                s.cnMacro.bondCn2.series = self.merge(s.cnMacro.bondCn2.series, cn2, maxKeep: 1200); s.cnMacro.bondCn2.updated = s.cnMacro.bondCn2.series.last?.dateStr ?? ""
                s.cnMacro.bondCn10.series = self.merge(s.cnMacro.bondCn10.series, cn10, maxKeep: 1200); s.cnMacro.bondCn10.updated = s.cnMacro.bondCn10.series.last?.dateStr ?? ""
                s.cnMacro.bondCn30.series = self.merge(s.cnMacro.bondCn30.series, cn30, maxKeep: 1200); s.cnMacro.bondCn30.updated = s.cnMacro.bondCn30.series.last?.dateStr ?? ""
                s.cnMacro.bondSpread.series = self.merge(s.cnMacro.bondSpread.series, sp, maxKeep: 1200); s.cnMacro.bondSpread.updated = s.cnMacro.bondSpread.series.last?.dateStr ?? ""
                if !us10.isEmpty { s.usMacro.us10.series = self.merge(s.usMacro.us10.series, us10, maxKeep: 1500); s.usMacro.us10.updated = us10.map(\.dateStr).max() ?? latest }
                if !us2.isEmpty { s.usMacro.us2.series = self.merge(s.usMacro.us2.series, us2, maxKeep: 1500); s.usMacro.us2.updated = us2.map(\.dateStr).max() ?? latest }
            })
        } catch {
            return (ChannelStatus(id: "15_bonds", name: "中美国债收益率曲线", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    nonisolated func fetchChinaMacroSuite() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        do {
            guard let uM = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_CURRENCY_SUPPLY&columns=REPORT_DATE,CURRENCY_SAME,BASIC_CURRENCY_SAME&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uShib = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_IMP_INTRESTRATEN&columns=REPORT_DATE,IR_RATE&pageSize=120&sortColumns=REPORT_DATE&sortTypes=-1&filter=(MARKET_CODE=%22001%22)(CURRENCY_CODE=%22CNY%22)(INDICATOR_ID=%22001%22)"),
                  let uFx = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_GOLD_CURRENCY&columns=REPORT_DATE,FOREX&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uTrade = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_CUSTOMS&columns=REPORT_DATE,EXIT_BASE_SAME,IMPORT_BASE_SAME&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uRet = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_TOTAL_RETAIL&columns=REPORT_DATE,RETAIL_TOTAL_SAME&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uFai = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_ASSET_INVEST&columns=REPORT_DATE,BASE_SAME&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1") else {
                throw URLError(.badURL)
            }
            async let bM = fastSession.data(from: uM)
            async let bShib = fastSession.data(from: uShib)
            async let bFx = try? fastSession.data(from: uFx)
            async let bTrade = try? fastSession.data(from: uTrade)
            async let bRet = try? fastSession.data(from: uRet)
            async let bFai = try? fastSession.data(from: uFai)
            let (dM, _) = try await bM; let (dShib, _) = try await bShib
            let dFx = (await bFx)?.0; let dTrade = (await bTrade)?.0
            let dRet = (await bRet)?.0; let dFai = (await bFai)?.0

            var m1: [TimePoint] = [], m2: [TimePoint] = [], shib: [TimePoint] = []
            var fx: [TimePoint] = [], expPts: [TimePoint] = [], impPts: [TimePoint] = [], retPts: [TimePoint] = [], faiPts: [TimePoint] = []
            if let root = try? JSONSerialization.jsonObject(with: dM) as? [String: Any],
               let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] {
                for r in rows {
                    guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7) else { continue }
                    if let v = Self.numVal(r["CURRENCY_SAME"]) { m1.append(TimePoint(dateStr: String(ds), value: v)) }
                    if let v = Self.numVal(r["BASIC_CURRENCY_SAME"]) { m2.append(TimePoint(dateStr: String(ds), value: v)) }
                }
            }
            if let root = try? JSONSerialization.jsonObject(with: dShib) as? [String: Any],
               let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] {
                for r in rows {
                    guard let ds = (r["REPORT_DATE"] as? String)?.prefix(10) else { continue }
                    if let v = Self.numVal(r["IR_RATE"]) { shib.append(TimePoint(dateStr: String(ds), value: v)) }
                }
            }
            if let dFx = dFx, let root = try? JSONSerialization.jsonObject(with: dFx) as? [String: Any],
               let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] {
                for r in rows {
                    guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7), let v = Self.numVal(r["FOREX"]) else { continue }
                    fx.append(TimePoint(dateStr: String(ds), value: v))
                }
            }
            if let dTrade = dTrade, let root = try? JSONSerialization.jsonObject(with: dTrade) as? [String: Any],
               let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] {
                for r in rows {
                    guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7) else { continue }
                    if let v = Self.numVal(r["EXIT_BASE_SAME"]) { expPts.append(TimePoint(dateStr: String(ds), value: v)) }
                    if let v = Self.numVal(r["IMPORT_BASE_SAME"]) { impPts.append(TimePoint(dateStr: String(ds), value: v)) }
                }
            }
            if let dRet = dRet, let root = try? JSONSerialization.jsonObject(with: dRet) as? [String: Any],
               let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] {
                for r in rows {
                    guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7), let v = Self.numVal(r["RETAIL_TOTAL_SAME"]) else { continue }
                    retPts.append(TimePoint(dateStr: String(ds), value: v))
                }
            }
            if let dFai = dFai, let root = try? JSONSerialization.jsonObject(with: dFai) as? [String: Any],
               let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] {
                for r in rows {
                    guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7), let v = Self.numVal(r["BASE_SAME"]) else { continue }
                    faiPts.append(TimePoint(dateStr: String(ds), value: v))
                }
            }
            let latest = shib.map(\.dateStr).max() ?? m2.map(\.dateStr).max() ?? ""
            guard !latest.isEmpty else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: "16_cnmacro", name: "中国全量宏观(M1/M2/SHIBOR/外储/进出口/社零/固投)", ok: true, updated: latest, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "东财宏观中心 6 路并发直连"), { [self] s in
                if !m1.isEmpty { s.cnMacro.m1yoy = self.merge(s.cnMacro.m1yoy, m1, maxKeep: 240) }
                if !m2.isEmpty { s.cnMacro.m2yoy = self.merge(s.cnMacro.m2yoy, m2, maxKeep: 240) }
                if !shib.isEmpty {
                    let prevShib = s.cnEconomy?.shiborOn ?? []
                    s.cnEconomy?.shiborOn = self.merge(prevShib, shib, maxKeep: 240)
                }
                if !fx.isEmpty {
                    let prevFx = s.cnEconomy?.forexReserve ?? []
                    s.cnEconomy?.forexReserve = self.merge(prevFx, fx, maxKeep: 160)
                }
                if !expPts.isEmpty {
                    let prevExp = s.cnEconomy?.exportYoy ?? []
                    s.cnEconomy?.exportYoy = self.merge(prevExp, expPts, maxKeep: 160)
                }
                if !impPts.isEmpty {
                    let prevImp = s.cnEconomy?.importYoy ?? []
                    s.cnEconomy?.importYoy = self.merge(prevImp, impPts, maxKeep: 160)
                }
                if !retPts.isEmpty {
                    let prevRet = s.cnEconomy?.retailYoy ?? []
                    s.cnEconomy?.retailYoy = self.merge(prevRet, retPts, maxKeep: 160)
                }
                if !faiPts.isEmpty {
                    let prevFai = s.cnEconomy?.faiYoy ?? []
                    s.cnEconomy?.faiYoy = self.merge(prevFai, faiPts, maxKeep: 160)
                }
            })
        } catch {
            return (ChannelStatus(id: "16_cnmacro", name: "中国全量宏观(M1/M2/SHIBOR/外储/进出口/社零/固投)", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    nonisolated func fetchLiveBTC() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        // Primary: Bitstamp -> Fallback: Gate.io
        if let url = URL(string: "https://www.bitstamp.net/api/v2/ohlc/btcusd/?step=86400&limit=60"),
           let (bytes, _) = try? await fastSession.data(from: url),
           let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
           let ohlc = (root["data"] as? [String: Any])?["ohlc"] as? [[String: Any]], !ohlc.isEmpty {
            let pts: [TimePoint] = ohlc.compactMap { x in
                guard let ts = Self.numVal(x["timestamp"]), let c = Self.numVal(x["close"]), c > 0 else { return nil }
                return TimePoint(dateStr: FastDateFmt.ymdShanghai(Date(timeIntervalSince1970: ts)), value: (c * 10).rounded() / 10)
            }
            if let last = pts.last {
                return (ChannelStatus(id: "17_btc", name: "比特币 BTC (7×24)", ok: true, updated: last.dateStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "Bitstamp 全球直连"), { [self] s in
                    s.markets.btc.series = self.merge(s.markets.btc.series, pts, maxKeep: 1800)
                    s.markets.btc.updated = s.markets.btc.series.last?.dateStr ?? ""
                })
            }
        }
        return (ChannelStatus(id: "17_btc", name: "比特币 BTC (7×24)", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "网络受限用快照"), nil)
    }

    nonisolated func fetchLiveVIX() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let uStr = "https://quote.cnbc.com/quote-html-webservice/restQuote/symbolType/symbol?symbols=.VIX&requestMethod=itv&noform=1&partnerId=2&fund=1&exthrs=1&output=json"
        do {
            guard let url = URL(string: uStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await fastSession.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let q = ((root["FormattedQuoteResult"] as? [String: Any])?["FormattedQuote"] as? [[String: Any]])?.first,
                  let val = Self.numVal(q["last"]), let rawDt = q["last_time"] as? String, rawDt.count >= 10 else {
                throw URLError(.cannotParseResponse)
            }
            let dt = String(rawDt.prefix(10))
            return (ChannelStatus(id: "18_vix", name: "VIX 恐慌指数", ok: true, updated: dt, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "CNBC 实时报价"), { [self] s in
                s.markets.vix.series = self.merge(s.markets.vix.series, [TimePoint(dateStr: dt, value: (val * 100).rounded() / 100)], maxKeep: 1500)
                s.markets.vix.updated = dt
            })
        } catch {
            return (ChannelStatus(id: "18_vix", name: "VIX 恐慌指数", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "海外源降级快照"), nil)
        }
    }

    nonisolated func fetchUSTreasuryTIPS() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let yr = FastCalendar.nyGregorian.component(.year, from: Date())
        let uStr = "https://home.treasury.gov/resource-center/data-chart-center/interest-rates/daily-treasury-rates.csv/\(yr)/all?type=daily_treasury_real_yield_curve&field_tdr_date_value=\(yr)&page&_format=csv"
        do {
            guard let url = URL(string: uStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await fastSession.data(from: url)
            guard let txt = String(data: bytes, encoding: .utf8) else { throw URLError(.cannotParseResponse) }
            let lines = txt.split(separator: "\n").map(String.init)
            guard lines.count >= 2 else { throw URLError(.cannotParseResponse) }
            let head = lines[0].split(separator: ",").map { $0.replacingOccurrences(of: "\"", with: "").trimmingCharacters(in: .whitespaces).uppercased() }
            guard let idx10 = head.firstIndex(where: { $0.hasPrefix("10 YR") }) else { throw URLError(.cannotParseResponse) }
            var pts: [TimePoint] = []
            for ln in lines.dropFirst() {
                let cols = ln.split(separator: ",").map { $0.replacingOccurrences(of: "\"", with: "").trimmingCharacters(in: .whitespaces) }
                if cols.count > idx10, let v = Double(cols[idx10]) {
                    let dp = cols[0].split(separator: "/")
                    if dp.count == 3, let m = Int(dp[0]), let d = Int(dp[1]) {
                        pts.append(TimePoint(dateStr: String(format: "%@-%02d-%02d", String(dp[2]), m, d), value: (v * 100).rounded() / 100))
                    }
                }
            }
            guard let last = pts.max(by: { $0.dateStr < $1.dateStr }) else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: "19_tips", name: "美国 10Y TIPS 实际利率", ok: true, updated: last.dateStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "US Treasury 官网直连"), { [self] s in
                s.usMacro.realYield.series = self.merge(s.usMacro.realYield.series, pts, maxKeep: 1500)
                s.usMacro.realYield.updated = s.usMacro.realYield.series.last?.dateStr ?? ""
            })
        } catch {
            return (ChannelStatus(id: "19_tips", name: "美国 10Y TIPS 实际利率", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "海外源降级快照"), nil)
        }
    }

    nonisolated func fetchUSNationalDebt() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let uStr = "https://api.fiscaldata.treasury.gov/services/api/fiscal_service/v2/accounting/od/debt_to_penny?sort=-record_date&page[size]=60&fields=record_date,tot_pub_debt_out_amt"
        do {
            guard let url = URL(string: uStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await fastSession.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let rows = root["data"] as? [[String: Any]], !rows.isEmpty else { throw URLError(.cannotParseResponse) }
            let pts: [TimePoint] = rows.compactMap { r in
                guard let dt = r["record_date"] as? String, let v = Self.numVal(r["tot_pub_debt_out_amt"]) else { return nil }
                return TimePoint(dateStr: String(dt.prefix(10)), value: ((v / 1e12) * 100).rounded() / 100)
            }
            guard let last = pts.max(by: { $0.dateStr < $1.dateStr }) else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: "20_debt", name: "美国联邦总国债", ok: true, updated: last.dateStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "US FiscalData 直连"), { [self] s in
                s.usMacro.debt.series = self.merge(s.usMacro.debt.series, pts, maxKeep: 1000)
                s.usMacro.debt.updated = s.usMacro.debt.series.last?.dateStr ?? ""
            })
        } catch {
            return (ChannelStatus(id: "20_debt", name: "美国联邦总国债", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "海外源降级快照"), nil)
        }
    }

    /// 21 路：中国实体经济全维实时续更（PMI 制造业/非制造业、CPI 同比/环比、PPI 同比、1Y/5Y LPR、GDP 同比、新增人民币贷款）
    nonisolated func fetchChinaRealEconomySuite() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        do {
            guard let uPmi = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_PMI&columns=REPORT_DATE,MAKE_INDEX,NMAKE_INDEX&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uCpi = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_CPI&columns=REPORT_DATE,NATIONAL_SAME,NATIONAL_SEQUENTIAL&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uPpi = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_PPI&columns=REPORT_DATE,BASE_SAME&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uLpr = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPTA_WEB_RATE&columns=TRADE_DATE,LPR1Y,LPR5Y&pageSize=24&sortColumns=TRADE_DATE&sortTypes=-1"),
                  let uGdp = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_GDP&columns=REPORT_DATE,SUM_SAME&pageSize=16&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uLoan = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_RMB_LOAN&columns=REPORT_DATE,RMB_LOAN&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1") else {
                throw URLError(.badURL)
            }
            async let bPmi = try? fastSession.data(from: uPmi)
            async let bCpi = try? fastSession.data(from: uCpi)
            async let bPpi = try? fastSession.data(from: uPpi)
            async let bLpr = try? fastSession.data(from: uLpr)
            async let bGdp = try? fastSession.data(from: uGdp)
            async let bLoan = try? fastSession.data(from: uLoan)

            let dPmi = (await bPmi)?.0; let dCpi = (await bCpi)?.0; let dPpi = (await bPpi)?.0
            let dLpr = (await bLpr)?.0; let dGdp = (await bGdp)?.0; let dLoan = (await bLoan)?.0

            func parseRows(_ data: Data?) -> [[String: Any]] {
                guard let data = data,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] else { return [] }
                return rows
            }

            var pmiM: [TimePoint] = [], pmiN: [TimePoint] = []
            for r in parseRows(dPmi) {
                guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7) else { continue }
                if let v = Self.numVal(r["MAKE_INDEX"]) { pmiM.append(TimePoint(dateStr: String(ds), value: v)) }
                if let v = Self.numVal(r["NMAKE_INDEX"]) { pmiN.append(TimePoint(dateStr: String(ds), value: v)) }
            }
            var cpiY: [TimePoint] = [], cpiM: [TimePoint] = []
            for r in parseRows(dCpi) {
                guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7) else { continue }
                if let v = Self.numVal(r["NATIONAL_SAME"]) { cpiY.append(TimePoint(dateStr: String(ds), value: v)) }
                if let v = Self.numVal(r["NATIONAL_SEQUENTIAL"]) { cpiM.append(TimePoint(dateStr: String(ds), value: v)) }
            }
            var ppiY: [TimePoint] = []
            for r in parseRows(dPpi) {
                guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7), let v = Self.numVal(r["BASE_SAME"]) else { continue }
                ppiY.append(TimePoint(dateStr: String(ds), value: v))
            }
            var lpr1: [TimePoint] = [], lpr5: [TimePoint] = []
            for r in parseRows(dLpr) {
                guard let ds = (r["TRADE_DATE"] as? String)?.prefix(10) else { continue }
                if let v = Self.numVal(r["LPR1Y"]) { lpr1.append(TimePoint(dateStr: String(ds), value: v)) }
                if let v = Self.numVal(r["LPR5Y"]) { lpr5.append(TimePoint(dateStr: String(ds), value: v)) }
            }
            var gdpY: [TimePoint] = []
            for r in parseRows(dGdp) {
                guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7), let v = Self.numVal(r["SUM_SAME"]) else { continue }
                gdpY.append(TimePoint(dateStr: String(ds), value: v))
            }
            var loans: [TimePoint] = []
            for r in parseRows(dLoan) {
                guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7), let v = Self.numVal(r["RMB_LOAN"]) else { continue }
                loans.append(TimePoint(dateStr: String(ds), value: (v * 10.0).rounded() / 10.0))
            }

            let latest = lpr1.map(\.dateStr).max() ?? pmiM.map(\.dateStr).max() ?? cpiY.map(\.dateStr).max() ?? ""
            guard !latest.isEmpty else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: "21_cn_real_econ", name: "中国 PMI/CPI/PPI/LPR/GDP/社融", ok: true, updated: latest, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "东财实体经济 6 路直连"), { [self] s in
                if !pmiM.isEmpty { let p = s.cnEconomy?.pmiMfg ?? []; s.cnEconomy?.pmiMfg = self.merge(p, pmiM, maxKeep: 120) }
                if !pmiN.isEmpty { let p = s.cnEconomy?.pmiNonMfg ?? []; s.cnEconomy?.pmiNonMfg = self.merge(p, pmiN, maxKeep: 120) }
                if !cpiY.isEmpty { let p = s.cnEconomy?.cpiYoy ?? []; s.cnEconomy?.cpiYoy = self.merge(p, cpiY, maxKeep: 120) }
                if !cpiM.isEmpty { let p = s.cnEconomy?.cpiMom ?? []; s.cnEconomy?.cpiMom = self.merge(p, cpiM, maxKeep: 120) }
                if !ppiY.isEmpty { let p = s.cnEconomy?.ppiYoy ?? []; s.cnEconomy?.ppiYoy = self.merge(p, ppiY, maxKeep: 120) }
                if !lpr1.isEmpty { let p = s.cnEconomy?.lpr1y ?? []; s.cnEconomy?.lpr1y = self.merge(p, lpr1, maxKeep: 150) }
                if !lpr5.isEmpty { let p = s.cnEconomy?.lpr5y ?? []; s.cnEconomy?.lpr5y = self.merge(p, lpr5, maxKeep: 150) }
                if !gdpY.isEmpty { let p = s.cnEconomy?.gdpYoy ?? []; s.cnEconomy?.gdpYoy = self.merge(p, gdpY, maxKeep: 80) }
                if !loans.isEmpty { let p = s.cnEconomy?.newLoans ?? []; s.cnEconomy?.newLoans = self.merge(p, loans, maxKeep: 120) }
                s.cnEconomy?.updated = latest
            })
        } catch {
            return (ChannelStatus(id: "21_cn_real_econ", name: "中国 PMI/CPI/PPI/LPR/GDP/社融", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "使用快照"), nil)
        }
    }

    /// 22 路：云端每日自动刷新快照热同步（GitHub Actions 每日定时更新的 63 指数估值 / GLI-CLI / 联储 / 宏观全库）
    nonisolated func fetchCloudBaselineSync(force: Bool = false) async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let key = "lr_cloud_baseline_last_epoch_v9"
        let lastEpoch = UserDefaults.standard.double(forKey: key)
        let cooldown: TimeInterval = force ? 300 : 3600 * 4
        if Date().timeIntervalSince1970 - lastEpoch < cooldown {
            let note = force ? "5分钟内已同步" : "4小时内已同步"
            return (ChannelStatus(id: "22_cloud_baseline", name: "云端每日宏观与估值快照", ok: true, updated: note, latencyMs: 1, note: "自动免重装热同步"), nil)
        }
        let urls = [
            "https://cdn.jsdelivr.net/gh/2297603524/liquidity-radar-ios@main/LiquidityRadar/Resources/baseline.json?t=\(Int(Date().timeIntervalSince1970))",
            "https://raw.githubusercontent.com/2297603524/liquidity-radar-ios/main/LiquidityRadar/Resources/baseline.json?t=\(Int(Date().timeIntervalSince1970))"
        ]
        for uStr in urls {
            guard let url = URL(string: uStr) else { continue }
            do {
                let (bytes, resp) = try await cloudSnapshotSession.data(from: url)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200, bytes.count > 100_000 else { continue }
                let cloud = try JSONDecoder().decode(V5Snapshot.self, from: bytes)
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: key)
                let upd = String(cloud.generatedAt.prefix(10))
                return (ChannelStatus(id: "22_cloud_baseline", name: "云端每日宏观与估值快照", ok: true, updated: upd, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "指数估值/联储/GLI云端热同步"), { s in
                    if cloud.generatedAt > s.generatedAt { s.generatedAt = cloud.generatedAt }
                    if cloud.eva.date >= s.eva.date && !cloud.eva.items.isEmpty {
                        var merged = cloud.eva
                        Self.sanitizeAndMergeEva(&merged, fallback: s.eva)
                        for idx in merged.items.indices {
                            let code = merged.items[idx].code
                            if let local = s.eva.items.first(where: { $0.code == code }),
                               let day = local.peAsOf, day >= (merged.items[idx].peAsOf ?? merged.date) {
                                merged.items[idx] = local
                            }
                        }
                        s.eva = merged
                    }
                    if cloud.fed.updated >= s.fed.updated && !cloud.fed.series.isEmpty {
                        s.fed = cloud.fed
                    }
                    if !cloud.capital.etf.funds.isEmpty {
                        Self.mergeEtfPack(&s.capital.etf, incoming: cloud.capital.etf)
                    }
                    // 按各模块真实数据日期比较，避免本地 refreshAll 覆盖 generatedAt 后阻断云端日更合并
                    let cloudGliDate = cloud.liquidityV2.gli.series.last?.dateStr ?? cloud.liquidityV2.gli.date
                    let localGliDate = s.liquidityV2.gli.series.last?.dateStr ?? s.liquidityV2.gli.date
                    let cloudCliDate = cloud.liquidityV2.cli.series.last?.dateStr ?? cloud.liquidityV2.cli.date
                    let localCliDate = s.liquidityV2.cli.series.last?.dateStr ?? s.liquidityV2.cli.date
                    if !cloud.liquidityV2.gli.series.isEmpty && (cloudGliDate >= localGliDate || cloudCliDate >= localCliDate) {
                        s.liquidityV2 = cloud.liquidityV2
                    }
                    let cloudNetDate = cloud.netLiquidity.net.last?.dateStr ?? cloud.netLiquidity.updated
                    let localNetDate = s.netLiquidity.net.last?.dateStr ?? s.netLiquidity.updated
                    if !cloud.netLiquidity.net.isEmpty && cloudNetDate >= localNetDate {
                        s.netLiquidity = cloud.netLiquidity
                    }
                    if let q = cloud.quant, (s.quant?.updated ?? "") <= q.updated {
                        s.quant = q
                    }
                    if let ch = cloud.capital.chips.trend.last, (s.capital.chips.trend.last?.dateStr ?? "") <= ch.dateStr {
                        s.capital.chips = cloud.capital.chips
                    }
                })
            } catch {
                continue
            }
        }
        return (ChannelStatus(id: "22_cloud_baseline", name: "云端每日宏观与估值快照", ok: false, updated: "本地基准", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "使用内置快照"), nil)
    }

}
