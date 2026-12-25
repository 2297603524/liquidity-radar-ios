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

    var bg: Color {
        switch self {
        case .obsidian: return Color(red: 7/255, green: 9/255, blue: 15/255)
        case .paper:    return Color(red: 245/255, green: 240/255, blue: 230/255)
        case .arctic:   return Color(red: 242/255, green: 245/255, blue: 249/255)
        }
    }

    var card: Color {
        switch self {
        case .obsidian: return Color(red: 16/255, green: 21/255, blue: 33/255)
        case .paper:    return Color(red: 255/255, green: 253/255, blue: 249/255)
        case .arctic:   return Color.white
        }
    }

    var cardSecondary: Color {
        switch self {
        case .obsidian: return Color(red: 23/255, green: 30/255, blue: 46/255)
        case .paper:    return Color(red: 242/255, green: 235/255, blue: 223/255)
        case .arctic:   return Color(red: 235/255, green: 240/255, blue: 247/255)
        }
    }

    var hairline: Color {
        self == .obsidian ? Color.white.opacity(0.085) : Color.black.opacity(0.075)
    }

    var ink: Color {
        switch self {
        case .obsidian: return Color(red: 242/255, green: 245/255, blue: 252/255)
        case .paper:    return Color(red: 23/255, green: 20/255, blue: 17/255)
        case .arctic:   return Color(red: 11/255, green: 19/255, blue: 36/255)
        }
    }

    var inkSecondary: Color {
        switch self {
        case .obsidian: return Color(red: 168/255, green: 180/255, blue: 204/255)
        case .paper:    return Color(red: 78/255, green: 70/255, blue: 62/255)
        case .arctic:   return Color(red: 64/255, green: 78/255, blue: 102/255)
        }
    }

    var inkMuted: Color {
        switch self {
        case .obsidian: return Color(red: 114/255, green: 128/255, blue: 158/255)
        case .paper:    return Color(red: 130/255, green: 119/255, blue: 108/255)
        case .arctic:   return Color(red: 112/255, green: 126/255, blue: 148/255)
        }
    }

    var accent: Color {
        switch self {
        case .obsidian: return Color(red: 229/255, green: 169/255, blue: 60/255)
        case .paper:    return Color(red: 191/255, green: 46/255, blue: 33/255)
        case .arctic:   return Color(red: 33/255, green: 84/255, blue: 229/255)
        }
    }

    /// A 股习惯：红涨绿跌
    var upRed: Color {
        self == .obsidian ? Color(red: 242/255, green: 92/255, blue: 80/255)
                          : Color(red: 204/255, green: 46/255, blue: 35/255)
    }

    var downGreen: Color {
        self == .obsidian ? Color(red: 40/255, green: 207/255, blue: 146/255)
                          : Color(red: 15/255, green: 132/255, blue: 88/255)
    }

    var blue: Color {
        self == .obsidian ? Color(red: 92/255, green: 148/255, blue: 255/255)
                          : Color(red: 33/255, green: 84/255, blue: 229/255)
    }

    var purple: Color {
        self == .obsidian ? Color(red: 167/255, green: 139/255, blue: 250/255)
                          : Color(red: 124/255, green: 58/255, blue: 237/255)
    }

    var teal: Color {
        self == .obsidian ? Color(red: 45/255, green: 212/255, blue: 191/255)
                          : Color(red: 13/255, green: 148/255, blue: 136/255)
    }

    var orange: Color {
        self == .obsidian ? Color(red: 251/255, green: 146/255, blue: 60/255)
                          : Color(red: 217/255, green: 119/255, blue: 6/255)
    }

    func semanticColor(_ key: String) -> Color {
        switch key {
        case "accent", "gold": return accent
        case "upRed", "red":   return upRed
        case "downGreen", "green": return downGreen
        case "blue":           return blue
        case "purple":         return purple
        case "teal":           return teal
        case "orange":         return orange
        default:               return accent
        }
    }

    func zoneColor(_ zone: String) -> Color {
        switch zone {
        case "low":  return downGreen
        case "high": return upRed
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
}

private struct RadarThemeKey: EnvironmentKey {
    static let defaultValue: AppTheme = .obsidian
}

extension EnvironmentValues {
    var radarTheme: AppTheme {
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
                    .shadow(color: Color.black.opacity(theme == .obsidian ? 0.28 : 0.05), radius: 10, x: 0, y: 4)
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
    let direction: Int // >0 up(red), <0 down(green), 0 neutral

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
