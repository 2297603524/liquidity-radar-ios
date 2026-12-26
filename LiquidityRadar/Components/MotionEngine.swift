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

/// 120Hz 轻量水平资金流 / 权重进度条（零 onAppear 动画重排，丝滑 120fps）
struct AnimatedFlowBar: View {
    let ratio: Double // 0...1
    let color: Color
    var height: CGFloat = 5.5

    private var clamped: Double { min(max(ratio, 0.02), 1.0) }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(color.opacity(0.14))
                Capsule()
                    .fill(color)
                    .frame(width: max(6, geo.size.width * clamped))
            }
        }
        .frame(height: height)
    }
}

/// A 股红绿涨跌宽度轻量对比条（零滚动入屏重排）
struct AnimatedBreadthBar: View {
    @Environment(\.radarTheme) private var theme
    let upRatio: Double // 0...100

    private var clamped: Double { min(max(upRatio, 4), 96) / 100.0 }

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 2.5) {
                Capsule()
                    .fill(theme.upRed)
                    .frame(width: max(8, geo.size.width * clamped))
                Capsule()
                    .fill(theme.downGreen)
            }
        }
        .frame(height: 7.5)
    }
}

/// 120Hz 奢华流金同步旋转环（取代普通系统灰圈）
struct SyncSpinRing: View {
    @Environment(\.radarTheme) private var theme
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
                withAnimation(.linear(duration: 0.85).repeatForever(autoreverses: false)) {
                    angle = 360
                }
            }
    }
}

/// 顶栏可上滑关闭的灵动悬浮 Toast 提示条
struct SwipeableToastPill: View {
    @Environment(\.radarTheme) private var theme
    let message: String
    let onDismiss: () -> Void
    @State private var dragY: CGFloat = 0

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(theme.rawGreen)
            Text(message)
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(theme.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 9.5)
        .liquidGlassBubble(highlighted: true)
        .shadow(color: Color.black.opacity(0.28), radius: 16, x: 0, y: 7)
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
                        withAnimation(RadarMotion.elastic) { dragY = 0 }
                    }
                }
        )
        .onTapGesture { onDismiss() }
    }
}
