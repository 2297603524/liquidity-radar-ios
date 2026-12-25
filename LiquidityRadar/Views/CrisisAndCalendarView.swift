import SwiftUI
import UIKit

// MARK: - 1. 全球 30 大历史金融危机与牛熊周期实证博物馆 (1929–2026)

struct CrisisMuseumView: View {
    @Environment(\.radarTheme) private var theme
    var hidesDock: Bool = true

    @State private var query: String = ""
    @State private var regionFilter: String = "全部"
    @State private var selectedCrisis: CrisisCaseItem? = nil

    private var allCrises: [CrisisCaseItem] { UniverseDB.shared.fetchCrises() }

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
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13.5)).foregroundStyle(theme.inkMuted)
                    TextField("搜索 30 场历史危机（如 次贷、滞胀、924、日元、2000）", text: $query)
                        .font(.system(size: 13.5)).foregroundStyle(theme.ink)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) } }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 13).fill(theme.card).overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(theme.hairline, lineWidth: 1)))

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

                Text("共收录 \(filtered.count) 场百年真实金融周期全案 · 点击任意案件看股债金汇表现与风控铁律")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)

                LazyVStack(spacing: 10) {
                    ForEach(filtered) { c in
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            selectedCrisis = c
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
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("百年金融危机博物馆")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .sheet(item: $selectedCrisis) { c in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack {
                                Text(c.period).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                                    .padding(.horizontal, 9).padding(.vertical, 3.5).background(Capsule().fill(theme.accent.opacity(0.16)))
                                Text(c.region).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.inkMuted)
                                Spacer()
                            }
                            Text(c.title).font(.system(size: 20, weight: .bold)).foregroundStyle(theme.ink)
                            Text("极端峰值：\(c.peakStats)").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawRed)
                        }.radarCard(highlight: true)

                        VStack(alignment: .leading, spacing: 6) {
                            Label("危机导火索与传导机制", systemImage: "flame.fill").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.orange)
                            Text(c.triggerCause).font(.system(size: 14)).lineSpacing(4).foregroundStyle(theme.inkSecondary)
                        }.frame(maxWidth: .infinity, alignment: .leading).radarCard()

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                            StatTile(title: "权益股票表现", value: c.stocksImpact, suffix: "")
                            StatTile(title: "黄金贵金属表现", value: c.goldImpact, suffix: "")
                            StatTile(title: "国债利率债表现", value: c.bondImpact, suffix: "")
                            StatTile(title: "汇率 / 商品表现", value: c.fxImpact, suffix: "")
                        }

                        VStack(alignment: .leading, spacing: 7) {
                            Label("穿越周期的机构风控铁律", systemImage: "lightbulb.fill").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.accent)
                            Text(c.lesson).font(.system(size: 14, weight: .semibold)).lineSpacing(4).foregroundStyle(theme.ink)
                        }.frame(maxWidth: .infinity, alignment: .leading).radarCard(highlight: true)
                    }.padding(16)
                }
                .background(AmbientCanvasBackground())
                .navigationTitle("历史大案复盘 · \(c.id)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { selectedCrisis = nil }.foregroundStyle(theme.accent) } }
            }
            .environment(\.radarTheme, theme)
            .preferredColorScheme(theme.colorScheme)
            .presentationDragIndicator(.visible)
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

// MARK: - 2. 全球央行与宏观经济重大事件日历 (28项核心指标 + 资产联动)

struct MacroCalendarView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    var hidesDock: Bool = true

    @State private var region: String = "全部"
    @State private var selectedEvent: MacroCalendarEvent? = nil

    private var events: [MacroCalendarEvent] {
        let all = UniverseDB.shared.fetchMacroCalendar()
        return region == "全部" ? all : all.filter { $0.region == region }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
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

                Text("共 \(events.count) 项全球顶级宏观催化剂 · 点击直达交易逻辑与关联资产 K 线")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)

                LazyVStack(spacing: 9) {
                    ForEach(events) { ev in
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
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
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("全球央行与宏观日历")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .sheet(item: $selectedEvent) { ev in
            NavigationStack {
                ScrollView {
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
                            NavigationLink { AssetDetailView(dest: dest, hidesDock: false) } label: {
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
            .environment(\.radarTheme, theme)
            .preferredColorScheme(theme.colorScheme)
            .presentationDragIndicator(.visible)
        }
    }
}
