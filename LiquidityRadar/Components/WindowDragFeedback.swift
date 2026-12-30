import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Observe direct touches in this scene, including sheets. Never recognize a competing gesture.
private final class DragObserver: UIGestureRecognizer {
    private weak var finger: UITouch?
    private var anchor = CGPoint.zero
    private var distance: CGFloat = 12
    private var spacing: CGFloat = 96

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard finger == nil, touches.count == 1, let first = touches.first,
              first.type == .direct else { state = .failed; return }
        finger = first
        distance = 12
        let step = UserDefaults.standard.object(forKey: RadarHaptics.spacingKey) as? Double ?? 96
        spacing = CGFloat(min(180, max(40, step)))
        anchor = first.location(in: view)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        let point = finger.location(in: view)
        guard hypot(point.x - anchor.x, point.y - anchor.y) >= distance else { return }
        anchor = point
        distance = spacing
        RadarHaptics.drag()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
    override func reset() {
        super.reset()
        finger = nil
    }
}

struct WindowDragFeedback: UIViewRepresentable {
    final class Anchor: UIView {
        private let feedback = DragObserver(target: nil, action: nil)

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            guard let window else { return }
            feedback.cancelsTouchesInView = false
            feedback.delaysTouchesBegan = false
            feedback.delaysTouchesEnded = false
            window.addGestureRecognizer(feedback)
        }

        func detach() { feedback.view?.removeGestureRecognizer(feedback) }
    }

    func makeUIView(context: Context) -> Anchor {
        let anchor = Anchor()
        anchor.isUserInteractionEnabled = false
        anchor.isAccessibilityElement = false
        return anchor
    }

    func updateUIView(_ uiView: Anchor, context: Context) {}
    static func dismantleUIView(_ uiView: Anchor, coordinator: ()) { uiView.detach() }
}

struct FeedbackPreferences: View {
    @Environment(\.radarTheme) private var theme
    @AppStorage(RadarHaptics.enabledKey) private var enabled = true
    @AppStorage(RadarHaptics.strengthKey) private var strength = 0.65
    @AppStorage(RadarHaptics.tapsKey) private var taps = true
    @AppStorage(RadarHaptics.dragsKey) private var drags = true
    @AppStorage(RadarHaptics.spacingKey) private var spacing = 96.0
    @AppStorage("lr.account.hideSummary") private var hideSummary = false
    @AppStorage("lr.account.showResearch") private var research = true
    @AppStorage("lr.account.industryLimit") private var limit = 30.0

    var body: some View {
        Section {
            Toggle("App 触感反馈", isOn: $enabled)
            if enabled {
                VStack(alignment: .leading) {
                    LabeledContent("全局振动强度", value: "\(Int((strength * 100).rounded()))%")
                    Slider(value: $strength, in: 0...1, step: 0.05, onEditingChanged: { editing in
                        if !editing { RadarHaptics.preview() }
                    }).accessibilityLabel("全局振动强度")
                }
                Toggle("点击与选择", isOn: $taps)
                Toggle("滚动、拖动与图表查价", isOn: $drags)
                if drags {
                    Picker("连续滑动反馈", selection: $spacing) {
                        Text("稀疏").tag(160.0)
                        Text("标准").tag(96.0)
                        Text("密集").tag(48.0)
                    }
                }
                Button("试一下当前强度") { RadarHaptics.preview() }
                    .disabled(strength <= 0)
            }
            Button("恢复默认触感") {
                enabled = true
                strength = 0.65
                taps = true
                drags = true
                spacing = 96
            }
        } header: {
            Label("触感与振动", systemImage: "waveform")
        } footer: {
            Text("强度为 0 时关闭 App 主动触感。系统控件的原生反馈由 iOS 管理，实际效果取决于设备与系统设置。")
        }
        .tint(theme.accent).listRowBackground(theme.glassListRow)

        Section {
            Toggle("隐藏账户摘要金额", isOn: $hideSummary)
            Toggle("显示 A 股持仓透视", isOn: $research)
            if research {
                Stepper("行业占比提醒线 \(Int(limit))%", value: $limit, in: 5...100, step: 5)
            }
        } header: {
            Label("持仓账本", systemImage: "wallet.pass")
        } footer: {
            Text("隐藏摘要后仍可查看单笔明细。行业市值达到设定的总资产占比时，在账本内标记。")
        }
        .tint(theme.accent).listRowBackground(theme.glassListRow)
    }
}
