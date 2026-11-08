import SwiftUI
import UIKit

/// Rightward pan that starts on the screen's left edge. The recognizer sits on a stationary
/// ancestor, so the page can slide with the finger without the gesture losing the touch.
struct LeftEdgeMenuPan: UIViewRepresentable {
    var isEnabled: Bool
    var onChanged: (CGFloat) -> Void
    var onEnded: (_ translation: CGFloat, _ velocity: CGFloat, _ cancelled: Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChanged: onChanged, onEnded: onEnded)
    }

    func makeUIView(context: Context) -> LeftEdgePanHost {
        let view = LeftEdgePanHost()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: LeftEdgePanHost, context: Context) {
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
        context.coordinator.isEnabled = isEnabled
        uiView.coordinator = context.coordinator
        uiView.install()
    }

    static func dismantleUIView(_ uiView: LeftEdgePanHost, coordinator: Coordinator) {
        coordinator.remove()
    }

    @MainActor
    final class Coordinator: NSObject {
        var onChanged: (CGFloat) -> Void
        var onEnded: (CGFloat, CGFloat, Bool) -> Void
        var isEnabled = false
        let pan = LeftEdgePanRecognizer()

        init(onChanged: @escaping (CGFloat) -> Void, onEnded: @escaping (CGFloat, CGFloat, Bool) -> Void) {
            self.onChanged = onChanged
            self.onEnded = onEnded
            super.init()
            pan.addTarget(self, action: #selector(handle))
            pan.cancelsTouchesInView = true
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
        }

        func install(on host: LeftEdgePanHost) {
            guard let target = host.gestureHost else { return }
            if pan.view !== target {
                pan.view?.removeGestureRecognizer(pan)
                target.addGestureRecognizer(pan)
            }
            pan.isEnabled = isEnabled
        }

        func remove() {
            pan.view?.removeGestureRecognizer(pan)
        }

        @objc private func handle(_ gesture: LeftEdgePanRecognizer) {
            switch gesture.state {
            case .began, .changed:
                onChanged(gesture.dragX)
            case .ended:
                onEnded(gesture.dragX, gesture.velocity(in: gesture.view).x, false)
            case .cancelled, .failed:
                guard gesture.accepted else { return }
                onEnded(gesture.dragX, 0, true)
            default:
                break
            }
        }
    }
}

final class LeftEdgePanHost: UIView {
    var coordinator: LeftEdgeMenuPan.Coordinator?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        isAccessibilityElement = false
        accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) { nil }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        install()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        install()
    }

    func install() {
        coordinator?.install(on: self)
    }

    /// A wide ancestor whose left edge is the screen edge, and which also contains the page.
    fileprivate var gestureHost: UIView? {
        var candidate = superview
        var fallback: UIView?
        while let view = candidate {
            if view is UIWindow { break }
            if view.isUserInteractionEnabled {
                fallback = view
                if view.bounds.width > 200 { return view }
            }
            candidate = view.superview
        }
        return fallback
    }
}

final class LeftEdgePanRecognizer: UIPanGestureRecognizer {
    private(set) var dragX: CGFloat = 0
    private(set) var accepted = false
    private let edgeWidth: CGFloat = 32
    private var start = CGPoint.zero
    private var watching = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        accepted = false
        watching = false
        dragX = 0
        super.touchesBegan(touches, with: event)
        guard isEnabled, let view, let touch = touches.first else {
            state = .failed
            return
        }
        start = touch.location(in: view)
        guard start.x <= edgeWidth else {
            state = .failed
            return
        }
        watching = true
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard watching, let view, let touch = touches.first else {
            super.touchesMoved(touches, with: event)
            return
        }
        let point = touch.location(in: view)
        if !accepted {
            let dx = point.x - start.x
            let dy = point.y - start.y
            guard hypot(dx, dy) >= 12 else { return }
            guard dx > 8, abs(dx) > abs(dy) * 1.2 else {
                watching = false
                state = .failed
                return
            }
            accepted = true
        }
        dragX = max(0, point.x - start.x)
        super.touchesMoved(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if !accepted { state = .failed }
        super.touchesEnded(touches, with: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
    }

    override func reset() {
        super.reset()
        accepted = false
        watching = false
        dragX = 0
    }
}
