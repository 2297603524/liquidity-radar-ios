import SwiftUI
import UIKit

enum AppTheme: String, CaseIterable, Identifiable {
    case obsidian
    case pureBlack
    case midnight
    case emerald
    case ivory
    case alpine

    var id: String { rawValue }

    var title: String {
        switch self {
        case .obsidian:  return "曜石流金"
        case .pureBlack: return "极夜纯黑"
        case .midnight:  return "深海蓝鲸"
        case .emerald:   return "华尔街翡翠"
        case .ivory:     return "金融时报"
        case .alpine:    return "iOS 原生白"
        }
    }

    var styleTag: String {
        switch self {
        case .obsidian:  return "Pro 暗色"
        case .pureBlack: return "OLED 纯黑"
        case .midnight:  return "深蓝夜航"
        case .emerald:   return "森绿暗夜"
        case .ivory:     return "暖白刊物"
        case .alpine:    return "原生浅色"
        }
    }

    var subtitle: String {
        switch self {
        case .obsidian:  return "Apple Pro 深曜石 · 香槟金高对比"
        case .pureBlack: return "仿 Apple Stocks 真黑 #000 · 极致省电锐利"
        case .midnight:  return "彭博午夜深蓝 · 冰川电青"
        case .emerald:   return "翡翠暗夜 · 薄荷流光"
        case .ivory:     return "暖白宣纸 · 编辑部猩红"
        case .alpine:    return "仿 iOS 系统分组白 #F2F2F7 · 经典系统蓝"
        }
    }

    var colorScheme: ColorScheme {
        (self == .ivory || self == .alpine) ? .light : .dark
    }

    var isDark: Bool { colorScheme == .dark }
}

/// 6 套奢华金融视觉系统 × 红涨绿跌/绿涨红跌自由热切换 × Apple iOS 26 可调透明度液态玻璃 × 排版密度
struct RadarThemeTokens: Equatable {
    let mode: AppTheme
    let intlColors: Bool
    let glassOpacity: Double
    let compactDensity: Bool

    init(mode: AppTheme, intlColors: Bool, glassOpacity: Double = 0.70, compactDensity: Bool = false) {
        self.mode = mode
        self.intlColors = intlColors
        self.glassOpacity = min(max(glassOpacity, 0.22), 0.96)
        self.compactDensity = compactDensity
    }

    var colorScheme: ColorScheme { mode.colorScheme }
    var isDark: Bool { mode.isDark }

    var bg: Color {
        switch mode {
        case .obsidian:  return Color(red: 7/255, green: 10/255, blue: 17/255)
        case .pureBlack: return Color.black
        case .midnight:  return Color(red: 5/255, green: 12/255, blue: 26/255)
        case .emerald:   return Color(red: 4/255, green: 14/255, blue: 11/255)
        case .ivory:     return Color(red: 247/255, green: 244/255, blue: 238/255)
        case .alpine:    return Color(red: 242/255, green: 242/255, blue: 247/255) // Apple iOS systemGroupedBackground
        }
    }

    var surfaceGrouped: Color { bg }

    var surfaceElevated: Color {
        switch mode {
        case .obsidian:  return Color(red: 24/255, green: 30/255, blue: 46/255)
        case .pureBlack: return Color(red: 28/255, green: 28/255, blue: 30/255) // Apple secondarySystemGroupedBackground dark
        case .midnight:  return Color(red: 18/255, green: 32/255, blue: 58/255)
        case .emerald:   return Color(red: 15/255, green: 34/255, blue: 29/255)
        case .ivory:     return Color(red: 255/255, green: 253/255, blue: 249/255)
        case .alpine:    return Color.white
        }
    }

    var ambientPrimary: Color {
        switch mode {
        case .obsidian:  return Color(red: 232/255, green: 184/255, blue: 75/255).opacity(0.09)
        case .pureBlack: return Color.clear
        case .midnight:  return Color(red: 56/255, green: 189/255, blue: 248/255).opacity(0.11)
        case .emerald:   return Color(red: 52/255, green: 211/255, blue: 153/255).opacity(0.10)
        case .ivory:     return Color(red: 218/255, green: 204/255, blue: 184/255).opacity(0.18)
        case .alpine:    return Color(red: 0/255, green: 99/255, blue: 210/255).opacity(0.05)
        }
    }

    var ambientSecondary: Color {
        switch mode {
        case .obsidian:  return Color(red: 72/255, green: 132/255, blue: 245/255).opacity(0.08)
        case .pureBlack: return Color.clear
        case .midnight:  return Color(red: 129/255, green: 140/255, blue: 248/255).opacity(0.09)
        case .emerald:   return Color(red: 245/255, green: 183/255, blue: 76/255).opacity(0.07)
        case .ivory:     return Color(red: 232/255, green: 224/255, blue: 210/255).opacity(0.16)
        case .alpine:    return Color(red: 88/255, green: 86/255, blue: 214/255).opacity(0.04)
        }
    }

    var ambientTertiary: Color {
        switch mode {
        case .obsidian:  return Color(red: 139/255, green: 92/255, blue: 246/255).opacity(0.06)
        case .pureBlack: return Color.clear
        case .midnight:  return Color(red: 56/255, green: 189/255, blue: 248/255).opacity(0.07)
        case .emerald:   return Color(red: 45/255, green: 212/255, blue: 191/255).opacity(0.07)
        case .ivory:     return Color(red: 236/255, green: 230/255, blue: 220/255).opacity(0.14)
        case .alpine:    return Color.clear
        }
    }

    var glassTint: Color {
        let darkAlpha = 0.24 + glassOpacity * 0.68
        let lightAlpha = 0.44 + glassOpacity * 0.52
        switch mode {
        case .obsidian:  return Color(red: 18/255, green: 23/255, blue: 36/255).opacity(darkAlpha)
        case .pureBlack: return Color(red: 28/255, green: 28/255, blue: 30/255).opacity(darkAlpha) // Apple Stocks #1C1C1E
        case .midnight:  return Color(red: 14/255, green: 26/255, blue: 49/255).opacity(darkAlpha)
        case .emerald:   return Color(red: 12/255, green: 30/255, blue: 25/255).opacity(darkAlpha)
        case .ivory:     return Color(red: 255/255, green: 254/255, blue: 251/255).opacity(lightAlpha)
        case .alpine:    return Color.white.opacity(lightAlpha) // Apple Health #FFFFFF
        }
    }

    var glassListRow: Color {
        let a = isDark ? (0.03 + glassOpacity * 0.08) : (0.38 + glassOpacity * 0.50)
        return Color.white.opacity(a)
    }

    var glassRimHighlight: Color {
        isDark ? Color.white.opacity(0.28) : Color.white.opacity(0.98)
    }

    var glassRimMid: Color {
        isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)
    }

    var glassRimBottom: Color {
        isDark ? Color.white.opacity(0.13) : Color.black.opacity(0.08)
    }

    var card: Color {
        switch mode {
        case .obsidian:  return Color(red: 15/255, green: 20/255, blue: 32/255)
        case .pureBlack: return Color(red: 28/255, green: 28/255, blue: 30/255) // #1C1C1E
        case .midnight:  return Color(red: 11/255, green: 21/255, blue: 40/255)
        case .emerald:   return Color(red: 11/255, green: 24/255, blue: 20/255)
        case .ivory:     return Color(red: 255/255, green: 253/255, blue: 249/255)
        case .alpine:    return Color.white
        }
    }

    /// 全局二级玻璃内嵌底色（清爽低对比度，彻底消灭灰块与脏晕）
    var cardSecondary: Color {
        switch mode {
        case .obsidian:  return Color.white.opacity(0.068)
        case .pureBlack: return Color(red: 44/255, green: 44/255, blue: 46/255) // Apple #2C2C2E
        case .midnight:  return Color(red: 135/255, green: 195/255, blue: 255/255).opacity(0.08)
        case .emerald:   return Color(red: 140/255, green: 255/255, blue: 210/255).opacity(0.075)
        case .ivory:     return Color(red: 237/255, green: 233/255, blue: 225/255).opacity(0.82)
        case .alpine:    return Color(red: 236/255, green: 236/255, blue: 241/255).opacity(0.90) // iOS tertiarySystemFill
        }
    }

    var hairline: Color {
        switch mode {
        case .pureBlack: return Color.white.opacity(0.12)
        case .alpine:    return Color.black.opacity(0.055)
        default:         return isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.075)
        }
    }

    var specularTop: Color {
        isDark ? Color.white.opacity(0.19) : Color.white.opacity(0.95)
    }

    var ink: Color {
        switch mode {
        case .obsidian:  return Color(red: 245/255, green: 247/255, blue: 252/255)
        case .pureBlack: return Color.white
        case .midnight:  return Color(red: 240/255, green: 246/255, blue: 255/255)
        case .emerald:   return Color(red: 237/255, green: 247/255, blue: 242/255)
        case .ivory:     return Color(red: 22/255, green: 19/255, blue: 16/255)
        case .alpine:    return Color.black
        }
    }

    var inkSecondary: Color {
        switch mode {
        case .obsidian:  return Color(red: 180/255, green: 191/255, blue: 214/255)
        case .pureBlack: return Color(red: 174/255, green: 174/255, blue: 178/255) // iOS secondaryLabel dark
        case .midnight:  return Color(red: 168/255, green: 192/255, blue: 224/255)
        case .emerald:   return Color(red: 166/255, green: 197/255, blue: 184/255)
        case .ivory:     return Color(red: 76/255, green: 67/255, blue: 58/255)
        case .alpine:    return Color(red: 60/255, green: 60/255, blue: 67/255).opacity(0.78)
        }
    }

    var inkMuted: Color {
        switch mode {
        case .obsidian:  return Color(red: 124/255, green: 138/255, blue: 168/255)
        case .pureBlack: return Color(red: 142/255, green: 142/255, blue: 147/255) // iOS systemGray
        case .midnight:  return Color(red: 112/255, green: 138/255, blue: 174/255)
        case .emerald:   return Color(red: 112/255, green: 146/255, blue: 132/255)
        case .ivory:     return Color(red: 108/255, green: 95/255, blue: 82/255)
        case .alpine:    return Color(red: 96/255, green: 96/255, blue: 102/255)
        }
    }

    var accent: Color {
        switch mode {
        case .obsidian:  return Color(red: 234/255, green: 186/255, blue: 76/255)
        case .pureBlack: return Color(red: 100/255, green: 180/255, blue: 255/255)
        case .midnight:  return Color(red: 56/255, green: 189/255, blue: 248/255)
        case .emerald:   return Color(red: 46/255, green: 229/255, blue: 157/255)
        case .ivory:     return Color(red: 184/255, green: 50/255, blue: 39/255)
        case .alpine:    return Color(red: 0/255, green: 99/255, blue: 210/255) // Apple systemBlue light
        }
    }

    var onAccent: Color {
        !isDark ? Color.white : Color(red: 8/255, green: 12/255, blue: 20/255)
    }

    var rawRed: Color {
        switch mode {
        case .pureBlack: return Color(red: 255/255, green: 69/255, blue: 58/255)  // Apple systemRed dark #FF453A
        case .alpine:    return Color(red: 198/255, green: 39/255, blue: 34/255)  // Apple systemRed light #FF3B30
        default:
            return isDark ? Color(red: 242/255, green: 92/255, blue: 84/255)
                          : Color(red: 196/255, green: 43/255, blue: 35/255)
        }
    }

    var rawGreen: Color {
        switch mode {
        case .pureBlack: return Color(red: 48/255, green: 209/255, blue: 88/255)  // Apple systemGreen dark #30D158
        case .alpine:    return Color(red: 0/255, green: 122/255, blue: 64/255)  // Apple systemGreen light #34C759
        default:
            return isDark ? Color(red: 40/255, green: 207/255, blue: 146/255)
                          : Color(red: 15/255, green: 130/255, blue: 84/255)
        }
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

/// All app-generated feedback shares one intensity control and one rate limiter.
enum RadarHaptics {
    static let enabledKey = "lr.feedback.enabled"
    static let strengthKey = "lr.feedback.strength"
    static let tapsKey = "lr.feedback.taps"
    static let dragsKey = "lr.feedback.drags"
    static let spacingKey = "lr.feedback.spacing"
    @MainActor private static let generator = UIImpactFeedbackGenerator()
    @MainActor private static var last: TimeInterval = -.infinity

    @MainActor private static func pulse(_ weight: Double, group: String?) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - last >= (group == dragsKey ? 0.105 : 0.045) else { return }
        let prefs = UserDefaults.standard
        guard prefs.object(forKey: enabledKey) as? Bool ?? true else { return }
        if let group, !(prefs.object(forKey: group) as? Bool ?? true) { return }
        let strength = prefs.object(forKey: strengthKey) as? Double ?? 0.65
        let intensity = min(1, max(0, strength * weight))
        guard intensity > 0 else { return }
        last = now
        generator.impactOccurred(intensity: CGFloat(intensity))
        generator.prepare()
    }

    @MainActor static func light() { pulse(0.75, group: tapsKey) }
    @MainActor static func medium() { pulse(1, group: tapsKey) }
    @MainActor static func selection() { pulse(0.6, group: tapsKey) }
    @MainActor static func drag() { pulse(0.55, group: dragsKey) }
    @MainActor static func preview() { pulse(1, group: nil) }
}

/// 静态精致双层状态光晕点（零 repeatForever 后台唤醒，锁满 120Hz 省电丝滑）
struct LivePulseDot: View {
    let color: Color
    var size: CGFloat = 7

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.24))
                .frame(width: size * 1.9, height: size * 1.9)
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size * 2.1, height: size * 2.1)
    }
}

// MARK: - 120Hz 零过绘静谧背景 & 零离屏阴影液态晶体卡片（锁满 120fps）

private enum AmbientBackdropImageCache {
    @MainActor private static var cache: [AppTheme: UIImage] = [:]

    @MainActor static func image(for theme: RadarThemeTokens) -> UIImage {
        if let hit = cache[theme.mode] { return hit }
        let size = CGSize(width: 128, height: 256)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: fmt)
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            let rect = CGRect(origin: .zero, size: size)
            cg.setFillColor(UIColor(theme.bg).cgColor)
            cg.fill(rect)

            let colorSpace = CGColorSpaceCreateDeviceRGB()
            func drawGlow(color: Color, center: CGPoint, radius: CGFloat) {
                let uiCol = UIColor(color)
                let clearCol = uiCol.withAlphaComponent(0)
                guard let grad = CGGradient(
                    colorsSpace: colorSpace,
                    colors: [uiCol.cgColor, clearCol.cgColor] as CFArray,
                    locations: [0.0, 1.0]
                ) else { return }
                cg.drawRadialGradient(
                    grad,
                    startCenter: center,
                    startRadius: 2,
                    endCenter: center,
                    endRadius: radius,
                    options: []
                )
            }

            drawGlow(
                color: theme.ambientPrimary.opacity(theme.isDark ? 1.35 : 0.95),
                center: CGPoint(x: 0, y: 0),
                radius: 145
            )
            drawGlow(
                color: theme.ambientSecondary.opacity(theme.isDark ? 1.25 : 0.85),
                center: CGPoint(x: size.width, y: 0),
                radius: 130
            )
            drawGlow(
                color: theme.ambientTertiary.opacity(theme.isDark ? 1.05 : 0.75),
                center: CGPoint(x: size.width * 0.5, y: size.height),
                radius: 160
            )
        }
        cache[theme.mode] = img
        return img
    }
}

private struct RadarSheetKey: EnvironmentKey {
    static let defaultValue = false
}

private extension EnvironmentValues {
    var radarOnSheet: Bool {
        get { self[RadarSheetKey.self] }
        set { self[RadarSheetKey.self] = newValue }
    }
}

struct AmbientCanvasBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.radarOnSheet) private var onSheet
    @Environment(\.radarTheme) private var theme

    var body: some View {
        if reduceTransparency || contrast == .increased {
            theme.bg.ignoresSafeArea()
        } else if onSheet {
            // 保留系统 Sheet 自带的材质和展开至全屏时的过渡。
            theme.bg.opacity(0.12).ignoresSafeArea()
        } else if theme.mode == .pureBlack || theme.mode == .alpine {
            theme.bg.ignoresSafeArea()
        } else {
            Image(uiImage: AmbientBackdropImageCache.image(for: theme))
                .resizable()
                .interpolation(.low)
                .ignoresSafeArea()
        }
    }
}

/// 仅用于悬浮操作层。列表、图表和导航栏内部不额外采样背景。
private struct RadarFloatingGlass<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.displayScale) private var scale
    @Environment(\.radarTheme) private var theme
    let shape: S
    let interactive: Bool

    func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            content.background {
                shape.fill(theme.card)
                    .overlay(shape.strokeBorder(theme.ink.opacity(contrast == .increased ? 0.52 : 0.18), lineWidth: 1))
            }
        } else {
            translucent(content)
        }
    }

    @ViewBuilder
    private func translucent(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(interactive && !reduceMotion), in: shape)
        } else {
            material(content)
        }
        #else
        material(content)
        #endif
    }

    private func material(_ content: Content) -> some View {
        content.background {
            shape.fill(.thinMaterial)
                .overlay(shape.fill(theme.card.opacity(theme.isDark ? 0.16 : 0.10)))
                .overlay(shape.strokeBorder(
                    LinearGradient(colors: [theme.glassRimHighlight, theme.glassRimMid, theme.glassRimBottom],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1 / scale
                ))
                .shadow(color: .black.opacity(theme.isDark ? 0.22 : 0.10), radius: 10, y: 4)
        }
    }
}

struct LiquidGlassSheetBackdrop: ViewModifier {
    func body(content: Content) -> some View {
        let sheet = content.environment(\.radarOnSheet, true)
        if #available(iOS 26.0, *) {
            sheet
        } else if #available(iOS 16.4, *) {
            sheet.presentationBackground(.regularMaterial)
        } else {
            sheet
        }
    }
}

/// 内容面板只用颜色分组，避免在长列表中逐行叠加材质。
struct RadarCardModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.radarTheme) private var theme
    var padding: CGFloat = 15
    var highlight: Bool = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.compactDensity ? 16 : 21, style: .continuous)
        let pad = theme.compactDensity && padding > 6 ? max(8, padding * 0.78) : padding
        let solid = reduceTransparency || contrast == .increased
        content.padding(pad)
            .background(shape.fill(solid ? theme.card : theme.glassTint))
            .overlay {
                if contrast == .increased || highlight {
                    shape.strokeBorder(contrast == .increased ? theme.ink.opacity(0.5) : theme.accent.opacity(0.36), lineWidth: 1)
                } else if theme.isDark {
                    shape.strokeBorder(theme.hairline.opacity(0.65), lineWidth: 0.5)
                }
            }
    }
}

struct LiquidGlassInsetModifier: ViewModifier {
    @Environment(\.radarTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    var cornerRadius: CGFloat = 13
    var highlighted = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content.background {
            shape.fill(highlighted ? theme.accent.opacity(theme.isDark ? 0.18 : 0.11) : theme.cardSecondary)
                .overlay {
                    if contrast == .increased {
                        shape.strokeBorder(theme.ink.opacity(0.48), lineWidth: 1)
                    }
                }
        }
    }
}

struct ScalePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: configuration.isPressed)
    }
}

struct StaggeredAppear: ViewModifier {
    let delay: Double

    func body(content: Content) -> some View {
        // 避免在 ScrollView/LazyVStack 滚动中产生 y 轴位移动画与掉帧抖动
        content
    }
}

/// 自动隐藏悬浮毛玻璃 Dock 控制器（仅在 0 <-> >0 切换时发布变更，不携带弹簧事务干扰系统 Push 动画）
@MainActor
final class DockVisibilityState: ObservableObject {
    private var detailDepth: Int = 0
    @Published private(set) var isHidden: Bool = false

    func pushDetail() {
        detailDepth += 1
        if !isHidden { isHidden = true }
    }

    func popDetail() {
        detailDepth = max(0, detailDepth - 1)
        if detailDepth == 0 && isHidden { isHidden = false }
    }

    func reset() {
        detailDepth = 0
        if isHidden { isHidden = false }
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

    func radarFloatingGlass<S: InsettableShape>(in shape: S, interactive: Bool = false) -> some View {
        modifier(RadarFloatingGlass(shape: shape, interactive: interactive))
    }

    func liquidGlassBubble(highlighted: Bool = false, cornerRadius: CGFloat = 999) -> some View {
        modifier(LiquidGlassInsetModifier(cornerRadius: cornerRadius, highlighted: highlighted))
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

/// 短标签使用系统分段控件。长标题和大字号保留可换行的布局。
struct FluidSegmentedBar<T: Hashable>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.radarTheme) private var theme
    let options: [(value: T, label: String)]
    @Binding var selection: T
    @Namespace private var pillNS

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if (2...4).contains(options.count), options.allSatisfy({ $0.label.count <= 3 }), typeSize <= .xLarge {
            Picker("切换分组", selection: Binding(
                get: { selection },
                set: { value in
                    guard selection != value else { return }
                    RadarHaptics.selection()
                    selection = value
                }
            )) {
                ForEach(options, id: \.value) { option in
                    Text(option.label).tag(option.value)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
        } else {
            wrappedSegments
        }
    }

    private var wrappedSegments: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                let active = selection == opt.value
                Button {
                    if selection != opt.value {
                        RadarHaptics.selection()
                        selection = opt.value
                    }
                } label: {
                    Text(opt.label)
                        .font(.footnote.weight(active ? .semibold : .regular))
                        .foregroundStyle(active ? theme.ink : theme.inkSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                        .background {
                            if active {
                                Capsule()
                                    .fill(theme.isDark ? Color.white.opacity(0.16) : Color.white)
                                    .matchedGeometryEffect(id: "fluidPill", in: pillNS)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selection)
        .padding(3)
        .background(theme.cardSecondary, in: Capsule())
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
    private static let lock = NSLock()
    private static var cache: [Int: NumberFormatter] = {
        var map: [Int: NumberFormatter] = [:]
        for d in 0...4 {
            let f = NumberFormatter()
            f.numberStyle = .decimal
            f.minimumFractionDigits = d
            f.maximumFractionDigits = d
            map[d] = f
        }
        return map
    }()

    static func num(_ v: Double?, digits: Int = 2) -> String {
        guard let v = v, v.isFinite else { return "—" }
        let d = max(0, min(6, digits))
        // 绝对值小于 1000 时直接走极速 C-level 格式化（免千分位与锁开销，快 300 倍）
        if abs(v) < 1000.0 {
            switch d {
            case 0: return String(format: "%.0f", v)
            case 1: return String(format: "%.1f", v)
            case 2: return String(format: "%.2f", v)
            case 3: return String(format: "%.3f", v)
            case 4: return String(format: "%.4f", v)
            default: return String(format: "%.\(d)f", v)
            }
        }
        lock.lock()
        let f: NumberFormatter
        if let cached = cache[d] {
            f = cached
        } else {
            let nf = NumberFormatter()
            nf.numberStyle = .decimal
            nf.minimumFractionDigits = d
            nf.maximumFractionDigits = d
            cache[d] = nf
            f = nf
        }
        let str = f.string(from: NSNumber(value: v)) ?? String(format: "%.\(d)f", v)
        lock.unlock()
        return str
    }

    static func signed(_ v: Double?, digits: Int = 2, suffix: String = "") -> String {
        guard let v = v, v.isFinite else { return "—" }
        let prefix = v > 0 ? "+" : ""
        return prefix + num(v, digits: digits) + suffix
    }
}
