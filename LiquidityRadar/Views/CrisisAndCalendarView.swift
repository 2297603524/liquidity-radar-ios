import SwiftUI
import UIKit

// MARK: - 1. L2 全屏 Push：全球 30 大历史金融危机与牛熊周期实证博物馆 → 点击 Push 至 L3 CrisisDetailView

struct CrisisMuseumView: View {
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var initialRegion: String = "全部"
    var hidesDock: Bool = true

    @State private var query: String = ""
    @State private var regionFilter: String = "全部"
    @State private var didInit: Bool = false
    @State private var allCrises: [CrisisCaseItem] = []

    private var filtered: [CrisisCaseItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allCrises.filter { c in
            let regOk = regionFilter == "全部"
                || (regionFilter == "中美主线" && (c.region.contains("美") || c.region.contains("中") || c.region.contains("全球")))
                || (regionFilter == "中国A/港股" && (c.region.contains("中") || c.region.contains("港")))
                || (regionFilter == "欧日新兴" && (c.region.contains("日") || c.region.contains("欧") || c.region.contains("英") || c.region.contains("亚") || c.region.contains("俄")))
            let qOk = q.isEmpty || c.title.lowercased().contains(q) || c.period.contains(q) || c.triggerCause.lowercased().contains(q) || c.lesson.lowercased().contains(q)
            return regOk && qOk
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13.5)).foregroundStyle(theme.inkMuted)
                    TextField("搜索 30 场历史危机（如 次贷、滞胀、924、日元、2000）", text: $query)
                        .font(.system(size: 13.5)).foregroundStyle(theme.ink)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) } }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .liquidGlassInset(cornerRadius: 13)

                HStack(spacing: 7) {
                    ForEach(["全部", "中美主线", "中国A/港股", "欧日新兴"], id: \.self) { r in
                        let active = regionFilter == r
                        Button { regionFilter = r } label: {
                            Text(r).font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                .frame(maxWidth: .infinity).padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 10).fill(active ? theme.accent : theme.cardSecondary))
                        }
                    }
                }

                Text("共收录 \(filtered.count) 场百年真实金融周期全案 · 点击进入 L3 全屏深度复盘与关联实时资产")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)

                if filtered.isEmpty {
                    RadarEmptyStateView(
                        icon: "building.columns",
                        title: "没有匹配的历史危机案例",
                        message: "可清空搜索词或切换回「全部」地区查看全部 30 场百年金融周期复盘。",
                        primaryTitle: "查看全部 30 场危机",
                        primaryAction: { query = ""; regionFilter = "全部" }
                    )
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(filtered) { c in
                            Button {
                                router.push(.crisisDetail(id: c.id))
                            } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    HStack {
                                        Text(c.period).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                                            .padding(.horizontal, 8).padding(.vertical, 2.5).background(Capsule().fill(theme.accent.opacity(0.16)))
                                        Text(c.region).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.inkMuted.opacity(0.65))
                                    }
                                    Text(c.title).font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
                                    Text(c.peakStats).font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.rawRed)
                                    HStack(spacing: 6) {
                                        impactChip("股", c.stocksImpact)
                                        impactChip("金", c.goldImpact)
                                        impactChip("债", c.bondImpact)
                                    }
                                }.radarCard(padding: 13)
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
        .navigationTitle("百年金融危机博物馆")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear { if !didInit { didInit = true; regionFilter = initialRegion } }
        .marketTask(id: 0) {
            guard allCrises.isEmpty else { return }
            let fetched = await Task.detached(priority: .userInitiated) {
                UniverseDB.shared.fetchCrises()
            }.value
            guard !Task.isCancelled else { return }
            allCrises = fetched
        }
    }

    private func impactChip(_ k: String, _ v: String) -> some View {
        HStack(spacing: 3) {
            Text(k).font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.inkMuted)
            Text(v).font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary).lineLimit(1)
        }
        .padding(.horizontal, 7).padding(.vertical, 3.5)
        .background(RoundedRectangle(cornerRadius: 7).fill(theme.cardSecondary))
    }
}

// MARK: - 2. L2 全屏 Push：全球央行与宏观经济重大事件日历 + 搜索/重要度筛选 + 空状态 + 底部抽屉详情 + L3 关联资产直达

struct MacroCalendarView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var initialRegion: String = "全部"
    var hidesDock: Bool = true

    @State private var region: String = "全部"
    @State private var query: String = ""
    @State private var onlyFiveStar: Bool = false
    @State private var selectedEvent: MacroCalendarEvent? = nil
    @State private var didInit: Bool = false
    @State private var allEvents: [MacroCalendarEvent] = []

    private var events: [MacroCalendarEvent] {
        let all = allEvents
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return all.filter { ev in
            (region == "全部" || ev.region == region) &&
            (!onlyFiveStar || ev.importance >= 5) &&
            (q.isEmpty || ev.title.lowercased().contains(q) || ev.description.lowercased().contains(q) || ev.schedule.lowercased().contains(q))
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                        TextField("搜索 FOMC、非农、CPI、LPR、BOJ…", text: $query)
                            .font(.system(size: 13)).foregroundStyle(theme.ink)
                        if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) } }
                    }
                    .padding(.horizontal, 11).padding(.vertical, 9.5)
                    .liquidGlassInset(cornerRadius: 12)

                    Button {
                        RadarHaptics.selection()
                        onlyFiveStar.toggle()
                    } label: {
                        Text("仅5★").font(.system(size: 12, weight: .bold))
                            .foregroundStyle(onlyFiveStar ? .white : theme.rawRed)
                            .padding(.horizontal, 11).padding(.vertical, 9.5)
                            .background(RoundedRectangle(cornerRadius: 12).fill(onlyFiveStar ? theme.rawRed : theme.rawRed.opacity(0.14)))
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(["全部", "美国", "中国", "日本", "欧洲", "全球", "美股"], id: \.self) { r in
                            let active = region == r
                            Button { region = r } label: {
                                Text(r).font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 12).padding(.vertical, 6.5)
                                    .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                            }
                        }
                    }
                }

                Text("命中 \(events.count) 项全球顶级宏观催化剂 · 点击弹出底部抽屉并直达关联资产 K 线")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)

                if events.isEmpty {
                    RadarEmptyStateView(
                        icon: "calendar.badge.exclamationmark",
                        title: "没有匹配的宏观事件",
                        message: "请放宽地区或 5 星重要度筛选，查看全球 28 项核心央行与经济日历。",
                        primaryTitle: "重置日历筛选",
                        primaryAction: { region = "全部"; query = ""; onlyFiveStar = false }
                    )
                } else {
                    LazyVStack(spacing: 9) {
                        ForEach(events) { ev in
                            Button {
                                RadarHaptics.light()
                                selectedEvent = ev
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(ev.region).font(.system(size: 10.5, weight: .bold)).foregroundStyle(theme.accent)
                                            .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(theme.accent.opacity(0.15)))
                                        Text(String(repeating: "★", count: ev.importance)).font(.system(size: 10.5)).foregroundStyle(ev.importance == 5 ? theme.rawRed : theme.accent)
                                        Spacer()
                                        Text(ev.schedule).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted).lineLimit(1)
                                    }
                                    Text(ev.title).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
                                    Text(ev.description).font(.system(size: 12)).lineSpacing(3).foregroundStyle(theme.inkSecondary).multilineTextAlignment(.leading).lineLimit(2)
                                }.radarCard(padding: 13)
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
        .navigationTitle("全球央行与宏观日历")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear { if !didInit { didInit = true; region = initialRegion } }
        .marketTask(id: 0) {
            guard allEvents.isEmpty else { return }
            let fetched = await Task.detached(priority: .userInitiated) {
                UniverseDB.shared.fetchMacroCalendar()
            }.value
            guard !Task.isCancelled else { return }
            allEvents = fetched
        }
        .sheet(item: $selectedEvent) { ev in
            NavigationStack {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack {
                                Text(ev.region).font(.system(size: 12, weight: .bold)).foregroundStyle(theme.accent)
                                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(theme.accent.opacity(0.15)))
                                Text(String(repeating: "★", count: ev.importance)).font(.system(size: 12)).foregroundStyle(theme.rawRed)
                                Spacer()
                            }
                            Text(ev.title).font(.system(size: 19, weight: .bold)).foregroundStyle(theme.ink)
                            Label("发布窗口：\(ev.schedule)", systemImage: "calendar.badge.clock").font(.system(size: 12.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.accent)
                            Text(ev.description).font(.system(size: 14)).lineSpacing(4.5).foregroundStyle(theme.inkSecondary)
                        }.radarCard(highlight: true)

                        if let dest = store.asset(for: ev.linkedAsset) {
                            Button {
                                selectedEvent = nil
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                                    router.push(.assetDetail(id: dest.id))
                                }
                            } label: {
                                HStack {
                                    Image(systemName: "chart.xyaxis.line").foregroundStyle(theme.accent)
                                    Text("查看核心联动指标：\(dest.title)").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                                }.radarCard(padding: 14)
                            }.buttonStyle(ScalePressStyle())
                        }
                    }.padding(16)
                }
                .background(AmbientCanvasBackground())
                .navigationTitle("宏观催化剂解读")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { selectedEvent = nil }.foregroundStyle(theme.accent) } }
            }
            .environmentObject(store)
            .environmentObject(router)
            .environment(\.radarTheme, theme)
            .preferredColorScheme(theme.colorScheme)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .liquidGlassSheetBackdrop()
        }
    }
}
