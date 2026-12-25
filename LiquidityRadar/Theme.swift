import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case obsidian
    case paper
    case arctic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .obsidian: return "墨曜终端"
        case .paper:    return "金融时报"
        case .arctic:   return "极昼冰川"
        }
    }

    var subtitle: String {
        switch self {
        case .obsidian: return "深曜石机构暗色"
        case .paper:    return "暖白宣纸研究风"
        case .arctic:   return "纯净日光冰川白"
        }
    }

    var colorScheme: ColorScheme {
        self == .obsidian ? .dark : .light
    }
}

/// 统一视觉令牌：支持 3 大机构主题 × 红涨绿跌/绿涨红跌（富途/彭博标配）无缝热切换
struct RadarThemeTokens: Equatable {
    let mode: AppTheme
    let intlColors: Bool // false = A股/港股红涨绿跌, true = 国际/美股绿涨红跌

    var colorScheme: ColorScheme { mode.colorScheme }

    var bg: Color {
        switch mode {
        case .obsidian: return Color(red: 7/255, green: 9/255, blue: 15/255)
        case .paper:    return Color(red: 245/255, green: 240/255, blue: 230/255)
        case .arctic:   return Color(red: 242/255, green: 245/255, blue: 249/255)
        }
    }

    var card: Color {
        switch mode {
        case .obsidian: return Color(red: 16/255, green: 21/255, blue: 33/255)
        case .paper:    return Color(red: 255/255, green: 253/255, blue: 249/255)
        case .arctic:   return Color.white
        }
    }

    var cardSecondary: Color {
        switch mode {
        case .obsidian: return Color(red: 23/255, green: 30/255, blue: 46/255)
        case .paper:    return Color(red: 242/255, green: 235/255, blue: 223/255)
        case .arctic:   return Color(red: 235/255, green: 240/255, blue: 247/255)
        }
    }

    var hairline: Color {
        mode == .obsidian ? Color.white.opacity(0.085) : Color.black.opacity(0.075)
    }

    var ink: Color {
        switch mode {
        case .obsidian: return Color(red: 242/255, green: 245/255, blue: 252/255)
        case .paper:    return Color(red: 23/255, green: 20/255, blue: 17/255)
        case .arctic:   return Color(red: 11/255, green: 19/255, blue: 36/255)
        }
    }

    var inkSecondary: Color {
        switch mode {
        case .obsidian: return Color(red: 168/255, green: 180/255, blue: 204/255)
        case .paper:    return Color(red: 78/255, green: 70/255, blue: 62/255)
        case .arctic:   return Color(red: 64/255, green: 78/255, blue: 102/255)
        }
    }

    var inkMuted: Color {
        switch mode {
        case .obsidian: return Color(red: 114/255, green: 128/255, blue: 158/255)
        case .paper:    return Color(red: 130/255, green: 119/255, blue: 108/255)
        case .arctic:   return Color(red: 112/255, green: 126/255, blue: 148/255)
        }
    }

    var accent: Color {
        switch mode {
        case .obsidian: return Color(red: 229/255, green: 169/255, blue: 60/255)
        case .paper:    return Color(red: 191/255, green: 46/255, blue: 33/255)
        case .arctic:   return Color(red: 33/255, green: 84/255, blue: 229/255)
        }
    }

    /// 固定原色（用于不随涨跌习惯翻转的估值/警戒状态）
    var rawRed: Color {
        mode == .obsidian ? Color(red: 242/255, green: 92/255, blue: 80/255)
                          : Color(red: 204/255, green: 46/255, blue: 35/255)
    }

    var rawGreen: Color {
        mode == .obsidian ? Color(red: 40/255, green: 207/255, blue: 146/255)
                          : Color(red: 15/255, green: 132/255, blue: 88/255)
    }

    /// 跟随用户涨跌色彩偏好（默认红涨绿跌；开启国际模式后自动切换绿涨红跌）
    var upRed: Color { intlColors ? rawGreen : rawRed }
    var downGreen: Color { intlColors ? rawRed : rawGreen }

    var blue: Color {
        mode == .obsidian ? Color(red: 92/255, green: 148/255, blue: 255/255)
                          : Color(red: 33/255, green: 84/255, blue: 229/255)
    }

    var purple: Color {
        mode == .obsidian ? Color(red: 167/255, green: 139/255, blue: 250/255)
                          : Color(red: 124/255, green: 58/255, blue: 237/255)
    }

    var teal: Color {
        mode == .obsidian ? Color(red: 45/255, green: 212/255, blue: 191/255)
                          : Color(red: 13/255, green: 148/255, blue: 136/255)
    }

    var orange: Color {
        mode == .obsidian ? Color(red: 251/255, green: 146/255, blue: 60/255)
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
        default:                   return accent
        }
    }

    /// 估值区间色：始终以绿色表示低估安全边际、红色表示高估拥挤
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

    /// 估值热力矩阵单元格背景色（彭博/富途风格按分位深浅着色）
    func heatmapFill(pePct: Double) -> Color {
        if pePct < 15 {
            return rawGreen.opacity(mode == .obsidian ? 0.36 : 0.25)
        } else if pePct < 30 {
            return rawGreen.opacity(mode == .obsidian ? 0.20 : 0.14)
        } else if pePct < 70 {
            return accent.opacity(mode == .obsidian ? 0.16 : 0.12)
        } else if pePct < 85 {
            return rawRed.opacity(mode == .obsidian ? 0.22 : 0.15)
        } else {
            return rawRed.opacity(mode == .obsidian ? 0.38 : 0.26)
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

struct RadarCardModifier: ViewModifier {
    @Environment(\.radarTheme) private var theme
    var padding: CGFloat = 15

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(theme.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(theme.hairline, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(theme.mode == .obsidian ? 0.28 : 0.05), radius: 10, x: 0, y: 4)
            )
    }
}

extension View {
    func radarCard(padding: CGFloat = 15) -> some View {
        modifier(RadarCardModifier(padding: padding))
    }
}

struct DeltaPill: View {
    @Environment(\.radarTheme) private var theme
    let text: String
    let direction: Int // >0 涨, <0 跌, 0 平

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
            .background(
                Capsule().fill(fg.opacity(0.14))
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
