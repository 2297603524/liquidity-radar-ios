import SwiftUI
import UIKit

// MARK: - 120Hz ProMotion 旗舰动效组件库（纯 GPU 加速 · 零滚动阻塞 · 尊重减弱动态效果）

/// 零遮罩直出（避免 ScrollView 内对 Swift Charts 施加 GeometryReader + mask 离屏重绘导致掉帧）
struct ChartRevealModifier<T: Equatable>: ViewModifier {
    let trigger: T

    func body(content: Content) -> some View {
        content
    }
}

extension View {
    func chartReveal<T: Equatable>(trigger: T) -> some View {
        modifier(ChartRevealModifier(trigger: trigger))
    }
}

/// 120Hz 轻量水平资金流 / 权重进度条（零 GeometryReader 布局重排，纯 GPU 缩放）
struct AnimatedFlowBar: View {
    let ratio: Double // 0...1
    let color: Color
    var height: CGFloat = 5.5

    private var clamped: Double { min(max(ratio, 0.02), 1.0) }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(color.opacity(0.14))
            Capsule()
                .fill(color)
                .scaleEffect(x: clamped, y: 1, anchor: .leading)
        }
        .clipShape(Capsule())
        .frame(height: height)
    }
}

/// A 股红绿涨跌宽度轻量对比条（零 GeometryReader，纯 Canvas 120fps）
struct AnimatedBreadthBar: View {
    @Environment(\.radarTheme) private var theme
    let upRatio: Double // 0...100

    private var clamped: Double { min(max(upRatio, 4), 96) / 100.0 }

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let gap: CGFloat = 2.5
            let leftW = max(8, (w - gap) * clamped)
            let rightX = leftW + gap
            let rightW = max(4, w - rightX)
            let leftRect = CGRect(x: 0, y: 0, width: leftW, height: h)
            let rightRect = CGRect(x: rightX, y: 0, width: rightW, height: h)
            ctx.fill(Path(roundedRect: leftRect, cornerRadius: h / 2), with: .color(theme.upRed))
            ctx.fill(Path(roundedRect: rightRect, cornerRadius: h / 2), with: .color(theme.downGreen))
        }
        .frame(height: 7.5)
    }
}

/// 120Hz 奢华流金同步旋转环（取代普通系统灰圈）
struct SyncSpinRing: View {
    @Environment(\.radarTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var size: CGFloat = 16
    @State private var angle: Double = 0

    var body: some View {
        Circle()
            .trim(from: 0.08, to: 0.78)
            .stroke(
                AngularGradient(
                    colors: [theme.accent.opacity(0.1), theme.accent],
                    center: .center
                ),
                style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
            )
            .frame(width: size, height: size)
            .rotationEffect(.degrees(angle))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 0.85).repeatForever(autoreverses: false)) {
                    angle = 360
                }
            }
            .onDisappear {
                withAnimation(nil) {
                    angle = 0
                }
            }
    }
}

/// 顶栏可上滑关闭的灵动悬浮 Toast 提示条
struct SwipeableToastPill: View {
    @Environment(\.radarTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let message: String
    let onDismiss: () -> Void
    @State private var dragY: CGFloat = 0

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(theme.rawGreen)
            Text(message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 11)
        .radarFloatingGlass(in: Capsule())
        .padding(.horizontal, 16)
        .offset(y: min(dragY, 10))
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { v in
                    if v.translation.height < 0 { dragY = v.translation.height }
                }
                .onEnded { v in
                    if v.translation.height < -24 {
                        onDismiss()
                    } else {
                        withAnimation(reduceMotion ? nil : RadarMotion.elastic) { dragY = 0 }
                    }
                }
        )
        .onTapGesture { onDismiss() }
    }
}
