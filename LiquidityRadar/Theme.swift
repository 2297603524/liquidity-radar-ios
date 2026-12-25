import SwiftUI
import UIKit

enum AppTheme: String, CaseIterable, Identifiable {
    case obsidian
    case midnight
    case emerald
    case ivory
    case alpine

    var id: String { rawValue }

    var title: String {
        switch self {
        case .obsidian: return "曜石流金"
        case .midnight: return "深海蓝鲸"
        case .emerald:  return "华尔街翡翠"
        case .ivory:    return "金融时报"
        case .alpine:   return "瑞银极昼"
        }
    }

    var subtitle: String {
        switch self {
        case .obsidian: return "深曜石机构暗色 · 香槟金"
        case .midnight: return "彭博午夜深蓝 · 冰川电青"
        case .emerald:  return "翡翠暗夜 · 薄荷流光"
        case .ivory:    return "暖白宣纸 · 编辑部猩红"
        case .alpine:   return "瑞士冰川白 · 专业钴蓝"
        }
    }

    var colorScheme: ColorScheme {
        (self == .obsidian || self == .midnight || self == .emerald) ? .dark : .light
    }

    var isDark: Bool { colorScheme == .dark }
}

/// 5 套奢华金融视觉系统 × 红涨绿跌/绿涨红跌自由热切换
struct RadarThemeTokens: Equatable {
    let mode: AppTheme
    let intlColors: Bool

    var colorScheme: ColorScheme { mode.colorScheme }
    var isDark: Bool { mode.isDark }

    var bg: Color {
        switch mode {
        case .obsidian: return Color(red: 5/255, green: 7/255, blue: 13/255)
        case .midnight: return Color(red: 5/255, green: 10/255, blue: 22/255)
        case .emerald:  return Color(red: 4/255, green: 11/255, blue: 9/255)
        case .ivory:    return Color(red: 246/255, green: 241/255, blue: 231/255)
        case .alpine:   return Color(red: 241/255, green: 245/255, blue: 250/255)
        }
    }

    var ambientPrimary: Color {
        switch mode {
        case .obsidian: return Color(red: 232/255, green: 184/255, blue: 75/255).opacity(0.16)
        case .midnight: return Color(red: 56/255, green: 189/255, blue: 248/255).opacity(0.17)
        case .emerald:  return Color(red: 46/255, green: 229/255, blue: 157/255).opacity(0.15)
        case .ivory:    return Color(red: 184/255, green: 50/255, blue: 39/255).opacity(0.08)
        case .alpine:   return Color(red: 29/255, green: 78/255, blue: 216/255).opacity(0.08)
        }
    }

    var ambientSecondary: Color {
        switch mode {
        case .obsidian: return Color(red: 72/255, green: 132/255, blue: 255/255).opacity(0.12)
        case .midnight: return Color(red: 251/255, green: 191/255, blue: 36/255).opacity(0.10)
        case .emerald:  return Color(red: 245/255, green: 183/255, blue: 76/255).opacity(0.10)
        case .ivory:    return Color(red: 190/255, green: 145/255, blue: 78/255).opacity(0.10)
        case .alpine:   return Color(red: 14/255, green: 165/255, blue: 233/255).opacity(0.09)
        }
    }

    var card: Color {
        switch mode {
        case .obsidian: return Color(red: 14/255, green: 19/255, blue: 31/255)
        case .midnight: return Color(red: 11/255, green: 21/255, blue: 40/255)
        case .emerald:  return Color(red: 11/255, green: 24/255, blue: 20/255)
        case .ivory:    return Color(red: 255/255, green: 253/255, blue: 248/255)
        case .alpine:   return Color.white
        }
    }

    var cardSecondary: Color {
        switch mode {
        case .obsidian: return Color(red: 22/255, green: 30/255, blue: 48/255)
        case .midnight: return Color(red: 18/255, green: 31/255, blue: 56/255)
        case .emerald:  return Color(red: 18/255, green: 37/255, blue: 31/255)
        case .ivory:    return Color(red: 239/255, green: 231/255, blue: 216/255)
        case .alpine:   return Color(red: 231/255, green: 238/255, blue: 247/255)
        }
    }

    var hairline: Color {
        isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.075)
    }

    var specularTop: Color {
        isDark ? Color.white.opacity(0.19) : Color.white.opacity(0.95)
    }

    var ink: Color {
        switch mode {
        case .obsidian: return Color(red: 243/255, green: 246/255, blue: 252/255)
        case .midnight: return Color(red: 240/255, green: 246/255, blue: 255/255)
        case .emerald:  return Color(red: 237/255, green: 247/255, blue: 242/255)
        case .ivory:    return Color(red: 23/255, green: 20/255, blue: 17/255)
        case .alpine:   return Color(red: 11/255, green: 19/255, blue: 36/255)
        }
    }

    var inkSecondary: Color {
        switch mode {
        case .obsidian: return Color(red: 176/255, green: 188/255, blue: 212/255)
        case .midnight: return Color(red: 168/255, green: 192/255, blue: 224/255)
        case .emerald:  return Color(red: 166/255, green: 197/255, blue: 184/255)
        case .ivory:    return Color(red: 79/255, green: 70/255, blue: 61/255)
        case .alpine:   return Color(red: 66/255, green: 82/255, blue: 110/255)
        }
    }

    var inkMuted: Color {
        switch mode {
        case .obsidian: return Color(red: 118/255, green: 133/255, blue: 163/255)
        case .midnight: return Color(red: 108/255, green: 135/255, blue: 171/255)
        case .emerald:  return Color(red: 108/255, green: 143/255, blue: 129/255)
        case .ivory:    return Color(red: 132/255, green: 119/255, blue: 106/255)
        case .alpine:   return Color(red: 118/255, green: 134/255, blue: 160/255)
        }
    }

    var accent: Color {
        switch mode {
        case .obsidian: return Color(red: 232/255, green: 184/255, blue: 75/255)
        case .midnight: return Color(red: 56/255, green: 189/255, blue: 248/255)
        case .emerald:  return Color(red: 46/255, green: 229/255, blue: 157/255)
        case .ivory:    return Color(red: 184/255, green: 50/255, blue: 39/255)
        case .alpine:   return Color(red: 29/255, green: 78/255, blue: 216/255)
        }
    }

    var onAccent: Color {
        isDark ? Color(red: 8/255, green: 12/255, blue: 20/255) : Color.white
    }

    var rawRed: Color {
        isDark ? Color(red: 242/255, green: 92/255, blue: 84/255)
               : Color(red: 196/255, green: 43/255, blue: 35/255)
    }

    var rawGreen: Color {
        isDark ? Color(red: 40/255, green: 207/255, blue: 146/255)
               : Color(red: 15/255, green: 130/255, blue: 84/255)
    }

    var upRed: Color { intlColors ? rawGreen : rawRed }
    var downGreen: Color { intlColors ? rawRed : rawGreen }

    var blue: Color {
        isDark ? Color(red: 92/255, green: 152/255, blue: 255/255)
               : Color(red: 29/255, green: 78/255, blue: 216/255)
    }

    var purple: Color {
        isDark ? Color(red: 167/255, green: 139/255, blue: 250/255)
               : Color(red: 109/255, green: 72/255, blue: 199/255)
    }

    var teal: Color {
        isDark ? Color(red: 45/255, green: 212/255, blue: 191/255)
               : Color(red: 13/255, green: 148/255, blue: 136/255)
    }

    var orange: Color {
        isDark ? Color(red: 251/255, green: 146/255, blue: 60/255)
               : Color(red: 217/255, green: 119/255, blue: 6/255)
    }

    func semanticColor(_ key: String) -> Color {
        switch key {
        case "accent", "gold":     return accent
        case "upRed", "red":       return rawRed
        case "downGreen", "green": return rawGreen
        case "blue":               return blue
        case "purple":             return purple
        case "teal":               return teal
        case "orange":             return orange
        case "silver":             return isDark ? Color(red: 186/255, green: 198/255, blue: 218/255) : Color(red: 100/255, green: 116/255, blue: 139/255)
        default:                   return accent
        }
    }

    func zoneColor(_ zone: String) -> Color {
        switch zone {
        case "low":  return rawGreen
        case "high": return rawRed
        default:     return accent
        }
    }

    func zoneTitle(_ zone: String) -> String {
        switch zone {
        case "low":  return "低估"
        case "high": return "高估"
        default:     return "适中"
        }
    }

    func heatmapFill(pePct: Double) -> Color {
        if pePct < 15 { return rawGreen.opacity(isDark ? 0.36 : 0.24) }
        if pePct < 30 { return rawGreen.opacity(isDark ? 0.20 : 0.14) }
        if pePct < 70 { return accent.opacity(isDark ? 0.16 : 0.12) }
        if pePct < 85 { return rawRed.opacity(isDark ? 0.22 : 0.15) }
        return rawRed.opacity(isDark ? 0.38 : 0.25)
    }

    func corrFill(_ r: Double?) -> Color {
        guard let r = r else { return cardSecondary }
        if r >= 0 {
            return rawRed.opacity(min(0.65, 0.12 + r * 0.52))
        } else {
            return blue.opacity(min(0.65, 0.12 + abs(r) * 0.52))
        }
    }
}

private struct RadarThemeKey: EnvironmentKey {
    static let defaultValue = RadarThemeTokens(mode: .obsidian, intlColors: false)
}

extension EnvironmentValues {
    var radarTheme: RadarThemeTokens {
        get { self[RadarThemeKey.self] }
        set { self[RadarThemeKey.self] = newValue }
    }
}

// MARK: - 奢华流体环境光背景 & 高光玻璃卡片 & 弹簧按压动效

struct AmbientCanvasBackground: View {
    @Environment(\.radarTheme) private var theme

    var body: some View {
        ZStack {
            theme.bg.ignoresSafeArea()
            RadialGradient(
                colors: [theme.ambientPrimary, Color.clear],
                center: .topLeading,
                startRadius: 10,
                endRadius: 340
            )
            .ignoresSafeArea()
            RadialGradient(
                colors: [theme.ambientSecondary, Color.clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 300
            )
            .ignoresSafeArea()
        }
    }
}

struct RadarCardModifier: ViewModifier {
    @Environment(\.radarTheme) private var theme
    var padding: CGFloat = 15
    var highlight: Bool = false

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        highlight
                        ? LinearGradient(
                            colors: [theme.card, theme.accent.opacity(theme.isDark ? 0.11 : 0.06)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        : LinearGradient(
                            colors: [theme.card, theme.card],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [highlight ? theme.accent.opacity(0.45) : theme.specularTop, theme.hairline],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1
                            )
                    )
                    .shadow(color: Color.black.opacity(theme.isDark ? 0.34 : 0.06), radius: 14, x: 0, y: 6)
            )
    }
}

struct ScalePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.972 : 1.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

struct StaggeredAppear: ViewModifier {
    let delay: Double
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 12)
            .onAppear {
                withAnimation(.spring(response: 0.52, dampingFraction: 0.84).delay(delay)) {
                    shown = true
                }
            }
    }
}

/// 自动隐藏悬浮毛玻璃 Dock 控制器（进入详情页自动滑出，返回平滑滑入）
@MainActor
final class DockVisibilityState: ObservableObject {
    @Published var detailDepth: Int = 0
    var isHidden: Bool { detailDepth > 0 }

    func pushDetail() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
            detailDepth += 1
        }
    }

    func popDetail() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
            detailDepth = max(0, detailDepth - 1)
        }
    }

    func reset() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
            detailDepth = 0
        }
    }
}

struct HidesFloatingDockModifier: ViewModifier {
    @EnvironmentObject private var dockState: DockVisibilityState
    let enabled: Bool

    func body(content: Content) -> some View {
        content
            .onAppear { if enabled { dockState.pushDetail() } }
            .onDisappear { if enabled { dockState.popDetail() } }
    }
}

extension View {
    func radarCard(padding: CGFloat = 15, highlight: Bool = false) -> some View {
        modifier(RadarCardModifier(padding: padding, highlight: highlight))
    }

    func staggeredAppear(_ delay: Double = 0.0) -> some View {
        modifier(StaggeredAppear(delay: delay))
    }

    func hidesFloatingDock(_ enabled: Bool = true) -> some View {
        modifier(HidesFloatingDockModifier(enabled: enabled))
    }
}

/// 流体弹簧分段切换条（取代呆板系统灰框 Picker）
struct FluidSegmentedBar<T: Hashable>: View {
    @Environment(\.radarTheme) private var theme
    let options: [(value: T, label: String)]
    @Binding var selection: T
    @Namespace private var pillNS

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                let active = selection == opt.value
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        selection = opt.value
                    }
                } label: {
                    Text(opt.label)
                        .font(.system(size: 12.5, weight: active ? .bold : .semibold))
                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if active {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(theme.accent)
                                    .matchedGeometryEffect(id: "fluidPill", in: pillNS)
                                    .shadow(color: theme.accent.opacity(0.32), radius: 6, x: 0, y: 2)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(theme.cardSecondary.opacity(0.9))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.hairline, lineWidth: 0.8))
        )
    }
}

struct DeltaPill: View {
    @Environment(\.radarTheme) private var theme
    let text: String
    let direction: Int

    private var fg: Color {
        direction > 0 ? theme.upRed : (direction < 0 ? theme.downGreen : theme.inkMuted)
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(Capsule().fill(fg.opacity(0.14)))
    }
}

enum Fmt {
    static func num(_ v: Double?, digits: Int = 2) -> String {
        guard let v = v, v.isFinite else { return "—" }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = digits
        f.maximumFractionDigits = digits
        return f.string(from: NSNumber(value: v)) ?? String(format: "%.\(digits)f", v)
    }

    static func signed(_ v: Double?, digits: Int = 2, suffix: String = "") -> String {
        guard let v = v, v.isFinite else { return "—" }
        let prefix = v > 0 ? "+" : ""
        return prefix + num(v, digits: digits) + suffix
    }
}
