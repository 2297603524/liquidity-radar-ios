import SwiftUI

// MARK: - 5. 120Hz 超轻量 GPU Canvas 行内 Sparkline（Equatable 防无意义重绘）

struct SparklineChart: View, Equatable {
    let points: [TimePoint]
    let color: Color

    static func == (lhs: SparklineChart, rhs: SparklineChart) -> Bool {
        lhs.color == rhs.color && lhs.points.suffix(60).elementsEqual(rhs.points.suffix(60))
    }

    var body: some View {
        Canvas { ctx, size in
            let total = points.count
            guard total >= 2, size.width > 2, size.height > 2 else { return }
            let startIdx = max(0, total - 60)
            let spanCount = total - startIdx
            let maxSamples = 32
            let step = spanCount > maxSamples ? Double(spanCount - 1) / Double(maxSamples - 1) : 1.0
            let sampleCount = min(spanCount, maxSamples)

            var vals: [Double] = []
            vals.reserveCapacity(sampleCount)
            var lo = Double.greatestFiniteMagnitude
            var hi = -Double.greatestFiniteMagnitude
            for i in 0..<sampleCount {
                let idx = startIdx + min(spanCount - 1, Int((Double(i) * step).rounded()))
                let v = points[idx].value
                vals.append(v)
                if v < lo { lo = v }
                if v > hi { hi = v }
            }
            guard vals.count >= 2 else { return }
            let range = max(hi - lo, 1e-6)
            let padY: CGFloat = 2.0
            let drawH = max(1, size.height - padY * 2)
            let dx = size.width / CGFloat(vals.count - 1)

            var line = Path()
            for (i, v) in vals.enumerated() {
                let x = CGFloat(i) * dx
                let y = padY + drawH * CGFloat(1.0 - (v - lo) / range)
                if i == 0 {
                    line.move(to: CGPoint(x: x, y: y))
                } else {
                    line.addLine(to: CGPoint(x: x, y: y))
                }
            }

            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()

            ctx.fill(
                area,
                with: .linearGradient(
                    Gradient(colors: [color.opacity(0.26), color.opacity(0.0)]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
        .allowsHitTesting(false)
    }
}

struct RadialLiquidityGauge: View {
    @Environment(\.radarTheme) private var theme
    let title: String
    let value: Double
    let tag: String
    var customColor: Color? = nil

    private var clamped: Double { min(max(value, 0), 100) / 100.0 }
    private var ringColor: Color {
        if let c = customColor { return c }
        return value >= 55 ? theme.rawGreen : (value <= 35 ? theme.rawRed : theme.accent)
    }

    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                Circle()
                    .trim(from: 0.14, to: 0.86)
                    .stroke(theme.hairline, style: StrokeStyle(lineWidth: 7.5, lineCap: .round))
                    .rotationEffect(.degrees(90))
                Circle()
                    .trim(from: 0.14, to: 0.14 + 0.72 * clamped)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 7.5, lineCap: .round))
                    .rotationEffect(.degrees(90))
                VStack(spacing: 1) {
                    Text(Fmt.num(value, digits: 1))
                        .font(.system(size: 19, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(theme.ink)
                    Text(tag)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(ringColor)
                        .lineLimit(1)
                }
            }
            .frame(width: 78, height: 78)

            Text(title)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(theme.inkSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .liquidGlassBubble(cornerRadius: 17)
    }
}

struct LiquidityGaugeBar: View {
    @Environment(\.radarTheme) private var theme
    let title: String
    let value: Double
    let tag: String

    private var clamped: Double { min(max(value, 0), 100) / 100.0 }
    private var tagColor: Color { value >= 60 ? theme.rawRed : (value <= 30 ? theme.rawGreen : theme.accent) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                Spacer()
                Text(tag).font(.system(size: 10.5, weight: .bold)).foregroundStyle(tagColor)
                    .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(tagColor.opacity(0.15)))
            }
            Text("\(Fmt.num(value, digits: 1))%")
                .font(.system(size: 22, weight: .bold, design: .monospaced)).monospacedDigit()
                .foregroundStyle(theme.ink)
            Canvas { ctx, size in
                let barY = (size.height - 6) / 2
                let barRect = CGRect(x: 0, y: barY, width: size.width, height: 6)
                ctx.fill(
                    Path(roundedRect: barRect, cornerRadius: 3),
                    with: .linearGradient(
                        Gradient(colors: [theme.rawGreen, theme.accent, theme.rawRed]),
                        startPoint: CGPoint(x: 0, y: barY),
                        endPoint: CGPoint(x: size.width, y: barY)
                    )
                )
                let dotD: CGFloat = 13
                let dotX = max(0, min(size.width - dotD, size.width * CGFloat(clamped) - dotD / 2.0))
                let dotRect = CGRect(x: dotX, y: (size.height - dotD) / 2.0, width: dotD, height: dotD)
                ctx.fill(Path(ellipseIn: dotRect), with: .color(.white))
                ctx.stroke(Path(ellipseIn: dotRect), with: .color(theme.ink), lineWidth: 1.8)
            }
            .frame(height: 14)
        }
        .padding(12)
        .liquidGlassBubble(cornerRadius: 16)
    }
}
