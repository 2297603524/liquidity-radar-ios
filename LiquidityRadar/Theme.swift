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
        case .obsidian: return Color(red: 238/255, green: 188/255, blue: 78/255).opacity(0.28)
        case .midnight: return Color(red: 56/255, green: 196/255, blue: 255/255).opacity(0.28)
        case .emerald:  return Color(red: 46/255, green: 235/255, blue: 164/255).opacity(0.26)
        case .ivory:    return Color(red: 214/255, green: 92/255, blue: 62/255).opacity(0.16)
        case .alpine:   return Color(red: 37/255, green: 112/255, blue: 245/255).opacity(0.16)
        }
    }

    var ambientSecondary: Color {
        switch mode {
        case .obsidian: return Color(red: 64/255, green: 138/255, blue: 255/255).opacity(0.22)
        case .midnight: return Color(red: 251/255, green: 191/255, blue: 36/255).opacity(0.18)
        case .emerald:  return Color(red: 245/255, green: 183/255, blue: 76/255).opacity(0.18)
        case .ivory:    return Color(red: 215/255, green: 162/255, blue: 88/255).opacity(0.18)
        case .alpine:   return Color(red: 14/255, green: 185/255, blue: 245/255).opacity(0.17)
        }
    }

    var ambientTertiary: Color {
        switch mode {
        case .obsidian: return Color(red: 148/255, green: 102/255, blue: 255/255).opacity(0.16)
        case .midnight: return Color(red: 99/255, green: 102/255, blue: 241/255).opacity(0.18)
        case .emerald:  return Color(red: 45/255, green: 212/255, blue: 191/255).opacity(0.18)
        case .ivory:    return Color(red: 145/255, green: 175/255, blue: 235/255).opacity(0.14)
        case .alpine:   return Color(red: 139/255, green: 92/255, blue: 246/255).opacity(0.13)
        }
    }

    var glassTint: Color {
        isDark ? card.opacity(0.32) : Color.white.opacity(0.48)
    }

    var glassListRow: Color {
        isDark ? Color.white.opacity(0.08) : Color.white.opacity(0.62)
    }

    var glassSheenTop: Color {
        isDark ? Color.white.opacity(0.20) : Color.white.opacity(0.78)
    }

    var glassRimHighlight: Color {
        isDark ? Color.white.opacity(0.42) : Color.white.opacity(0.98)
    }

    var glassRimMid: Color {
        isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.06)
    }

    var glassRimBottom: Color {
        isDark ? Color.white.opacity(0.22) : Color.white.opacity(0.78)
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

    /// 全局二级玻璃内嵌底色（半透明液态霜感，彻底消灭不透明灰块）
    var cardSecondary: Color {
        switch mode {
        case .obsidian: return Color.white.opacity(0.075)
        case .midnight: return Color(red: 135/255, green: 195/255, blue: 255/255).opacity(0.095)
        case .emerald:  return Color(red: 140/255, green: 255/255, blue: 210/255).opacity(0.085)
        case .ivory:    return Color.white.opacity(0.56)
        case .alpine:   return Color.white.opacity(0.62)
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

// MARK: - Apple Liquid Glass 液体玻璃三层折射极光背景 & 光学晶体卡片

struct AmbientCanvasBackground: View {
    @Environment(\.radarTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drift = false

    var body: some View {
        ZStack {
            theme.bg.ignoresSafeArea()
            // 1. 主光源液态光斑（左上折射主色）
            RadialGradient(
                colors: [theme.ambientPrimary, Color.clear],
                center: .topLeading,
                startRadius: 12,
                endRadius: 390
            )
            .offset(x: drift ? 22 : -14, y: drift ? 16 : -10)
            .ignoresSafeArea()

            // 2. 副光源棱镜光斑（右上冷暖对撞折射）
            RadialGradient(
                colors: [theme.ambientSecondary, Color.clear],
                center: .topTrailing,
                startRadius: 18,
                endRadius: 340
            )
            .offset(x: drift ? -20 : 12, y: drift ? -10 : 18)
            .ignoresSafeArea()

            // 3. 中部液态棱镜折射光带（长页滚动到中段依然能透过液态玻璃看到柔和光影）
            RadialGradient(
                colors: [theme.ambientPrimary.opacity(0.72), Color.clear],
                center: .center,
                startRadius: 24,
                endRadius: 360
            )
            .offset(x: drift ? -24 : 20, y: drift ? 20 : -16)
            .ignoresSafeArea()

            // 4. 底部液态氛围光晕（透过悬浮液体玻璃 Dock 形成通透玻璃折射）
            RadialGradient(
                colors: [theme.ambientTertiary, Color.clear],
                center: .bottom,
                startRadius: 20,
                endRadius: 400
            )
            .offset(x: drift ? 16 : -16, y: drift ? -12 : 12)
            .ignoresSafeArea()
        }
        .animation(.easeInOut(duration: 0.45), value: theme.mode)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 9.0).repeatForever(autoreverses: true)) {
                drift = true
            }
        }
    }
}

struct RadarCardModifier: ViewModifier {
    @Environment(\.radarTheme) private var theme
    var padding: CGFloat = 15
    var highlight: Bool = false

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                ZStack {
                    // 第 1 层：原生磨砂液体玻璃底层材质
                    shape.fill(.ultraThinMaterial)

                    // 第 2 层：通透玻璃着色与凸面光学折射高光
                    shape.fill(theme.glassTint)

                    shape.fill(
                        LinearGradient(
                            colors: [
                                highlight ? theme.accent.opacity(theme.isDark ? 0.22 : 0.14) : theme.glassSheenTop,
                                Color.clear,
                                highlight ? theme.accent.opacity(theme.isDark ? 0.10 : 0.05) : theme.ambientSecondary.opacity(theme.isDark ? 0.16 : 0.09)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                    // 第 3 层：iOS 26 Liquid Glass 顶部晶面高光折射线 + 棱镜描边
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                highlight ? theme.accent.opacity(0.75) : theme.glassRimHighlight,
                                theme.glassRimMid,
                                highlight ? theme.accent.opacity(0.36) : theme.glassRimBottom
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.15
                    )
                }
                .shadow(color: Color.black.opacity(theme.isDark ? 0.28 : 0.08), radius: 11, x: 0, y: 4)
            )
    }
}

/// 液态玻璃内嵌面板（供搜索框、K线副图区、计算器输入区、卡片内子面板使用）
struct LiquidGlassInsetModifier: ViewModifier {
    @Environment(\.radarTheme) private var theme
    var cornerRadius: CGFloat = 14

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(theme.cardSecondary)
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [theme.glassRimHighlight.opacity(0.78), theme.glassRimMid, theme.glassRimBottom.opacity(0.5)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                }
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

/// Apple Liquid Glass 液体玻璃分段胶囊条（液滴光泽滑块 + 棱镜玻璃轨道）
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
                    withAnimation(RadarMotion.snappy) {
                        selection = opt.value
                    }
                } label: {
                    Text(opt.label)
                        .font(.system(size: 12.5, weight: active ? .bold : .semibold))
                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                        .scaleEffect(active ? 1.02 : 1.0)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8.5)
                        .background {
                            if active {
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [theme.accent.opacity(0.95), theme.accent],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .overlay(
                                        Capsule()
                                            .fill(
                                                LinearGradient(
                                                    colors: [Color.white.opacity(0.32), Color.clear],
                                                    startPoint: .top,
                                                    endPoint: .center
                                                )
                                            )
                                    )
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.7)
                                    )
                                    .matchedGeometryEffect(id: "fluidPill", in: pillNS)
                                    .shadow(color: theme.accent.opacity(0.38), radius: 8, x: 0, y: 2)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .animation(RadarMotion.snappy, value: selection)
        .padding(4.5)
        .background(
            ZStack {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(theme.glassTint)
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: [theme.glassRimHighlight, theme.glassRimMid, theme.glassRimBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
            }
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
            .contentTransition(.numericText())
            .foregroundStyle(fg)
            .padding(.horizontal, 8.5)
            .padding(.vertical, 3.5)
            .background(
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().fill(fg.opacity(0.15)))
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [fg.opacity(0.45), fg.opacity(0.12)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.75
                            )
                    )
            )
            .animation(RadarMotion.snappy, value: text)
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
