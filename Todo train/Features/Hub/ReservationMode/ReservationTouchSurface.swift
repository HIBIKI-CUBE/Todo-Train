//
//  ReservationTouchSurface.swift
//  Todo train
//

import SwiftUI
import UIKit

/// 投入口の下端より下の全面で単指タッチを受ける面。
/// 触れた瞬間に動く列を止めるため、UITouch の生イベントを直接渡す。
struct ReservationTouchSurface: UIViewRepresentable {
    var onTouchBegan: (CGPoint, TimeInterval) -> Void
    var onTouchMoved: (CGPoint, TimeInterval) -> Void
    var onTouchEnded: (CGPoint, TimeInterval) -> Void
    var onTouchCancelled: (CGPoint, TimeInterval) -> Void

    func makeUIView(context: Context) -> TouchSurfaceView {
        let view = TouchSurfaceView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = false
        view.isExclusiveTouch = true
        return view
    }

    func updateUIView(_ uiView: TouchSurfaceView, context: Context) {
        uiView.onTouchBegan = onTouchBegan
        uiView.onTouchMoved = onTouchMoved
        uiView.onTouchEnded = onTouchEnded
        uiView.onTouchCancelled = onTouchCancelled
    }

    final class TouchSurfaceView: UIView {
        var onTouchBegan: ((CGPoint, TimeInterval) -> Void)?
        var onTouchMoved: ((CGPoint, TimeInterval) -> Void)?
        var onTouchEnded: ((CGPoint, TimeInterval) -> Void)?
        var onTouchCancelled: ((CGPoint, TimeInterval) -> Void)?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch = touches.first else { return }
            onTouchBegan?(touch.location(in: self), touch.timestamp)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch = touches.first else { return }
            onTouchMoved?(touch.location(in: self), touch.timestamp)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch = touches.first else { return }
            onTouchEnded?(touch.location(in: self), touch.timestamp)
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch = touches.first else { return }
            onTouchCancelled?(touch.location(in: self), touch.timestamp)
        }
    }
}

/// レイアウトを動かさずに UINavigationBar の不透明度と UITabBar の下移動だけを制御する。
struct ReservationChromeBridge: UIViewRepresentable {
    var isReserving: Bool
    var onMetrics: (_ topBarTopInWindow: CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        context.coordinator.latestIsReserving = isReserving
        context.coordinator.latestOnMetrics = onMetrics
        view.onAttach = { [weak coordinator = context.coordinator] attached in
            coordinator?.sync(from: attached, animated: false)
        }
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        context.coordinator.latestIsReserving = isReserving
        context.coordinator.latestOnMetrics = onMetrics
        context.coordinator.sync(from: uiView, animated: true)
    }

    static func dismantleUIView(_ uiView: AnchorView, coordinator: Coordinator) {
        coordinator.restoreImmediately()
    }

    final class AnchorView: UIView {
        var onAttach: ((UIView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                onAttach?(self)
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if window != nil {
                onAttach?(self)
            }
        }
    }

    @MainActor
    final class Coordinator {
        var latestIsReserving: Bool = false
        var latestOnMetrics: ((CGFloat) -> Void)?
        private weak var trackedNavigationBar: UINavigationBar?
        private weak var trackedTabBar: UITabBar?
        private var lastAppliedReserving: Bool?
        private var lastReportedTopBarY: CGFloat?

        func sync(from view: UIView, animated: Bool) {
            guard let window = view.window else { return }
            let vc = enclosingViewController(for: view)
            let navBar = vc?.navigationController?.navigationBar
            let tabBar = vc?.tabBarController?.tabBar

            if let navBar {
                trackedNavigationBar = navBar
            }
            if let tabBar {
                trackedTabBar = tabBar
            }

            let topY: CGFloat
            if let navBar {
                topY = navBar.convert(navBar.bounds, to: window).minY
            } else {
                topY = window.safeAreaInsets.top
            }
            if lastReportedTopBarY == nil || abs((lastReportedTopBarY ?? 0) - topY) > 0.5 {
                lastReportedTopBarY = topY
                let callback = latestOnMetrics
                Task { @MainActor in
                    callback?(topY)
                }
            }

            let targetReserving = latestIsReserving
            guard lastAppliedReserving != targetReserving else { return }
            lastAppliedReserving = targetReserving

            let apply = {
                navBar?.alpha = targetReserving ? 0 : 1
                navBar?.isUserInteractionEnabled = !targetReserving
                tabBar?.transform = targetReserving
                    ? CGAffineTransform(translationX: 0, y: ReservationFlowLayout.tabBarHideOffsetY)
                    : .identity
                tabBar?.isUserInteractionEnabled = !targetReserving
            }

            if animated {
                UIView.animate(
                    springDuration: ReservationMotion.chromeDuration,
                    bounce: ReservationMotion.chromeBounce,
                    initialSpringVelocity: 0,
                    options: [.beginFromCurrentState, .allowUserInteraction],
                    animations: apply
                )
            } else {
                apply()
            }
        }

        func restoreImmediately() {
            trackedNavigationBar?.alpha = 1
            trackedNavigationBar?.isUserInteractionEnabled = true
            trackedTabBar?.transform = .identity
            trackedTabBar?.isUserInteractionEnabled = true
            lastAppliedReserving = false
        }

        private func enclosingViewController(for view: UIView) -> UIViewController? {
            var responder: UIResponder? = view.next
            while let current = responder {
                if let vc = current as? UIViewController {
                    return vc
                }
                responder = current.next
            }
            return nil
        }
    }
}
