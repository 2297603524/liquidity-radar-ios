import SwiftUI

struct ValuationView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    @State private var query: String = ""
    @State private var zoneFilter: String = "all"
    @State private var sortMode: Int = 0
    @State private var viewMode: Int = 0 // 0=热力矩阵, 1=详细列表

    private func filteredItems(_ items: [EvaItem]) -> [EvaItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = items.filter { it in
            let matchZone = (zoneFilter == "all") || (it.zone == zoneFilter)
            let matchQ = q.isEmpty || it.name.lowercased().contains(q) || it.code.lowercased().contains(q)
            return matchZone && matchQ
        }
        switch sortMode {
        case 1:  return base.sorted { $0.pbPct < $1.pbPct }
        case 2:  return base.sorted { $0.div > $1.div }
        case 3:  return base.sorted { $0.roe > $1.roe }
        default: return base.sorted { $0.pePct < $1.pePct }
        }
    }

    private var sortLabel: String {
        switch sortMode {
        case 1: return "PB分位↑"
        case 2: return "股息率↓"
        case 3: return "ROE↓"
        default: return "PE分位↑"
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let eva = store.data?.eva {
                    let list = filteredItems(eva.items)
                    let lowCnt = eva.items.filter { $0.zone == "low" }.count
                    let midCnt = eva.items.filter { $0.zone == "mid" }.count
                    let highCnt = eva.items.filter { $0.zone == "high" }.count

                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            // 1. 视图模式切换：热力矩阵 vs 详细列表（富途/彭博标配）
                            Picker("展示模式", selection: $viewMode) {
                                Text("热力矩阵").tag(0)
                                Text("详细列表").tag(1)
                            }
                            .pickerStyle(.segmented)

                            // 2. 估值温度区间筛选
                            HStack(spacing: 8) {
                                zoneChip(key: "all", title: "全部 \(eva.items.count)", color: theme.accent)
                                zoneChip(key: "low", title: "低估 \(lowCnt)", color: theme.rawGreen)
                                zoneChip(key: "mid", title: "适中 \(midCnt)", color: theme.accent)
                                zoneChip(key: "high", title: "高估 \(highCnt)", color: theme.rawRed)
                            }

                            HStack {
                                Text("共 \(list.count) 只 · 日期 \(eva.date)")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(theme.inkMuted)
                                Spacer()
                                Menu {
                                    Button("按 PE 历史分位（低→高）") { sortMode = 0 }
                                    Button("按 PB 历史分位（低→高）") { sortMode = 1 }
                                    Button("按股息率（高→低）") { sortMode = 2 }
                                    Button("按 ROE（高→低）") { sortMode = 3 }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "arrow.up.arrow.down")
                                        Text(sortLabel)
                                    }
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(theme.cardSecondary))
                                }
                            }

                            if viewMode == 0 {
                                // 彭博/富途级 3 列估值热力矩阵
                                heatmapLegend
                                let cols = [
                                    GridItem(.flexible(), spacing: 8),
                                    GridItem(.flexible(), spacing: 8),
                                    GridItem(.flexible(), spacing: 8)
                                ]
                                LazyVGrid(columns: cols, spacing: 8) {
                                    ForEach(list) { item in
                                        NavigationLink {
                                            ValuationDetailView(item: item)
                                        } label: {
                                            ValuationHeatmapTile(item: item, hasHistory: eva.peHist[item.code] != nil)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            } else {
                                // 详细指标列表
                                LazyVStack(spacing: 9) {
                                    ForEach(list) { item in
                                        NavigationLink {
                                            ValuationDetailView(item: item)
                                        } label: {
                                            ValuationRowCard(item: item, hasHistory: eva.peHist[item.code] != nil)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                        .padding(.bottom, 24)
                    }
                    .refreshable {
                        await store.refreshAll()
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle("指数估值")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索 62 只指数名称或代码")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    RadarToolbarControls(activeSheet: $activeSheet)
                }
            }
        }
    }

    private var heatmapLegend: some View {
        HStack(spacing: 10) {
            legendDot("深绿 <15% 极低", color: theme.rawGreen)
            legendDot("浅绿 低估", color: theme.rawGreen.opacity(0.6))
            legendDot("琥珀 适中", color: theme.accent)
            legendDot("红 高估", color: theme.rawRed)
            Spacer()
        }
        .padding(.horizontal, 2)
    }

    private func legendDot(_ title: String, color: Color) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 9, height: 9)
            Text(title).font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
        }
    }

    private func zoneChip(key: String, title: String, color: Color) -> some View {
        let active = zoneFilter == key
        return Button {
            zoneFilter = key
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? .white : theme.inkSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(active ? color : theme.cardSecondary)
                )
        }
    }
}

struct ValuationHeatmapTile: View {
    @Environment(\.radarTheme) private var theme
    let item: EvaItem
    let hasHistory: Bool

    private var zc: Color { theme.zoneColor(item.zone) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 3) {
                Text(item.name)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if hasHistory {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(zc)
                }
            }

            Text("\(Fmt.num(item.pePct, digits: 1))%")
                .font(.system(size: 17, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(zc)

            HStack {
                Text("PE \(Fmt.num(item.pe, digits: 1))")
                Spacer()
                Text("息\(Fmt.num(item.div, digits: 1))%")
            }
            .font(.system(size: 9.5, design: .monospaced))
            .foregroundStyle(theme.inkSecondary)
            .lineLimit(1)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(theme.heatmapFill(pePct: item.pePct))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(zc.opacity(0.32), lineWidth: 0.9)
                )
        )
    }
}

struct ValuationRowCard: View {
    @Environment(\.radarTheme) private var theme
    let item: EvaItem
    let hasHistory: Bool

    private var zoneColor: Color { theme.zoneColor(item.zone) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(item.name)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        if hasHistory {
                            Image(systemName: "chart.xyaxis.line")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(theme.accent)
                        }
                    }
                    Text(item.code)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.inkMuted)
                }
                Spacer()

                Text(theme.zoneTitle(item.zone))
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(zoneColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(zoneColor.opacity(0.15)))
            }

            HStack(spacing: 0) {
                miniMetric(label: "PE", val: Fmt.num(item.pe, digits: 2))
                miniMetric(label: "PB", val: Fmt.num(item.pb, digits: 2))
                miniMetric(label: "ROE", val: "\(Fmt.num(item.roe, digits: 1))%")
                miniMetric(label: "股息", val: "\(Fmt.num(item.div, digits: 2))%")
            }

            HStack(spacing: 8) {
                Text("PE分位")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.inkMuted)
                ProgressBarSlim(ratio: item.pePct / 100.0, color: zoneColor)
                    .frame(height: 5.5)
                Text("\(Fmt.num(item.pePct, digits: 1))%")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(zoneColor)
                    .frame(width: 48, alignment: .trailing)
            }
        }
        .radarCard(padding: 13)
    }

    private func miniMetric(label: String, val: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(theme.inkMuted)
            Text(val)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(theme.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
