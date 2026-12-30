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
        guard let nav = navigationController, nav.transitionCoordinator == nil else { return false }
        return nav.viewControllers.count > 1
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let nav = navigationController, nav.viewControllers.count > 1 else { return false }
        // 仅当触摸真正落在屏幕最左 24pt 边缘热区时才让位给侧滑返回；
        // 之前误读了无触摸时的 location(in:)（恒为 0），导致所有二级页上下滚动起步发黏
        let touchX: CGFloat
        if gestureRecognizer.numberOfTouches > 0 {
            touchX = gestureRecognizer.location(in: nav.view).x
        } else if otherGestureRecognizer.numberOfTouches > 0 {
            touchX = otherGestureRecognizer.location(in: nav.view).x
        } else {
            return false
        }
        return touchX >= 0 && touchX <= 24
    }
}

private var popDelegateAssocKey: UInt8 = 0

private struct InteractivePopGestureEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> PopEnablerVC {
        PopEnablerVC()
    }

    func updateUIViewController(_ uiViewController: PopEnablerVC, context: Context) {
        // 避免每次 SwiftUI 状态更新重复遍历设置 gesture delegate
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
            if nav.interactivePopGestureRecognizer?.isEnabled != true {
                nav.interactivePopGestureRecognizer?.isEnabled = true
            }
            if let existing = objc_getAssociatedObject(nav, &popDelegateAssocKey) as? UniversalPopGestureDelegate {
                if nav.interactivePopGestureRecognizer?.delegate !== existing {
                    nav.interactivePopGestureRecognizer?.delegate = existing
                }
            } else {
                let d = UniversalPopGestureDelegate(navigationController: nav)
                objc_setAssociatedObject(nav, &popDelegateAssocKey, d, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
                nav.interactivePopGestureRecognizer?.delegate = d
            }
        }
    }
}

/// 模态弹窗 / 全屏页左边缘滑动返回 + 可选顶部下拉关闭修饰器（仅挂载 22pt 边缘热区，0 拦截内部 ScrollView 垂直滑动与点击）
struct ModalSwipeBackDismissModifier: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    var allowPullDown: Bool = false
    var onDismiss: (() -> Void)? = nil

    @State private var dragOffsetX: CGFloat = 0
    @State private var dragOffsetY: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(x: dragOffsetX, y: dragOffsetY)
            .overlay(alignment: .leading) {
                Color.clear
                    .frame(width: 22)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 14, coordinateSpace: .global)
                            .onChanged { value in
                                let dx = value.translation.width
                                let dy = value.translation.height
                                if dx > 10 && abs(dx) > abs(dy) * 1.25 {
                                    dragOffsetX = min(dx * 0.65, 160)
                                }
                            }
                            .onEnded { value in
                                let dx = value.translation.width
                                let dy = value.translation.height
                                let vx = value.predictedEndTranslation.width
                                if (dx > 70 || vx > 140) && abs(dx) > abs(dy) * 1.15 {
                                    RadarHaptics.light()
                                    if let cb = onDismiss { cb() } else { dismiss() }
                                }
                                withAnimation(RadarMotion.snappy) {
                                    dragOffsetX = 0
                                }
                            }
                    )
            }
            .overlay(alignment: .top) {
                if allowPullDown {
                    Color.clear
                        .frame(height: 54)
                        .contentShape(Rectangle())
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 16, coordinateSpace: .global)
                                .onChanged { value in
                                    let dy = value.translation.height
                                    let dx = value.translation.width
                                    if dy > 14 && abs(dy) > abs(dx) * 1.3 {
                                        dragOffsetY = min(dy * 0.65, 180)
                                    }
                                }
                                .onEnded { value in
                                    let dy = value.translation.height
                                    let dx = value.translation.width
                                    let vy = value.predictedEndTranslation.height
                                    if (dy > 85 || vy > 170) && abs(dy) > abs(dx) * 1.2 {
                                        RadarHaptics.light()
                                        if let cb = onDismiss { cb() } else { dismiss() }
                                    }
                                    withAnimation(RadarMotion.snappy) {
                                        dragOffsetY = 0
                                    }
                                }
                        )
                }
            }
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
