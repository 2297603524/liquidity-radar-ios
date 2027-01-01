import SwiftUI

struct CreateAlertSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let initialAssetId: String
    var editingAlert: PriceAlert? = nil

    @State private var searchQuery: String = ""
    @State private var searchHits: [OmniSearchEntry] = []
    @State private var selectedId: String
    @State private var selectedSymbol: String
    @State private var selectedTitle: String
    @State private var selectedUnit: String
    @State private var selectedMarket: String
    @State private var currentValue: Double? = nil
    @State private var currentQuantScore: Double? = nil
    @State private var currentRsi14: Double? = nil
    @State private var currentBreadth: Double? = nil
    @State private var condition: AlertCondition
    @State private var thresholdStr: String
    @State private var note: String
    @State private var enabled: Bool
    @State private var cooldownMinutes: Int
    @State private var didInit: Bool = false

    init(initialAssetId: String, editingAlert: PriceAlert? = nil) {
        self.initialAssetId = initialAssetId
        self.editingAlert = editingAlert
        _selectedId = State(initialValue: editingAlert?.assetId ?? initialAssetId)
        _selectedSymbol = State(initialValue: editingAlert.flatMap { $0.symbol.isEmpty ? $0.assetId : $0.symbol } ?? initialAssetId)
        _selectedTitle = State(initialValue: editingAlert?.assetTitle ?? "")
        _selectedUnit = State(initialValue: editingAlert?.unit ?? "")
        _selectedMarket = State(initialValue: editingAlert?.market ?? "MACRO")
        _condition = State(initialValue: editingAlert?.condition ?? .above)
        _thresholdStr = State(initialValue: editingAlert.map { String($0.threshold) } ?? "")
        _note = State(initialValue: editingAlert?.note ?? "")
        _enabled = State(initialValue: editingAlert?.enabled ?? true)
        _cooldownMinutes = State(initialValue: editingAlert?.cooldownMinutes ?? 240)
    }

    private var isEditing: Bool { editingAlert != nil }

    private func selectEntry(_ entry: OmniSearchEntry) {
        RadarHaptics.selection()
        currentRsi14 = nil
        currentQuantScore = nil
        currentValue = nil
        currentBreadth = nil
        if !isEditing && (condition == .above || condition == .below) { thresholdStr = "" }
        if entry.kind == .valuation {
            selectedId = entry.code
            selectedSymbol = entry.code
            selectedTitle = entry.name
            selectedMarket = "EVA"
            selectedUnit = "°"
            if !condition.isValuationCondition { condition = .valTempBelow }
        } else {
            selectedId = entry.symbol
            selectedSymbol = entry.symbol
            selectedTitle = entry.name
            selectedMarket = entry.market
            selectedUnit = entry.currency
            if condition.isValuationCondition || condition.isRegimeCondition {
                condition = .above
            }
        }
        searchQuery = ""
        searchHits = []
        Task { await resolveLivePrice(symbol: entry.kind == .valuation ? entry.code : entry.symbol, market: entry.kind == .valuation ? "EVA" : entry.market, fallbackPrice: entry.kind == .valuation ? nil : entry.price) }
    }

    private func resolveLivePrice(symbol: String, market: String, fallbackPrice: Double? = nil) async {
        // 0. 全A市场宽度冰点预警
        if market == "REGIME" || symbol == "all_a_breadth" {
            let b = await Task.detached(priority: .userInitiated) {
                UniverseDB.shared.fetchMarketRegimeHistory(limit: 1).first?.pctAboveMa20
            }.value
            guard !Task.isCancelled, selectedSymbol == symbol else { return }
            selectedId = "all_a_breadth"
            selectedSymbol = "all_a_breadth"
            selectedTitle = "全A站上MA20宽度"
            selectedMarket = "REGIME"
            selectedUnit = "%"
            currentBreadth = b
            currentValue = b
            if !isEditing {
                condition = .regimeBreadthBelow
                thresholdStr = "20.0"
            }
            return
        }

        // 1. 优先识别 57 只指数估值温度标的（ValuationDetailView / DCASimulatorView / Omni-Search 直达）
        if (market == "EVA" || (!isEditing && market == "MACRO" && store.asset(for: symbol) == nil)),
           let evaItem = store.data?.eva.items.first(where: { $0.code.caseInsensitiveCompare(symbol) == .orderedSame }) {
            selectedId = evaItem.code
            selectedSymbol = evaItem.code
            selectedTitle = evaItem.name
            selectedMarket = "EVA"
            selectedUnit = "°"
            let rep = ValuationDCAEngine.analyze(item: evaItem, snapshot: store.data)
            currentValue = rep.temperature
            currentQuantScore = nil
            if !isEditing {
                condition = .valTempBelow
                thresholdStr = rep.temperature > 30.0
                    ? "25.0"
                    : String(format: "%.1f", max(10.0, (rep.temperature - 5.0).rounded()))
            }
            return
        }

        if let dest = store.asset(for: symbol) {
            selectedTitle = dest.title
            selectedUnit = dest.unit
            selectedMarket = "MACRO"
            let val = store.series(for: dest.id).last?.value
            currentValue = val
            currentQuantScore = nil
            if !isEditing, let v = val, !condition.isPctCondition && !condition.isValuationCondition && !condition.isQuantCondition {
                thresholdStr = String(format: "%.\(dest.digits)f", v)
            }
            return
        }
        // 异步补全股票/ETF/全球标的名称、市场、币种、量化评分与 RSI(14)，绝不阻塞主线程
        let symCopy = symbol
        let thresholdAtStart = thresholdStr
        let dbInfo = await Task.detached(priority: .userInitiated) { () -> (title: String, market: String, unit: String, price: Double?, quantScore: Double?, rsi14: Double?, breadth: Double?) in
            let cleanCode = String(symCopy.suffix(6))
            var qScore: Double? = nil
            if let qd = UniverseDB.shared.fetchQuantDeep(code: cleanCode), qd.symbol.caseInsensitiveCompare(symCopy) == .orderedSame || qd.code == symCopy {
                qScore = qd.alphaScore
            } else if let qf = UniverseDB.shared.fetchQuantFactor(code: cleanCode), qf.symbol.caseInsensitiveCompare(symCopy) == .orderedSame || qf.code == symCopy {
                qScore = Double(qf.compositeScore)
            }
            let rsiVal = UniverseDB.shared.fetchKlineBars(symbol: symCopy, limit: 60).rsiSeries(period: 14).last?.value
            let brVal = UniverseDB.shared.fetchMarketRegimeHistory(limit: 1).first?.pctAboveMa20
            if let u = UniverseDB.shared.queryUniverseAssets(market: "ALL", query: symCopy).first(where: { $0.symbol.caseInsensitiveCompare(symCopy) == .orderedSame }) {
                let unit = (u.market == "US" || u.market == "CRYPTO") ? "$" : (u.market == "HK" ? "HK$" : "¥")
                return (u.name, u.market, unit, u.price > 0 ? u.price : nil, qScore ?? (u.barsCount > 0 ? Double(u.trendScore) : nil), rsiVal, brVal)
            }
            if let st = UniverseDB.shared.queryCNStocks(query: symCopy, preset: .hotAmount, sort: .amountDesc, limit: 3).first(where: { $0.symbol.caseInsensitiveCompare(symCopy) == .orderedSame || $0.code == symCopy }) {
                return (st.name, "CN", "¥", st.price > 0 ? st.price : nil, qScore, rsiVal, brVal)
            }
            if let fn = UniverseDB.shared.queryCNFunds(query: symCopy, limit: 3).first(where: { $0.symbol.caseInsensitiveCompare(symCopy) == .orderedSame || $0.code == symCopy }) {
                return (fn.name, "ETF", "¥", fn.price > 0 ? fn.price : nil, qScore, rsiVal, brVal)
            }
            let snap = UniverseDB.shared.fetchCNStockPriceSnapshot(symbolOrCode: symCopy)
            return ("", market, "¥", snap?.price, qScore, rsiVal, brVal)
        }.value

        guard !Task.isCancelled, selectedSymbol == symbol else { return }
        if selectedTitle.isEmpty && !dbInfo.title.isEmpty { selectedTitle = dbInfo.title }
        if !dbInfo.market.isEmpty && (selectedMarket == "MACRO" || selectedMarket.isEmpty) { selectedMarket = dbInfo.market }
        if selectedUnit.isEmpty && !dbInfo.unit.isEmpty { selectedUnit = dbInfo.unit }
        currentQuantScore = dbInfo.quantScore
        currentRsi14 = dbInfo.rsi14
        currentBreadth = dbInfo.breadth

        let targetMarket = selectedMarket.isEmpty ? market : selectedMarket
        await store.refreshLiveBatchQuotes(symbols: [(symbol, targetMarket)], force: true)
        guard !Task.isCancelled, selectedSymbol == symbol else { return }
        if let live = store.liveQuote(for: symbol) {
            currentValue = live.price
        } else if let fp = fallbackPrice, fp > 0 {
            currentValue = fp
        } else if let dp = dbInfo.price, dp > 0 {
            currentValue = dp
        }
        if !isEditing, thresholdStr == thresholdAtStart, let v = currentValue, !condition.isPctCondition && !condition.isValuationCondition && !condition.isQuantCondition && !condition.isRsiCondition && !condition.isRegimeCondition {
            thresholdStr = String(format: selectedMarket == "ETF" ? "%.3f" : "%.2f", v)
        }
    }

    private func applyQuickOffset(_ pct: Double) {
        RadarHaptics.selection()
        if condition.isPctCondition {
            thresholdStr = String(format: "%.1f", abs(pct * 100.0))
            return
        }
        guard let cur = currentValue, cur.isFinite else { return }
        let nextVal = pct == 0 ? cur : cur * (1.0 + pct)
        thresholdStr = String(format: selectedMarket == "ETF" ? "%.3f" : "%.2f", nextVal)
    }

    private var currentMetricLabelText: String {
        if condition.isValuationCondition { return "当前估值温度" }
        if condition.isQuantCondition { return "当前量化分" }
        if condition.isRsiCondition { return "当前 RSI(14)" }
        if condition.isRegimeCondition { return "当前全A宽度" }
        return "参考现值"
    }

    private var currentMetricValueText: String {
        if condition.isValuationCondition {
            return currentValue.map { "\(Fmt.num($0, digits: 1))°" } ?? "—"
        }
        if condition.isQuantCondition {
            return currentQuantScore.map { "\(Fmt.num($0, digits: 0))分" } ?? "—"
        }
        if condition.isRsiCondition {
            return currentRsi14.map { Fmt.num($0, digits: 1) } ?? "—"
        }
        if condition.isRegimeCondition {
            return currentBreadth.map { "\(Fmt.num($0, digits: 1))%" } ?? "—"
        }
        return Fmt.num(currentValue, digits: selectedMarket == "ETF" ? 3 : 2) + selectedUnit
    }

    private var availableConditions: [AlertCondition] {
        AlertCondition.allCases.filter { choice in
            if choice.isRegimeCondition { return true }
            if selectedMarket == "REGIME" { return false }
            if selectedMarket == "EVA" { return choice.isValuationCondition }
            return !choice.isValuationCondition
        }
    }

    private var thresholdValue: Double? {
        let normalized = thresholdStr.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value.isFinite else { return nil }
        return value
    }

    private var ruleWarning: String? {
        guard !selectedId.isEmpty else { return "请先选择监控标的。" }
        guard let value = thresholdValue else { return "请输入有效的触发阈值。" }
        if condition.isValuationCondition != (selectedMarket == "EVA") { return "估值条件仅适用于估值指数，请切换标的或条件。" }
        if condition.isRegimeCondition != (selectedMarket == "REGIME") { return "全 A 宽度使用独立规则，切换条件前请先选择其他标的。" }
        if condition.isRsiCondition && currentRsi14 == nil { return "暂无该标的的 RSI 数据，请选择有日线记录的标的。" }
        if condition.isQuantCondition && currentQuantScore == nil { return "暂无该标的的量化评分，请切换条件。" }
        if condition.isValuationCondition || condition.isRegimeCondition || condition.isRsiCondition || condition.isQuantCondition {
            if !(0...100).contains(value) { return "温度、评分、RSI 和宽度阈值须在 0 至 100 之间。" }
        } else {
            if selectedMarket == "CRYPTO" || selectedMarket == "FUT" { return "该市场未接入实时预警，请选择有数据的评分或 RSI 条件。" }
            if condition.isPctCondition && value <= 0 { return "涨跌幅请填写大于零的幅度，方向由触发条件决定。" }
            if selectedMarket != "MACRO" && value <= 0 { return "价格须大于零。" }
        }
        return nil
    }

    private var thresholdFieldTitle: String {
        if condition.isPctCondition { return "日涨跌幅阈值 (%)" }
        if condition.isValuationCondition { return "估值温度阈值 (0–100°)" }
        if condition.isQuantCondition { return "量化评分阈值 (0–100分)" }
        if condition.isRsiCondition { return "Wilder RSI(14) 阈值 (0–100)" }
        if condition.isRegimeCondition { return "全A站上MA20比例阈值 (%)" }
        return "目标价格/数值 (\(selectedUnit.isEmpty ? "数值" : selectedUnit))"
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    // 1. 全市场拼音选标器
                    VStack(alignment: .leading, spacing: 9) {
                        Text("选择监控标的（支持全市场 A股/ETF/全球/宏观）")
                            .font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)

                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                            TextField("输入代码或拼音缩写（如 zjky、黄金、510300）", text: $searchQuery)
                                .font(.system(size: 13.5)).foregroundStyle(theme.ink)
                                .autocorrectionDisabled().textInputAutocapitalization(.never)
                            if !searchQuery.isEmpty {
                                Button { searchQuery = ""; searchHits = [] } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted)
                                }
                            }
                        }
                        .padding(.horizontal, 11).padding(.vertical, 9)
                        .liquidGlassInset(cornerRadius: 11)

                        if !searchHits.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(Array(searchHits.prefix(8).enumerated()), id: \.element.id) { idx, hit in
                                    Button { selectEntry(hit) } label: {
                                        HStack {
                                            Text(hit.kind.badgeText)
                                                .font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.accent)
                                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                                .background(Capsule().fill(theme.accent.opacity(0.14)))
                                            Text(hit.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                                            Text(hit.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                            Spacer()
                                            if hit.price > 0 {
                                                Text("\(hit.currency)\(Fmt.num(hit.price, digits: 2))")
                                                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                            }
                                        }
                                        .padding(.vertical, 8).padding(.horizontal, 6)
                                        .contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                    if idx < min(searchHits.count, 8) - 1 { Divider().overlay(theme.hairline) }
                                }
                            }
                            .padding(.horizontal, 6)
                            .liquidGlassInset(cornerRadius: 11)
                        }

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("已选标的：\(selectedTitle.isEmpty ? selectedId : selectedTitle)")
                                    .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.accent)
                                Text("\(selectedSymbol) · \(selectedMarket)")
                                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(currentMetricLabelText)
                                    .font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                                Text(currentMetricValueText)
                                    .font(.system(size: 15, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                            }
                        }
                        .padding(10)
                        .liquidGlassInset(cornerRadius: 11)
                    }
                    .radarCard(padding: 13)

                    // 2. 触发条件与阈值
                    VStack(alignment: .leading, spacing: 11) {
                        Text("触发条件与阈值").font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)
                        if selectedMarket == "REGIME" {
                            Text("全 A 宽度使用日线数据。需要其他条件时，请在上方选择标的。")
                                .font(.caption).foregroundStyle(theme.inkSecondary)
                        }

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                            ForEach(availableConditions) { c in
                                let active = condition == c
                                Button {
                                    RadarHaptics.selection()
                                    condition = c
                                    if c.isPctCondition {
                                        thresholdStr = "5.0"
                                    } else if c == .valTempBelow {
                                        thresholdStr = "25.0"
                                    } else if c == .valTempAbove {
                                        thresholdStr = "75.0"
                                    } else if c == .quantScoreAbove {
                                        thresholdStr = "78"
                                    } else if c == .rsiOversold {
                                        thresholdStr = "30"
                                    } else if c == .rsiOverbought {
                                        thresholdStr = "75"
                                    } else if c == .regimeBreadthBelow {
                                        selectedId = "all_a_breadth"
                                        selectedSymbol = "all_a_breadth"
                                        selectedTitle = "全A站上MA20宽度"
                                        selectedMarket = "REGIME"
                                        selectedUnit = "%"
                                        thresholdStr = "20.0"
                                        Task { await resolveLivePrice(symbol: "all_a_breadth", market: "REGIME") }
                                    } else if let cur = currentValue {
                                        thresholdStr = String(format: selectedMarket == "ETF" ? "%.3f" : "%.2f", cur)
                                    }
                                } label: {
                                    Text(c.label)
                                        .font(.system(size: 11.5, weight: active ? .bold : .medium))
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .lineLimit(1).minimumScaleFactor(0.8)
                                        .frame(maxWidth: .infinity).padding(.vertical, 8.5)
                                        .background(RoundedRectangle(cornerRadius: 10).fill(active ? theme.accent : theme.cardSecondary))
                                }.buttonStyle(.plain)
                            }
                        }

                        HStack {
                            Text(thresholdFieldTitle)
                                .font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            TextField("输入数字", text: $thresholdStr)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .font(.system(size: 16, weight: .bold, design: .monospaced))
                                .frame(width: 130)
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .liquidGlassInset(cornerRadius: 9)
                        }

                        // 快捷偏移按钮
                        HStack(spacing: 6) {
                            if condition.isValuationCondition {
                                quickChip("15°") { RadarHaptics.selection(); thresholdStr = "15.0" }
                                quickChip("25°") { RadarHaptics.selection(); thresholdStr = "25.0" }
                                quickChip("35°") { RadarHaptics.selection(); thresholdStr = "35.0" }
                                quickChip("70°") { RadarHaptics.selection(); thresholdStr = "70.0" }
                                quickChip("80°") { RadarHaptics.selection(); thresholdStr = "80.0" }
                            } else if condition.isQuantCondition {
                                quickChip("70分") { RadarHaptics.selection(); thresholdStr = "70" }
                                quickChip("75分") { RadarHaptics.selection(); thresholdStr = "75" }
                                quickChip("80分") { RadarHaptics.selection(); thresholdStr = "80" }
                                quickChip("85分") { RadarHaptics.selection(); thresholdStr = "85" }
                            } else if condition == .rsiOversold {
                                quickChip("20") { RadarHaptics.selection(); thresholdStr = "20" }
                                quickChip("25") { RadarHaptics.selection(); thresholdStr = "25" }
                                quickChip("30") { RadarHaptics.selection(); thresholdStr = "30" }
                                quickChip("35") { RadarHaptics.selection(); thresholdStr = "35" }
                            } else if condition == .rsiOverbought {
                                quickChip("65") { RadarHaptics.selection(); thresholdStr = "65" }
                                quickChip("70") { RadarHaptics.selection(); thresholdStr = "70" }
                                quickChip("75") { RadarHaptics.selection(); thresholdStr = "75" }
                                quickChip("80") { RadarHaptics.selection(); thresholdStr = "80" }
                            } else if condition.isRegimeCondition {
                                quickChip("15%") { RadarHaptics.selection(); thresholdStr = "15.0" }
                                quickChip("20%") { RadarHaptics.selection(); thresholdStr = "20.0" }
                                quickChip("25%") { RadarHaptics.selection(); thresholdStr = "25.0" }
                                quickChip("30%") { RadarHaptics.selection(); thresholdStr = "30.0" }
                            } else if condition.isPctCondition {
                                quickChip("3%") { applyQuickOffset(0.03) }
                                quickChip("5%") { applyQuickOffset(0.05) }
                                quickChip("7%") { applyQuickOffset(0.07) }
                                quickChip("9.5%") { applyQuickOffset(0.095) }
                            } else {
                                quickChip("-10%") { applyQuickOffset(-0.10) }
                                quickChip("-5%") { applyQuickOffset(-0.05) }
                                quickChip("-3%") { applyQuickOffset(-0.03) }
                                quickChip("现值") { applyQuickOffset(0) }
                                quickChip("+3%") { applyQuickOffset(0.03) }
                                quickChip("+5%") { applyQuickOffset(0.05) }
                                quickChip("+10%") { applyQuickOffset(0.10) }
                            }
                        }

                        TextField("备注提醒策略（如：跌破前低分批加仓）", text: $note)
                            .font(.system(size: 13.5))
                            .padding(10)
                            .liquidGlassInset(cornerRadius: 10)

                        // 冷却间隔
                        HStack(spacing: 6) {
                            Text("重复提醒间隔").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            ForEach([(0, "仅一次"), (60, "1小时"), (240, "4小时"), (1440, "每日")], id: \.0) { mins, lbl in
                                let active = cooldownMinutes == mins
                                Button {
                                    RadarHaptics.selection()
                                    cooldownMinutes = mins
                                } label: {
                                    Text(lbl)
                                        .font(.system(size: 10.5, weight: active ? .bold : .medium))
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .padding(.horizontal, 8.5).padding(.vertical, 5)
                                        .background(Capsule().fill(active ? theme.blue : theme.cardSecondary))
                                }.buttonStyle(.plain)
                            }
                        }

                        if isEditing {
                            Toggle("启用该预警规则", isOn: $enabled).tint(theme.accent)
                        }
                    }
                    .radarCard(padding: 13)

                    if let warning = ruleWarning {
                        Text(warning).font(.caption).foregroundStyle(theme.orange)
                    }
                    Button {
                        guard ruleWarning == nil, let val = thresholdValue else { return }
                        let titleFinal = selectedTitle.isEmpty ? (store.asset(for: selectedId)?.title ?? selectedId) : selectedTitle
                        if let existing = editingAlert {
                            let updated = PriceAlert(
                                id: existing.id, assetId: selectedId, assetTitle: titleFinal,
                                unit: selectedUnit, condition: condition, threshold: val,
                                enabled: enabled, note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                                market: selectedMarket, symbol: selectedSymbol, createdAt: existing.createdAt,
                                cooldownMinutes: cooldownMinutes, lastTriggeredAt: existing.lastTriggeredAt, triggerCount: existing.triggerCount
                            )
                            store.updateAlert(updated)
                        } else {
                            store.addAlert(PriceAlert(
                                assetId: selectedId, assetTitle: titleFinal,
                                unit: selectedUnit, condition: condition, threshold: val,
                                enabled: true, note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                                market: selectedMarket, symbol: selectedSymbol, createdAt: UserDataVault.isoNow(),
                                cooldownMinutes: cooldownMinutes
                            ))
                        }
                        RadarHaptics.medium()
                        dismiss()
                    } label: {
                        Text(isEditing ? "保存修改" : "添加至智能预警中心")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 13).fill(theme.accent))
                    }
                    .buttonStyle(ScalePressStyle())
                    .disabled(ruleWarning != nil)
                    .opacity(ruleWarning == nil ? 1 : 0.55)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AmbientCanvasBackground())
            .navigationTitle(isEditing ? "修改智能预警" : "新建智能预警")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
            }
            .marketTask(id: [searchQuery, String(store.data?.eva.items.count ?? 0)]) {
                let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !q.isEmpty else { searchHits = []; return }
                try? await Task.sleep(nanoseconds: 110_000_000)
                guard !Task.isCancelled else { return }
                let evaSnap = store.data?.eva.items ?? []
                let hits = await Task.detached(priority: .userInitiated) {
                    PinyinSearchEngine.shared.search(query: q, evaItems: evaSnap, tradableOnly: false, limit: 16)
                        .filter { $0.kind != .chapter && $0.kind != .crisis && $0.kind != .industry }
                }.value
                guard !Task.isCancelled else { return }
                searchHits = hits
            }
            .task {
                guard !didInit else { return }
                didInit = true
                await resolveLivePrice(symbol: selectedSymbol, market: selectedMarket)
            }
        }
    }

    private func quickChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(theme.accent.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}

