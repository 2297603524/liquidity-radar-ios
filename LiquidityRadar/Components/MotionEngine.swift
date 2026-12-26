import SwiftUI
import UIKit

// MARK: - 120Hz ProMotion 旗舰动效组件库（纯 GPU 加速 · 零滚动阻塞 · 尊重减弱动态效果）

/// Apple Stocks 同款图表从左到右丝滑扫掠显现（切换周期或首次呈现时触发）
struct ChartRevealModifier<T: Equatable>: ViewModifier {
    let trigger: T
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .mask(
                GeometryReader { geo in
                    Rectangle()
                        .frame(width: max(0, geo.size.width * progress), height: geo.size.height + 24)
                        .offset(y: -12)
                }
            )
            .onAppear {
                if reduceMotion {
                    progress = 1
                } else {
                    progress = 0.01
                    withAnimation(.spring(response: 0.48, dampingFraction: 0.88)) {
                        progress = 1
                    }
                }
            }
            .onChange(of: trigger) { _ in
                if reduceMotion {
                    progress = 1
                } else {
                    progress = 0.08
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.88)) {
                        progress = 1
                    }
                }
            }
    }
}

extension View {
    func chartReveal<T: Equatable>(trigger: T) -> some View {
        modifier(ChartRevealModifier(trigger: trigger))
    }
}

/// 120Hz 弹性水平资金流 / 权重进度条（支持切换方向时丝滑形变）
struct AnimatedFlowBar: View {
    let ratio: Double // 0...1
    let color: Color
    var height: CGFloat = 5.5
    @State private var shownRatio: Double = 0

    private var clamped: Double { min(max(ratio, 0.02), 1.0) }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(color.opacity(0.14))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.75), color],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(6, geo.size.width * shownRatio))
            }
        }
        .frame(height: height)
        .onAppear {
            withAnimation(RadarMotion.hero) {
                shownRatio = clamped
            }
        }
        .onChange(of: ratio) { _ in
            withAnimation(RadarMotion.fluid) {
                shownRatio = clamped
            }
        }
    }
}

/// A 股红绿涨跌宽度丝滑动态对比条
struct AnimatedBreadthBar: View {
    @Environment(\.radarTheme) private var theme
    let upRatio: Double // 0...100
    @State private var animatedUp: Double = 50

    private var clamped: Double { min(max(upRatio, 4), 96) / 100.0 }

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 2.5) {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [theme.upRed.opacity(0.85), theme.upRed],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(8, geo.size.width * animatedUp))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [theme.downGreen, theme.downGreen.opacity(0.82)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            }
        }
        .frame(height: 7.5)
        .onAppear {
            withAnimation(RadarMotion.hero) {
                animatedUp = clamped
            }
        }
        .onChange(of: upRatio) { _ in
            withAnimation(RadarMotion.fluid) {
                animatedUp = clamped
            }
        }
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
