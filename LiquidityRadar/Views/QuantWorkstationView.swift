import SwiftUI

// MARK: - 3. 宏观周期时钟 & 2021-2026 历史同象限大类资产胜率矩阵

struct MacroClockView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    var initialRegime: String = ""
    var hidesDock: Bool = true

    @State private var selectedRegime: String = ""
    @State private var drillTarget: DrillDownTarget? = nil
    @State private var didInit: Bool = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 15) {
                if let rs = store.data?.quant?.regimeStats {
                    // 1. GLI × CLI 流动性四象限坐标时钟
                    VStack(alignment: .leading, spacing: 11) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("GLI × CLI 流动性周期四象限时钟").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text("横轴 CLI 中国流动性 (\(Fmt.num(rs.clockX, digits: 1))) · 纵轴 GLI 全球流动性 (\(Fmt.num(rs.clockY, digits: 1)))")
                                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            Text(rs.currentRegime).font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 9).padding(.vertical, 4).background(Capsule().fill(theme.accent.opacity(0.16)))
                        }

                        quadrantCanvas(x: rs.clockX, y: rs.clockY)
                            .frame(height: 195)

                        Text(rs.advice)
                            .font(.system(size: 12.5)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 11).fill(theme.cardSecondary.opacity(0.75)))
                    }.radarCard(highlight: true)

                    // 2. 历史同象限 60 日大类资产实测收益率与胜率榜
                    let activeRegName = selectedRegime.isEmpty ? rs.currentRegime : selectedRegime
                    VStack(alignment: .leading, spacing: 11) {
                        SectionHeaderRow(title: "历史同象限 60日胜率实测", trailing: "2021–2026 真数据回测")

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 7) {
                                ForEach(rs.regimes) { reg in
                                    let active = reg.regime == activeRegName
                                    Button {
                                        RadarHaptics.selection()
                                        selectedRegime = reg.regime
                                    } label: {
                                        HStack(spacing: 4) {
                                            if reg.isCurrent { Circle().fill(active ? theme.onAccent : theme.accent).frame(width: 6, height: 6) }
                                            Text("\(reg.regime) (\(reg.days)日)").font(.system(size: 11.5, weight: .bold))
                                        }
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .padding(.horizontal, 11).padding(.vertical, 6.5)
                                        .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                                    }
                                }
                            }
                        }

                        if let bucket = rs.regimes.first(where: { $0.regime == activeRegName }) {
                            VStack(spacing: 9) {
                                ForEach(bucket.assets) { a in
                                    let col = a.avgRet60d >= 0 ? theme.upRed : theme.downGreen
                                    Button {
                                        RadarHaptics.light()
                                        drillTarget = .macroClockAsset(assetName: a.name, assetId: clockAssetId(a.id), regimes: rs.regimes)
                                    } label: {
                                        HStack(spacing: 10) {
                                            Text(a.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink).frame(width: 64, alignment: .leading)
                                            ProgressBarSlim(ratio: a.winRate / 100.0, color: a.winRate >= 60 ? theme.rawGreen : (a.winRate <= 40 ? theme.rawRed : theme.accent))
                                                .frame(height: 6.5)
                                            Text("胜率 \(Fmt.num(a.winRate, digits: 0))%")
                                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary).frame(width: 64, alignment: .trailing)
                                            Text(Fmt.signed(a.avgRet60d, digits: 1, suffix: "%"))
                                                .font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(col).frame(width: 56, alignment: .trailing)
                                            Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted.opacity(0.6))
                                        }
                                        .contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                }
                            }.radarCard(padding: 13)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("宏观周期与历史胜率")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear { if !didInit { didInit = true; selectedRegime = initialRegime } }
        .sheet(item: $drillTarget) { target in
            DrillDownSheetView(target: target)
                .environmentObject(store)
                .environmentObject(router)
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .liquidGlassSheetBackdrop()
        }
    }

    private func clockAssetId(_ raw: String) -> String? {
        store.asset(for: raw) != nil ? raw : nil
    }

    private func quadrantCanvas(x: Double, y: Double) -> some View {
        let nx = min(max(x / 100.0, 0.05), 0.95)
        let ny = 1.0 - min(max(y / 100.0, 0.05), 0.95)
        return ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.cardSecondary.opacity(0.6))
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    quadBox("外宽内紧", theme.blue.opacity(0.10))
                    quadBox("全球共振宽松", theme.rawGreen.opacity(0.13))
                }
                HStack(spacing: 0) {
                    quadBox("双重收紧", theme.rawRed.opacity(0.12))
                    quadBox("外紧内宽", theme.accent.opacity(0.13))
                }
            }.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Canvas { ctx, size in
                let w = size.width, h = size.height
                var p = Path()
                p.move(to: CGPoint(x: w / 2, y: 0)); p.addLine(to: CGPoint(x: w / 2, y: h))
                p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2))
                ctx.stroke(p, with: .color(theme.hairline), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                let cx = w * CGFloat(nx), cy = h * CGFloat(ny)
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 15, y: cy - 15, width: 30, height: 30)), with: .color(theme.accent.opacity(0.28)))
                let dot = Path(ellipseIn: CGRect(x: cx - 6, y: cy - 6, width: 12, height: 12))
                ctx.fill(dot, with: .color(theme.accent))
                ctx.stroke(dot, with: .color(.white), lineWidth: 2)
            }
        }
    }

    private func quadBox(_ title: String, _ fill: Color) -> some View {
        ZStack {
            fill
            Text(title).font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.inkSecondary.opacity(0.85))
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 4. 机构投研百科手册（离线内置 24 章实战框架）

struct PlaybookView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    var initialCat: String = "全部"
    var hidesDock: Bool = true

    @State private var selectedCat: String = "全部"
    @State private var query: String = ""
    @State private var didInit: Bool = false
    @State private var dbChapters: [PlaybookChapter] = []

    private var chapters: [PlaybookChapter] {
        dbChapters.isEmpty ? (store.data?.quant?.playbook ?? []) : dbChapters
    }

    private var categories: [String] {
        var out = ["全部"]
        for c in chapters { if !out.contains(c.cat) { out.append(c.cat) } }
        return out
    }

    private var filtered: [PlaybookChapter] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return chapters.filter { ch in
            (selectedCat == "全部" || ch.cat == selectedCat) &&
            (q.isEmpty || ch.title.lowercased().contains(q) || ch.summary.lowercased().contains(q) || ch.keyRule.lowercased().contains(q))
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13.5)).foregroundStyle(theme.inkMuted)
                    TextField("搜索 60 章宏观、估值、量化与行为金融框架（如 DCF、海龟、ERP）", text: $query)
                        .font(.system(size: 13.5)).foregroundStyle(theme.ink)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) } }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .liquidGlassInset(cornerRadius: 13)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(categories, id: \.self) { cat in
                            let active = selectedCat == cat
                            Button {
                                RadarHaptics.selection()
                                selectedCat = cat
                            } label: {
                                Text(cat).font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 12).padding(.vertical, 6.5)
                                    .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                            }
                        }
                    }
                }

                if filtered.isEmpty {
                    RadarEmptyStateView(
                        icon: "book.closed",
                        title: "没有匹配的投研章节",
                        message: "可清空搜索关键词或切换至「全部」分类浏览 60 章完整机构投研框架。",
                        primaryTitle: "查看全部 60 章",
                        primaryAction: { query = ""; selectedCat = "全部" }
                    )
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(filtered) { ch in
                            Button {
                                router.push(.playbookDetail(id: ch.id))
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(ch.cat).font(.system(size: 10, weight: .bold)).foregroundStyle(theme.accent)
                                            .padding(.horizontal, 7).padding(.vertical, 2.5).background(Capsule().fill(theme.accent.opacity(0.15)))
                                        Spacer()
                                        Text(ch.id.uppercased()).font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                        Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkMuted.opacity(0.65))
                                    }
                                    Text(ch.title).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
                                    Text(ch.summary).font(.system(size: 13)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary).multilineTextAlignment(.leading).lineLimit(3)
                                    HStack(alignment: .top, spacing: 6) {
                                        Image(systemName: "lightbulb.fill").font(.system(size: 11.5)).foregroundStyle(theme.accent).padding(.top, 2)
                                        Text(ch.keyRule).font(.system(size: 12, weight: .semibold)).lineSpacing(3).foregroundStyle(theme.ink).multilineTextAlignment(.leading).lineLimit(2)
                                    }
                                    .padding(9)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(theme.accent.opacity(0.09)))
                                }.radarCard(padding: 14)
                            }.buttonStyle(ScalePressStyle())
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("机构量化投研手册")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear { if !didInit { didInit = true; selectedCat = initialCat } }
        .marketTask(id: 0) {
            guard dbChapters.isEmpty else { return }
            let fetched = await Task.detached(priority: .userInitiated) {
                UniverseDB.shared.fetchResearchChapters()
            }.value
            guard !Task.isCancelled else { return }
            dbChapters = fetched
        }
    }
}
