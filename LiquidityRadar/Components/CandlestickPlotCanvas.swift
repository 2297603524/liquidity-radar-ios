import SwiftUI

// MARK: - K 线隔离读数头（仅此视图响应 120Hz 拖动）

struct KlineHeaderReadout: View {
    @Environment(\.radarTheme) private var theme
    @ObservedObject var scrub: KlineScrubStore
    let cache: KlineRenderCache
    let unit: String
    let digits: Int

    private func pctChange(_ bar: OHLCVBar) -> Double? {
        let src = cache.source
        let idx = scrub.scrubbedSourceIndex ?? (src.count - 1)
        guard idx > 0, idx < src.count else { return nil }
        let prev = src[idx - 1].close
        guard abs(prev) > 1e-9 else { return nil }
        return (bar.close / prev - 1.0) * 100.0
    }

    var body: some View {
        if let b = scrub.scrubbedBar ?? cache.visibleBars.last {
            let chg = pctChange(b) ?? ((b.open > 0) ? (b.close / b.open - 1.0) * 100.0 : 0)
            let col = chg >= 0 ? theme.upRed : theme.downGreen
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(Fmt.num(b.close, digits: digits) + unit)
                        .font(.system(size: 25, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(col)
                    DeltaPill(text: Fmt.signed(chg, digits: 2, suffix: "%"), direction: chg > 0 ? 1 : (chg < 0 ? -1 : 0))
                    Spacer()
                    Text(scrub.scrubbedBar != nil ? "● \(b.dateStr)" : "\(b.dateStr) · 长按查K线")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(scrub.scrubbedBar != nil ? theme.accent : theme.inkMuted)
                }
                HStack(spacing: 10) {
                    ohlcChip("开", Fmt.num(b.open, digits: digits))
                    ohlcChip("高", Fmt.num(b.high, digits: digits), theme.upRed)
                    ohlcChip("低", Fmt.num(b.low, digits: digits), theme.downGreen)
                    if b.volume > 0 { ohlcChip("量", formatVol(b.volume)) }
                    if cache.autoAggregated {
                        Spacer()
                        Text("自动\(cache.usedPeriod.rawValue)聚合")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(theme.blue)
                    }
                }
            }
        }
    }

    private func ohlcChip(_ label: String, _ val: String, _ color: Color? = nil) -> some View {
        HStack(spacing: 3) {
            Text(label).font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            Text(val).font(.system(size: 11, weight: .semibold, design: .monospaced)).monospacedDigit().foregroundStyle(color ?? theme.inkSecondary)
        }
    }

    private func formatVol(_ v: Double) -> String {
        if v >= 1e8 { return String(format: "%.2f亿", v / 1e8) }
        if v >= 1e4 { return String(format: "%.0f万", v / 1e4) }
        return String(format: "%.0f", v)
    }
}

struct KlineSubReadout: View {
    @Environment(\.radarTheme) private var theme
    @ObservedObject var scrub: KlineScrubStore
    let cache: KlineRenderCache
    let subPanel: Int

    var body: some View {
        let activeBar = scrub.scrubbedBar ?? cache.visibleBars.last
        let dt = activeBar?.dateStr ?? ""
        if subPanel == 1, let m = cache.macdByDate[dt] {
            Text("DIF \(Fmt.num(m.dif, digits: 2))  DEA \(Fmt.num(m.dea, digits: 2))")
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkSecondary).lineLimit(1)
        } else if subPanel == 2, let r = cache.rsiByDate[dt] {
            let col = r >= 70 ? theme.rawRed : (r <= 30 ? theme.rawGreen : theme.purple)
            Text("RSI(14) \(Fmt.num(r, digits: 1))")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
        } else if subPanel == 3, let k = cache.kdjByDate[dt] {
            Text("K \(Fmt.num(k.k, digits: 0)) D \(Fmt.num(k.d, digits: 0)) J \(Fmt.num(k.j, digits: 0))")
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkSecondary)
        } else if subPanel == 0, let b = activeBar {
            let v = b.volume
            let txt = v >= 1e8 ? String(format: "%.2f亿", v / 1e8) : (v >= 1e4 ? String(format: "%.0f万", v / 1e4) : String(format: "%.0f", v))
            Text("VOL \(txt)")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
        }
    }
}

// MARK: - 纯 GPU Canvas K 线主画布（Equatable 锁定，拖动零重绘）

struct CandlestickPlotCanvas: View, Equatable {
    let cache: KlineRenderCache
    let digits: Int
    let showMA5: Bool
    let showMA20: Bool
    let showMA60: Bool
    let showBoll: Bool
    let theme: RadarThemeTokens

    static func == (lhs: CandlestickPlotCanvas, rhs: CandlestickPlotCanvas) -> Bool {
        lhs.cache.signature == rhs.cache.signature
            && lhs.digits == rhs.digits
            && lhs.showMA5 == rhs.showMA5
            && lhs.showMA20 == rhs.showMA20
            && lhs.showMA60 == rhs.showMA60
            && lhs.showBoll == rhs.showBoll
            && lhs.theme == rhs.theme
    }

    static let rightAxisWidth: CGFloat = 52
    static let bottomAxisHeight: CGFloat = 18
    static let topPad: CGFloat = 6

    var body: some View {
        Canvas { ctx, size in
            let bars = cache.visibleBars
            guard !bars.isEmpty, size.width > Self.rightAxisWidth + 10, size.height > 40 else { return }

            let plotW = size.width - Self.rightAxisWidth
            let plotH = size.height - Self.bottomAxisHeight - Self.topPad
            let lo = cache.priceMin
            let span = max(cache.priceMax - lo, 1e-6)
            let count = bars.count
            let slotW = plotW / CGFloat(max(count, 1))
            let bodyW = max(1.6, min(7.0, slotW * 0.66))

            func xPos(_ i: Int) -> CGFloat {
                (CGFloat(i) + 0.5) * slotW
            }
            func yPos(_ val: Double) -> CGFloat {
                Self.topPad + plotH * CGFloat(1.0 - (val - lo) / span)
            }

            // 1. 水平网格与右侧价格刻度
            let ticks = 4
            for t in 0..<ticks {
                let frac = CGFloat(t) / CGFloat(ticks - 1)
                let y = Self.topPad + plotH * frac
                var grid = Path()
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: plotW, y: y))
                ctx.stroke(grid, with: .color(theme.hairline), lineWidth: 0.55)

                let priceVal = cache.priceMax - Double(frac) * span
                let txt = Text(Fmt.num(priceVal, digits: digits))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(theme.inkMuted)
                ctx.draw(ctx.resolve(txt), at: CGPoint(x: plotW + 4, y: y), anchor: .leading)
            }

            // 2. 底部日期刻度（4 个均分点）
            let dateIndices: [Int] = count <= 3
                ? Array(0..<count)
                : [0, count / 3, (count * 2) / 3, count - 1]
            for idx in dateIndices {
                let label = String(bars[idx].dateStr.suffix(5))
                let txt = Text(label)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(theme.inkMuted)
                let anchor: UnitPoint = idx == 0 ? .leading : (idx == count - 1 ? .trailing : .center)
                ctx.draw(ctx.resolve(txt), at: CGPoint(x: xPos(idx), y: size.height - 8), anchor: anchor)
            }

            // 3. BOLL 布林带填充与上下轨
            if showBoll && !cache.bollByDate.isEmpty {
                var upPath = Path()
                var dnPath = Path()
                var upperPts: [CGPoint] = []
                var lowerPts: [CGPoint] = []
                for (i, b) in bars.enumerated() {
                    if let bp = cache.bollByDate[b.dateStr] {
                        let ptU = CGPoint(x: xPos(i), y: yPos(bp.upper))
                        let ptL = CGPoint(x: xPos(i), y: yPos(bp.lower))
                        if upperPts.isEmpty {
                            upPath.move(to: ptU)
                            dnPath.move(to: ptL)
                        } else {
                            upPath.addLine(to: ptU)
                            dnPath.addLine(to: ptL)
                        }
                        upperPts.append(ptU)
                        lowerPts.append(ptL)
                    }
                }
                if upperPts.count >= 2 {
                    var band = Path()
                    band.move(to: upperPts[0])
                    for p in upperPts.dropFirst() { band.addLine(to: p) }
                    for p in lowerPts.reversed() { band.addLine(to: p) }
                    band.closeSubpath()
                    ctx.fill(band, with: .color(theme.blue.opacity(0.09)))
                    ctx.stroke(upPath, with: .color(theme.blue.opacity(0.55)), style: StrokeStyle(lineWidth: 0.9, dash: [3, 3]))
                    ctx.stroke(dnPath, with: .color(theme.blue.opacity(0.55)), style: StrokeStyle(lineWidth: 0.9, dash: [3, 3]))
                }
            }

            // 4. 蜡烛影线与实体（红涨/绿跌批量绘制，极速单 Pass）
            var upWicks = Path(), dnWicks = Path()
            var upBodies = Path(), dnBodies = Path()
            for (i, b) in bars.enumerated() {
                let x = xPos(i)
                let yHi = yPos(b.high)
                let yLo = yPos(b.low)
                let yO = yPos(b.open)
                let yC = yPos(b.close)
                let top = min(yO, yC)
                let h = max(1.2, abs(yC - yO))
                let rect = CGRect(x: x - bodyW / 2, y: top, width: bodyW, height: h)
                if b.isUp {
                    upWicks.move(to: CGPoint(x: x, y: yHi))
                    upWicks.addLine(to: CGPoint(x: x, y: yLo))
                    upBodies.addRect(rect)
                } else {
                    dnWicks.move(to: CGPoint(x: x, y: yHi))
                    dnWicks.addLine(to: CGPoint(x: x, y: yLo))
                    dnBodies.addRect(rect)
                }
            }
            ctx.stroke(upWicks, with: .color(theme.upRed), lineWidth: 1.0)
            ctx.stroke(dnWicks, with: .color(theme.downGreen), lineWidth: 1.0)
            ctx.fill(upBodies, with: .color(theme.upRed))
            ctx.fill(dnBodies, with: .color(theme.downGreen))

            // 5. MA5 / MA20 / MA60 均线折线
            func drawMA(_ map: [String: Double], color: Color, width: CGFloat) {
                guard !map.isEmpty else { return }
                var path = Path()
                var started = false
                for (i, b) in bars.enumerated() {
                    if let v = map[b.dateStr] {
                        let pt = CGPoint(x: xPos(i), y: yPos(v))
                        if !started { path.move(to: pt); started = true }
                        else { path.addLine(to: pt) }
                    }
                }
                if started {
                    ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                }
            }
            if showMA5 { drawMA(cache.ma5ByDate, color: theme.accent, width: 1.15) }
            if showMA20 { drawMA(cache.ma20ByDate, color: theme.orange, width: 1.25) }
            if showMA60 { drawMA(cache.ma60ByDate, color: theme.purple, width: 1.25) }
        }
        .allowsHitTesting(false)
    }
}

struct KlineCrosshairOverlay: View {
    @ObservedObject var scrub: KlineScrubStore
    let cache: KlineRenderCache
    let theme: RadarThemeTokens

    var body: some View {
        GeometryReader { geo in
            let plotW = max(1, geo.size.width - CandlestickPlotCanvas.rightAxisWidth)
            let plotH = max(1, geo.size.height - CandlestickPlotCanvas.bottomAxisHeight - CandlestickPlotCanvas.topPad)
            let count = cache.visibleBars.count

            ZStack {
                if let idx = scrub.scrubbedVisibleIndex, idx >= 0, idx < count {
                    let b = cache.visibleBars[idx]
                    let slotW = plotW / CGFloat(max(count, 1))
                    let sx = (CGFloat(idx) + 0.5) * slotW
                    let span = max(cache.priceMax - cache.priceMin, 1e-6)
                    let sy = CandlestickPlotCanvas.topPad + plotH * CGFloat(1.0 - (b.close - cache.priceMin) / span)

                    Canvas { ctx, _ in
                        var vLine = Path()
                        vLine.move(to: CGPoint(x: sx, y: CandlestickPlotCanvas.topPad))
                        vLine.addLine(to: CGPoint(x: sx, y: CandlestickPlotCanvas.topPad + plotH))
                        ctx.stroke(vLine, with: .color(theme.accent), style: StrokeStyle(lineWidth: 1.0, dash: [3, 3]))

                        var hLine = Path()
                        hLine.move(to: CGPoint(x: 0, y: sy))
                        hLine.addLine(to: CGPoint(x: plotW, y: sy))
                        ctx.stroke(hLine, with: .color(theme.inkMuted.opacity(0.6)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))

                        ctx.fill(Path(ellipseIn: CGRect(x: sx - 3.5, y: sy - 3.5, width: 7, height: 7)), with: .color(theme.accent))
                    }
                    .allowsHitTesting(false)
                }

                ChartScrubOverlay(
                    onBegin: { _ in
                        RadarHaptics.drag()
                    },
                    onChange: { loc in
                        guard count > 0, plotW > 0 else { return }
                        let clampedX = min(max(loc.x, 0), plotW - 0.01)
                        let idx = min(count - 1, max(0, Int(floor(clampedX / (plotW / CGFloat(count))))))
                        let hit = cache.visibleBars[idx]
                        if hit.dateStr != scrub.lastHapticDate {
                            scrub.lastHapticDate = hit.dateStr
                            RadarHaptics.drag()
                        }
                        if scrub.scrubbedVisibleIndex != idx {
                            scrub.hit = .init(bar: hit, visible: idx, source: cache.sourceIndexByDate[hit.dateStr])
                        }
                    },
                    onEnd: {
                        scrub.clear()
                    }
                )
            }
        }
    }
}

// MARK: - 纯 GPU Canvas 副图（VOL / MACD / RSI-14 / KDJ）

struct KlineSubPlotCanvas: View, Equatable {
    let cache: KlineRenderCache
    let subPanel: Int
    let theme: RadarThemeTokens

    static func == (lhs: KlineSubPlotCanvas, rhs: KlineSubPlotCanvas) -> Bool {
        lhs.cache.signature == rhs.cache.signature
            && lhs.subPanel == rhs.subPanel
            && lhs.theme == rhs.theme
    }

    var body: some View {
        Canvas { ctx, size in
            let bars = cache.visibleBars
            guard !bars.isEmpty, size.width > CandlestickPlotCanvas.rightAxisWidth + 10, size.height > 20 else { return }
            let plotW = size.width - CandlestickPlotCanvas.rightAxisWidth
            let padY: CGFloat = 6
            let plotH = max(1, size.height - padY * 2)
            let count = bars.count
            let slotW = plotW / CGFloat(max(count, 1))
            let barW = max(1.4, min(6.0, slotW * 0.65))

            func xPos(_ i: Int) -> CGFloat { (CGFloat(i) + 0.5) * slotW }
            func drawRefLine(_ y: CGFloat, color: Color, label: String) {
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y))
                line.addLine(to: CGPoint(x: plotW, y: y))
                ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))
                let txt = Text(label).font(.system(size: 8.5, design: .monospaced)).foregroundColor(theme.inkMuted)
                ctx.draw(ctx.resolve(txt), at: CGPoint(x: plotW + 4, y: y), anchor: .leading)
            }

            if subPanel == 0 && cache.hasVolume {
                let maxV = cache.maxVolume
                var upPath = Path(), dnPath = Path()
                for (i, b) in bars.enumerated() where b.volume > 0 {
                    let h = max(1.0, plotH * CGFloat(b.volume / maxV))
                    let rect = CGRect(x: xPos(i) - barW / 2, y: padY + plotH - h, width: barW, height: h)
                    if b.isUp { upPath.addRect(rect) } else { dnPath.addRect(rect) }
                }
                ctx.fill(upPath, with: .color(theme.upRed.opacity(0.8)))
                ctx.fill(dnPath, with: .color(theme.downGreen.opacity(0.8)))
                let topLabel = maxV >= 1e8 ? String(format: "%.1f亿", maxV / 1e8) : (maxV >= 1e4 ? String(format: "%.0f万", maxV / 1e4) : String(format: "%.0f", maxV))
                drawRefLine(padY, color: theme.hairline, label: topLabel)
            } else if subPanel == 1 {
                let lim = cache.macdAbsMax
                func yM(_ v: Double) -> CGFloat { padY + plotH * CGFloat(0.5 - v / (2.0 * lim)) }
                let zeroY = yM(0)
                drawRefLine(zeroY, color: theme.inkMuted.opacity(0.5), label: "0")
                var upBars = Path(), dnBars = Path()
                var difPath = Path(), deaPath = Path()
                var started = false
                for (i, b) in bars.enumerated() {
                    if let m = cache.macdByDate[b.dateStr] {
                        let x = xPos(i)
                        let yH = yM(m.hist)
                        let rect = CGRect(x: x - barW * 0.42, y: min(yH, zeroY), width: max(1.2, barW * 0.84), height: max(1.0, abs(yH - zeroY)))
                        if m.hist >= 0 { upBars.addRect(rect) } else { dnBars.addRect(rect) }
                        let pDif = CGPoint(x: x, y: yM(m.dif))
                        let pDea = CGPoint(x: x, y: yM(m.dea))
                        if !started { difPath.move(to: pDif); deaPath.move(to: pDea); started = true }
                        else { difPath.addLine(to: pDif); deaPath.addLine(to: pDea) }
                    }
                }
                ctx.fill(upBars, with: .color(theme.upRed.opacity(0.75)))
                ctx.fill(dnBars, with: .color(theme.downGreen.opacity(0.75)))
                if started {
                    ctx.stroke(difPath, with: .color(theme.accent), lineWidth: 1.2)
                    ctx.stroke(deaPath, with: .color(theme.blue), lineWidth: 1.2)
                }
            } else if subPanel == 2 {
                func yR(_ v: Double) -> CGFloat { padY + plotH * CGFloat(1.0 - min(max(v, 0), 100) / 100.0) }
                drawRefLine(yR(70), color: theme.rawRed.opacity(0.55), label: "70")
                drawRefLine(yR(30), color: theme.rawGreen.opacity(0.55), label: "30")
                var path = Path()
                var started = false
                for (i, b) in bars.enumerated() {
                    if let r = cache.rsiByDate[b.dateStr] {
                        let pt = CGPoint(x: xPos(i), y: yR(r))
                        if !started { path.move(to: pt); started = true }
                        else { path.addLine(to: pt) }
                    }
                }
                if started { ctx.stroke(path, with: .color(theme.purple), lineWidth: 1.5) }
            } else {
                func yK(_ v: Double) -> CGFloat { padY + plotH * CGFloat(1.0 - min(max(v, -10), 110) / 120.0) }
                drawRefLine(yK(80), color: theme.rawRed.opacity(0.5), label: "80")
                drawRefLine(yK(20), color: theme.rawGreen.opacity(0.5), label: "20")
                var kP = Path(), dP = Path(), jP = Path()
                var started = false
                for (i, b) in bars.enumerated() {
                    if let k = cache.kdjByDate[b.dateStr] {
                        let x = xPos(i)
                        let pk = CGPoint(x: x, y: yK(k.k))
                        let pd = CGPoint(x: x, y: yK(k.d))
                        let pj = CGPoint(x: x, y: yK(k.j))
                        if !started { kP.move(to: pk); dP.move(to: pd); jP.move(to: pj); started = true }
                        else { kP.addLine(to: pk); dP.addLine(to: pd); jP.addLine(to: pj) }
                    }
                }
                if started {
                    ctx.stroke(kP, with: .color(theme.accent), lineWidth: 1.2)
                    ctx.stroke(dP, with: .color(theme.blue), lineWidth: 1.2)
                    ctx.stroke(jP, with: .color(theme.purple), lineWidth: 1.05)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct KlineSubCrosshairOverlay: View {
    @ObservedObject var scrub: KlineScrubStore
    let barCount: Int
    let theme: RadarThemeTokens

    var body: some View {
        if let idx = scrub.scrubbedVisibleIndex, idx >= 0, idx < barCount {
            Canvas { ctx, size in
                let plotW = max(1, size.width - CandlestickPlotCanvas.rightAxisWidth)
                let slotW = plotW / CGFloat(max(barCount, 1))
                let sx = (CGFloat(idx) + 0.5) * slotW
                var vLine = Path()
                vLine.move(to: CGPoint(x: sx, y: 0))
                vLine.addLine(to: CGPoint(x: sx, y: size.height))
                ctx.stroke(vLine, with: .color(theme.accent.opacity(0.85)), style: StrokeStyle(lineWidth: 0.9, dash: [3, 3]))
            }
            .allowsHitTesting(false)
        }
    }
}
