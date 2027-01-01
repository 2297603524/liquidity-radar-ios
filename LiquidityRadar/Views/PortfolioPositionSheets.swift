import SwiftUI

// MARK: - 持仓调仓面板（加仓 / 减仓 / 直接修改股数成本 / 删除）

struct EditPositionSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let position: PortfolioPosition
    let currentPrice: Double
    var currentFxRate: Double = 1.0

    @State private var accountError = ""
    @State private var mode: Int = 0 // 0=加仓, 1=减仓, 2=直接编辑
    @State private var sharesStr: String = ""
    @State private var priceStr: String = ""
    @State private var feeStr: String = "0"
    @State private var noteStr: String = ""

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(position.name) (\(position.symbol))").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.ink)
                        Text("当前持仓 \(Fmt.num(position.shares, digits: 4)) 股 · 成本 \(Fmt.num(position.costPrice, digits: 3)) · 现价 \(currentPrice > 0 ? Fmt.num(currentPrice, digits: 3) : "暂无行情")")
                            .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }.radarCard(padding: 12)

                    FluidSegmentedBar(options: [(0, "加仓买入"), (1, "减仓卖出"), (2, "直接修改")], selection: $mode)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(mode == 0 ? "加仓股数/份数" : (mode == 1 ? "减仓股数/份数" : "总持仓股数/份数"))
                                .font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            TextField("100", text: $sharesStr).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .font(.system(size: 15, weight: .bold, design: .monospaced)).frame(width: 130).padding(8)
                                .liquidGlassInset(cornerRadius: 9)
                        }
                        HStack {
                            Text(mode == 2 ? "持仓成本价" : "本次成交价")
                                .font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            TextField("0", text: $priceStr).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .font(.system(size: 15, weight: .bold, design: .monospaced)).frame(width: 130).padding(8)
                                .liquidGlassInset(cornerRadius: 9)
                        }
                        if mode != 2 {
                            HStack {
                                Text("交易手续费（折合人民币）")
                                    .font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                                Spacer()
                                TextField("0", text: $feeStr).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                    .font(.system(size: 15, weight: .bold, design: .monospaced)).frame(width: 130).padding(8)
                                    .liquidGlassInset(cornerRadius: 9)
                            }
                        }
                        if mode == 2 {
                            TextField("持仓备注（可选）", text: $noteStr)
                                .font(.system(size: 13.5)).padding(9).liquidGlassInset(cornerRadius: 9)
                        }
                    }.radarCard(padding: 13)

                    if !accountError.isEmpty { Text(accountError).font(.caption).foregroundStyle(theme.rawRed) }
                    let book = PortfolioLedgerStore.shared
                    Text(mode == 2 ? "更正持仓不会收付现金。实际交易请使用买入或卖出。" :
                        "可用 ¥\(Fmt.num(book.balance.yuan, digits: 2)) · 结算汇率 \(Fmt.num(currentFxRate, digits: 4))")
                        .font(.caption).foregroundStyle(theme.inkSecondary)
                    if mode != 2, let shares = Double(sharesStr), let price = Double(priceStr),
                       let fee = Double(feeStr.isEmpty ? "0" : feeStr),
                       let change = LedgerCashEntry.settlement(isBuy: mode == 0, shares: shares, price: price,
                                                               rate: currentFxRate, fee: fee) {
                        Text("预计现金变动 \(Fmt.signed(Double(change) / 100, digits: 2, suffix: " 元"))")
                            .font(.subheadline.bold().monospacedDigit()).foregroundStyle(theme.accent)
                    }
                    Button {
                        guard let sh = Double(sharesStr), let px = Double(priceStr), sh > 0, px > 0 else {
                            accountError = "请填写有效的股数和价格"
                            return
                        }
                        if mode == 2 {
                            guard book.updatePosition(id: position.id, shares: sh, costPrice: px, note: noteStr)
                            else { accountError = book.failure; return }
                            store.showToast("已更正持仓，现金不变")
                        } else {
                            guard let fee = Double(feeStr.isEmpty ? "0" : feeStr), fee >= 0 else {
                                accountError = "请核对手续费"
                                return
                            }
                            guard book.adjustPosition(id: position.id, isBuy: mode == 0, deltaShares: sh,
                                                      tradePrice: px, feeCny: fee, fxRate: currentFxRate)
                            else { accountError = book.failure; return }
                            store.showToast("成交与现金已入账")
                        }
                        RadarHaptics.medium()
                        dismiss()
                    } label: {
                        Text(mode == 0 ? "确认加仓（自动摊薄成本并记流水）" : (mode == 1 ? "确认卖出（自动核算已实现盈亏）" : "保存持仓修改"))
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 13).fill(theme.accent))
                    }.buttonStyle(ScalePressStyle())

                    Button("填入全部可卖数量") {
                        mode = 1
                        sharesStr = String(position.shares)
                    }.foregroundStyle(theme.accent)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AmbientCanvasBackground())
            .navigationTitle("持仓调仓")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("取消") { dismiss() } } }
            .onAppear {
                sharesStr = mode == 2 ? String(position.shares) : "100"
                priceStr = currentPrice > 0 ? String(currentPrice) : ""
                noteStr = position.note
            }
            .onChange(of: mode) { newMode in
                accountError = ""
                if newMode == 2 {
                    sharesStr = String(position.shares)
                    priceStr = String(position.costPrice)
                } else {
                    if newMode != 1 || Double(sharesStr) != position.shares { sharesStr = "100" }
                    priceStr = currentPrice > 0 ? String(currentPrice) : ""
                }
            }
        }
    }
}

// MARK: - 新增持仓 Sheet（支持拼音首字母秒搜如 zjky + 自动拉实时价预填）

struct AddPositionSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var initialSymbol: String? = nil

    @State private var search: String = ""
    @State private var hits: [OmniSearchEntry] = []
    @State private var selectedSymbol: String = "sh600519"
    @State private var selectedName: String = "贵州茅台"
    @State private var selectedMarket: String = "CN"
    @State private var sharesStr: String = "100"
    @State private var costStr: String = ""
    @State private var didResolveSymbol = false
    @State private var noteStr: String = ""
    @State private var opening = false
    @State private var feeText = ""
    @State private var accountError = ""
    private var rate: Double {
        let usd = store.series(for: "usdcnh").last?.value ?? 7.20
        switch selectedMarket {
        case "US", "CRYPTO": return usd
        case "HK": return usd / 7.78
        case "FUT": return selectedSymbol.hasSuffix("0") ? 1 : usd
        default: return 1
        }
    }
    @FocusState private var isSearchFocused: Bool

    private var previewAmount: Double {
        (Double(sharesStr) ?? 0) * (Double(costStr) ?? 0)
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 13) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").font(.system(size: 13.5)).foregroundStyle(theme.accent)
                        TextField("输入代码或拼音缩写（如 zjky、gzmt、510300、nvda）", text: $search)
                            .font(.system(size: 14)).foregroundStyle(theme.ink)
                            .autocorrectionDisabled().textInputAutocapitalization(.never)
                            .focused($isSearchFocused)
                        if !search.isEmpty {
                            Button { search = ""; hits = [] } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) }
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .liquidGlassInset(cornerRadius: 12)

                    if !hits.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(hits.prefix(8).enumerated()), id: \.element.id) { idx, m in
                                Button {
                                    RadarHaptics.selection()
                                    didResolveSymbol = true
                                    costStr = ""
                                    selectedSymbol = m.symbol
                                    selectedName = m.name
                                    selectedMarket = m.market
                                    search = ""
                                    hits = []
                                    Task {
                                        await store.refreshLiveBatchQuotes(symbols: [(m.symbol, m.market)], force: true)
                                        let px = store.liveQuote(for: m.symbol)?.price ?? m.price
                                        if selectedSymbol == m.symbol, costStr.isEmpty, px > 0 {
                                            costStr = String(format: m.market == "ETF" ? "%.3f" : "%.2f", px)
                                        }
                                    }
                                } label: {
                                    HStack {
                                        Text(m.kind.badgeText).font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.accent)
                                            .padding(.horizontal, 5).padding(.vertical, 1.5).background(Capsule().fill(theme.accent.opacity(0.14)))
                                        Text(m.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                                        Text(m.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                        Spacer()
                                        if m.price > 0 {
                                            Text("\(m.currency)\(Fmt.num(m.price, digits: 2))").font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                        }
                                    }
                                    .padding(.vertical, 8).padding(.horizontal, 8)
                                    .contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                if idx < min(hits.count, 8) - 1 { Divider().overlay(theme.hairline) }
                            }
                        }
                        .liquidGlassInset(cornerRadius: 11)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("已选：\(selectedName) (\(selectedSymbol) · \(selectedMarket))")
                                .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.accent)
                            Spacer()
                        }
                        HStack {
                            Text("持仓股数/份数").font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            TextField("100", text: $sharesStr).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .font(.system(size: 14.5, weight: .bold, design: .monospaced)).frame(width: 130).padding(8)
                                .liquidGlassInset(cornerRadius: 9)
                        }
                        HStack {
                            Text("买入均价").font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            TextField("100", text: $costStr).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .font(.system(size: 14.5, weight: .bold, design: .monospaced)).frame(width: 130).padding(8)
                                .liquidGlassInset(cornerRadius: 9)
                        }
                        Toggle("期初持仓 · 不扣现金", isOn: $opening)
                            .font(.subheadline).tint(theme.accent)
                        if !opening {
                            TextField("手续费（人民币，默认 0）", text: $feeText).keyboardType(.decimalPad)
                            Text("可用 ¥\(Fmt.num(PortfolioLedgerStore.shared.balance.yuan, digits: 2)) · 折算汇率 \(Fmt.num(rate, digits: 4))")
                                .font(.caption).foregroundStyle(theme.inkMuted)
                        }
                        HStack {
                            Text(opening ? "期初成本（元）" : "预计扣款（元）").font(.caption).foregroundStyle(theme.inkMuted)
                            Spacer()
                            Text(Fmt.num(previewAmount * rate + (opening ? 0 : Double(feeText) ?? 0), digits: 2))
                                .font(.system(size: 14, weight: .heavy, design: .monospaced)).foregroundStyle(theme.ink)
                        }
                        TextField("备注（可选，如：中长线底仓）", text: $noteStr)
                            .font(.system(size: 13)).padding(9).liquidGlassInset(cornerRadius: 9)
                    }.radarCard()

                    if !accountError.isEmpty { Text(accountError).font(.caption).foregroundStyle(theme.rawRed) }
                    Button {
                        let book = PortfolioLedgerStore.shared
                        guard let sh = Double(sharesStr), let cs = Double(costStr),
                              let fee = Double(opening || feeText.isEmpty ? "0" : feeText), fee >= 0 else {
                            accountError = "请核对股数、价格和费用"
                            return
                        }
                        guard book.quickAdd(symbol: selectedSymbol, name: selectedName, market: selectedMarket,
                                            cost: cs, shares: sh, note: noteStr, feeCny: fee, fxRate: rate, opening: opening)
                        else { accountError = book.failure; return }
                        store.showToast(opening ? "已录入期初持仓" : "持仓与现金已入账")
                        RadarHaptics.medium()
                        dismiss()
                    } label: {
                        Text(opening ? "保存期初持仓" : "确认买入并扣款")
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 13).fill(theme.accent))
                    }.buttonStyle(ScalePressStyle())
                }.padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AmbientCanvasBackground())
            .navigationTitle("新增持仓")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("取消") { dismiss() } } }
            .marketTask(id: search) {
                let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !q.isEmpty else { hits = []; return }
                let res = await Task.detached(priority: .userInitiated) {
                    PinyinSearchEngine.shared.search(query: q, tradableOnly: true, limit: 10)
                }.value
                guard !Task.isCancelled else { return }
                hits = res
            }
            .onAppear {
                if initialSymbol == nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { isSearchFocused = true }
                }
            }
            .marketTask(id: 0) {
                guard !didResolveSymbol, let sym = initialSymbol, !sym.isEmpty else { return }
                let resolved = await Task.detached(priority: .userInitiated) { () -> (symbol: String, name: String, market: String, price: Double)? in
                    if let hit = UniverseDB.shared.queryUniverseAssets(market: "ALL", query: sym).first(where: { $0.symbol.caseInsensitiveCompare(sym) == .orderedSame }) {
                        return (hit.symbol, hit.name, hit.market, hit.price)
                    }
                    if let st = UniverseDB.shared.queryCNStocks(query: sym, preset: .hotAmount, sort: .amountDesc, limit: 3).first(where: { $0.symbol.caseInsensitiveCompare(sym) == .orderedSame || $0.code == sym }) {
                        return (st.symbol, st.name, "CN", st.price)
                    }
                    if let fn = UniverseDB.shared.queryCNFunds(query: sym, limit: 3).first(where: { $0.symbol.caseInsensitiveCompare(sym) == .orderedSame || $0.code == sym }) {
                        return (fn.symbol, fn.name, "ETF", fn.price)
                    }
                    return nil
                }.value
                guard !Task.isCancelled, !didResolveSymbol, let r = resolved else { return }
                didResolveSymbol = true
                selectedSymbol = r.symbol
                selectedName = r.name
                selectedMarket = r.market
                let livePx = store.liveQuote(for: r.symbol)?.price ?? r.price
                if costStr.isEmpty, livePx > 0 {
                    costStr = String(format: r.market == "ETF" ? "%.3f" : "%.2f", livePx)
                }
            }
        }
    }
}
