import SwiftUI
import UIKit

// MARK: - 全局无死角返回手势体系（全页面左边缘右滑返回 + 模态页下滑返回 & 左边缘滑返回）

/// UIKit 侧滑返回守护代理：确保所有 NavigationStack Push 页面（含自定义导航栏/复杂滚动视图）100% 响应左边缘右滑返回
final class UniversalPopGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    weak var navigationController: UINavigationController?

    init(navigationController: UINavigationController) {
        self.navigationController = navigationController
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let nav = navigationController else { return false }
        return nav.viewControllers.count > 1
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
}

private var popDelegateAssocKey: UInt8 = 0

private struct InteractivePopGestureEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> PopEnablerVC {
        PopEnablerVC()
    }

    func updateUIViewController(_ uiViewController: PopEnablerVC, context: Context) {
        uiViewController.ensurePopGestureEnabled()
    }

    final class PopEnablerVC: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            ensurePopGestureEnabled()
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            ensurePopGestureEnabled()
        }

        func ensurePopGestureEnabled() {
            guard let nav = navigationController else { return }
            nav.interactivePopGestureRecognizer?.isEnabled = true
            let existing = objc_getAssociatedObject(nav, &popDelegateAssocKey) as? UniversalPopGestureDelegate
            if let d = existing {
                nav.interactivePopGestureRecognizer?.delegate = d
            } else {
                let d = UniversalPopGestureDelegate(navigationController: nav)
                objc_setAssociatedObject(nav, &popDelegateAssocKey, d, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
                nav.interactivePopGestureRecognizer?.delegate = d
            }
        }
    }
}

/// 模态弹窗 / 全屏页左边缘滑动返回 + 可选下拉关闭修饰器（不阻塞内部垂直滚动）
struct ModalSwipeBackDismissModifier: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    var allowPullDown: Bool = false
    var onDismiss: (() -> Void)? = nil

    @State private var dragOffsetX: CGFloat = 0
    @State private var dragOffsetY: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(x: dragOffsetX, y: dragOffsetY)
            .simultaneousGesture(
                DragGesture(minimumDistance: 16, coordinateSpace: .local)
                    .onChanged { value in
                        let startX = value.startLocation.x
                        let dx = value.translation.width
                        let dy = value.translation.height
                        if startX <= 30 && dx > 12 && abs(dx) > abs(dy) * 1.35 {
                            dragOffsetX = min(dx * 0.65, 160)
                        } else if allowPullDown && value.startLocation.y <= 90 && dy > 16 && abs(dy) > abs(dx) * 1.4 {
                            dragOffsetY = min(dy * 0.65, 180)
                        }
                    }
                    .onEnded { value in
                        let startX = value.startLocation.x
                        let dx = value.translation.width
                        let dy = value.translation.height
                        let vx = value.predictedEndTranslation.width
                        let vy = value.predictedEndTranslation.height

                        let triggeredEdge = (startX <= 30) && (dx > 75 || vx > 150) && (abs(dx) > abs(dy) * 1.2)
                        let triggeredDown = allowPullDown && (value.startLocation.y <= 90) && (dy > 90 || vy > 180) && (abs(dy) > abs(dx) * 1.2)

                        if triggeredEdge || triggeredDown {
                            RadarHaptics.light()
                            if let cb = onDismiss { cb() } else { dismiss() }
                        }
                        withAnimation(RadarMotion.snappy) {
                            dragOffsetX = 0
                            dragOffsetY = 0
                        }
                    }
            )
    }
}

extension View {
    /// Push 二级/三级/四级页面：强制激活原生左边缘右滑返回手势
    func enableUniversalBackGestures() -> some View {
        background(
            InteractivePopGestureEnabler()
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
        )
    }

    /// 模态 Sheet / FullScreenCover：叠加左边缘右滑返回（以及可选顶部下拉返回）
    func modalSwipeBackDismiss(allowPullDown: Bool = false, onDismiss: (() -> Void)? = nil) -> some View {
        modifier(ModalSwipeBackDismissModifier(allowPullDown: allowPullDown, onDismiss: onDismiss))
    }
}
