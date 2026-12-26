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
        case .obsidian: return Color(red: 6/255, green: 9/255, blue: 17/255)
        case .midnight: return Color(red: 5/255, green: 12/255, blue: 26/255)
        case .emerald:  return Color(red: 4/255, green: 14/255, blue: 11/255)
        case .ivory:    return Color(red: 246/255, green: 244/255, blue: 239/255)
        case .alpine:   return Color(red: 241/255, green: 245/255, blue: 250/255)
        }
    }

    var ambientPrimary: Color {
        switch mode {
        case .obsidian: return Color(red: 232/255, green: 184/255, blue: 75/255).opacity(0.11)
        case .midnight: return Color(red: 56/255, green: 189/255, blue: 248/255).opacity(0.12)
        case .emerald:  return Color(red: 52/255, green: 211/255, blue: 153/255).opacity(0.11)
        case .ivory:    return Color(red: 218/255, green: 204/255, blue: 184/255).opacity(0.24)
        case .alpine:   return Color(red: 191/255, green: 219/255, blue: 254/255).opacity(0.30)
        }
    }

    var ambientSecondary: Color {
        switch mode {
        case .obsidian: return Color(red: 72/255, green: 132/255, blue: 245/255).opacity(0.10)
        case .midnight: return Color(red: 129/255, green: 140/255, blue: 248/255).opacity(0.10)
        case .emerald:  return Color(red: 245/255, green: 183/255, blue: 76/255).opacity(0.08)
        case .ivory:    return Color(red: 232/255, green: 224/255, blue: 210/255).opacity(0.22)
        case .alpine:   return Color(red: 219/255, green: 234/255, blue: 254/255).opacity(0.26)
        }
    }

    var ambientTertiary: Color {
        switch mode {
        case .obsidian: return Color(red: 139/255, green: 92/255, blue: 246/255).opacity(0.08)
        case .midnight: return Color(red: 56/255, green: 189/255, blue: 248/255).opacity(0.09)
        case .emerald:  return Color(red: 45/255, green: 212/255, blue: 191/255).opacity(0.09)
        case .ivory:    return Color(red: 236/255, green: 230/255, blue: 220/255).opacity(0.20)
        case .alpine:   return Color(red: 224/255, green: 236/255, blue: 252/255).opacity(0.24)
        }
    }

    var glassTint: Color {
        switch mode {
        case .obsidian: return Color(red: 18/255, green: 24/255, blue: 38/255).opacity(0.80)
        case .midnight: return Color(red: 14/255, green: 26/255, blue: 48/255).opacity(0.82)
        case .emerald:  return Color(red: 12/255, green: 29/255, blue: 24/255).opacity(0.82)
        case .ivory:    return Color.white.opacity(0.88)
        case .alpine:   return Color.white.opacity(0.86)
        }
    }

    var glassListRow: Color {
        isDark ? Color.white.opacity(0.055) : Color.white.opacity(0.76)
    }

    var glassSheenTop: Color {
        isDark ? Color.white.opacity(0.085) : Color.white.opacity(0.92)
    }

    var glassRimHighlight: Color {
        isDark ? Color.white.opacity(0.20) : Color.white.opacity(0.98)
    }

    var glassRimMid: Color {
        isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.06)
    }

    var glassRimBottom: Color {
        isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07)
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

    /// 全局二级玻璃内嵌底色（清爽低对比度，彻底消灭灰块与脏晕）
    var cardSecondary: Color {
        switch mode {
        case .obsidian: return Color.white.opacity(0.065)
        case .midnight: return Color(red: 135/255, green: 195/255, blue: 255/255).opacity(0.08)
        case .emerald:  return Color(red: 140/255, green: 255/255, blue: 210/255).opacity(0.075)
        case .ivory:    return Color(red: 237/255, green: 234/255, blue: 227/255).opacity(0.75)
        case .alpine:   return Color(red: 232/255, green: 238/255, blue: 247/255).opacity(0.80)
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

// MARK: - 120Hz ProMotion 统一物理弹簧曲线 & 声呐脉冲指示灯

enum RadarMotion {
    static let micro   = Animation.interactiveSpring(response: 0.20, dampingFraction: 0.78, blendDuration: 0.08)
    static let snappy  = Animation.spring(response: 0.25, dampingFraction: 0.82)
    static let fluid   = Animation.spring(response: 0.36, dampingFraction: 0.86)
    static let elastic = Animation.spring(response: 0.44, dampingFraction: 0.70)
    static let hero    = Animation.spring(response: 0.56, dampingFraction: 0.82)
}

/// 120Hz 实时声呐呼吸脉冲点（用于 LIVE 快讯、开盘中市场、实时在线状态）
struct LivePulseDot: View {
    let color: Color
    var size: CGFloat = 7
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expand = false

    var body: some View {
        ZStack {
            if !reduceMotion {
                Circle()
                    .fill(color.opacity(expand ? 0.0 : 0.48))
                    .frame(width: size, height: size)
                    .scaleEffect(expand ? 2.5 : 1.0)
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size * 2.1, height: size * 2.1)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.45).repeatForever(autoreverses: false)) {
                expand = true
            }
        }
    }
}

// MARK: - 120Hz 零过绘静谧光影背景 & 高级光学液态晶体卡片（锁满 120fps · 告别掉帧与脏色光晕）

struct AmbientCanvasBackground: View {
    @Environment(\.radarTheme) private var theme

    var body: some View {
        ZStack {
            theme.bg
            RadialGradient(
                colors: [theme.ambientPrimary, Color.clear],
                center: UnitPoint(x: 0.12, y: 0.04),
                startRadius: 10,
                endRadius: 340
            )
            RadialGradient(
                colors: [theme.ambientSecondary, Color.clear],
                center: UnitPoint(x: 0.92, y: 0.18),
                startRadius: 10,
                endRadius: 300
            )
        }
        .drawingGroup()
        .ignoresSafeArea()
    }
}

struct RadarCardModifier: ViewModifier {
    @Environment(\.radarTheme) private var theme
    var padding: CGFloat = 15
    var highlight: Bool = false

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                ZStack {
                    shape.fill(theme.glassTint)
                    shape.fill(
                        LinearGradient(
                            colors: [
                                highlight ? theme.accent.opacity(theme.isDark ? 0.11 : 0.05) : theme.glassSheenTop.opacity(theme.isDark ? 0.65 : 0.35),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                highlight ? theme.accent.opacity(theme.isDark ? 0.45 : 0.32) : theme.glassRimHighlight,
                                theme.glassRimMid,
                                theme.glassRimBottom
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
                }
                .shadow(color: Color.black.opacity(theme.isDark ? 0.18 : 0.045), radius: 5, x: 0, y: 2)
            )
    }
}

/// 轻量化液态玻璃内嵌面板（0 离屏模糊过绘，丝滑 120Hz）
struct LiquidGlassInsetModifier: ViewModifier {
    @Environment(\.radarTheme) private var theme
    var cornerRadius: CGFloat = 13

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                shape.fill(theme.cardSecondary)
                    .overlay(shape.strokeBorder(theme.hairline, lineWidth: 0.75))
            )
    }
}

/// 液体玻璃胶囊/气泡背景修饰器（供顶栏气泡、筛选胶囊、徽章统一复用）
struct LiquidGlassBubbleModifier: ViewModifier {
    @Environment(\.radarTheme) private var theme
    var highlighted: Bool = false
    var cornerRadius: CGFloat = 999

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(highlighted ? theme.accent.opacity(theme.isDark ? 0.20 : 0.14) : theme.glassTint)
                    shape.fill(
                        LinearGradient(
                            colors: [theme.glassSheenTop.opacity(0.75), Color.clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                highlighted ? theme.accent.opacity(0.65) : theme.glassRimHighlight,
                                theme.glassRimMid,
                                theme.glassRimBottom.opacity(0.75)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.0
                    )
                }
            )
    }
}

struct LiquidGlassSheetBackdrop: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.4, *) {
            content.presentationBackground(.ultraThinMaterial)
        } else {
            content
        }
    }
}

struct ScalePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.976 : 1.0)
            .brightness(configuration.isPressed ? 0.03 : 0.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.76), value: configuration.isPressed)
    }
}

struct StaggeredAppear: ViewModifier {
    let delay: Double

    func body(content: Content) -> some View {
        // 避免在 ScrollView/LazyVStack 滚动中产生 y 轴位移动画与掉帧抖动
        content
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

    func liquidGlassBubble(highlighted: Bool = false, cornerRadius: CGFloat = 999) -> some View {
        modifier(LiquidGlassBubbleModifier(highlighted: highlighted, cornerRadius: cornerRadius))
    }

    func liquidGlassInset(cornerRadius: CGFloat = 14) -> some View {
        modifier(LiquidGlassInsetModifier(cornerRadius: cornerRadius))
    }

    func liquidGlassSheetBackdrop() -> some View {
        modifier(LiquidGlassSheetBackdrop())
    }

    func staggeredAppear(_ delay: Double = 0.0) -> some View {
        modifier(StaggeredAppear(delay: delay))
    }

    func hidesFloatingDock(_ enabled: Bool = true) -> some View {
        modifier(HidesFloatingDockModifier(enabled: enabled))
    }
}

/// Apple iOS 26 极简精致分段胶囊条（柔和玻璃滑块，0 重模糊掉帧，浅色/暗色均通透高级）
struct FluidSegmentedBar<T: Hashable>: View {
    @Environment(\.radarTheme) private var theme
    let options: [(value: T, label: String)]
    @Binding var selection: T
    @Namespace private var pillNS

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                let active = selection == opt.value
                Button {
                    if selection != opt.value {
                        UISelectionFeedbackGenerator().selectionChanged()
                        withAnimation(RadarMotion.snappy) {
                            selection = opt.value
                        }
                    }
                } label: {
                    Text(opt.label)
                        .font(.system(size: 12.5, weight: active ? .bold : .medium))
                        .foregroundStyle(active ? (theme.isDark ? theme.onAccent : theme.accent) : theme.inkSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7.5)
                        .background {
                            if active {
                                Capsule()
                                    .fill(theme.isDark ? theme.accent : Color.white)
                                    .overlay(
                                        Capsule().strokeBorder(
                                            theme.isDark ? Color.white.opacity(0.25) : theme.accent.opacity(0.18),
                                            lineWidth: 0.7
                                        )
                                    )
                                    .shadow(color: Color.black.opacity(theme.isDark ? 0.22 : 0.08), radius: 3, x: 0, y: 1)
                                    .matchedGeometryEffect(id: "fluidPill", in: pillNS)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3.5)
        .background(
            Capsule()
                .fill(theme.cardSecondary)
                .overlay(Capsule().strokeBorder(theme.hairline, lineWidth: 0.75))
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
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(fg.opacity(theme.isDark ? 0.16 : 0.11))
                    .overlay(Capsule().strokeBorder(fg.opacity(0.22), lineWidth: 0.6))
            )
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
