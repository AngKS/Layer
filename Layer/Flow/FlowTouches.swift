import SwiftUI
import UIKit

struct FlowTouches: UIViewRepresentable {
    struct Movement {
        var start: CGPoint
        var translation: CGSize
        var velocity: CGSize
    }

    var onPress: (CGPoint?) -> Void
    var onTap: (CGPoint) -> Void
    var onDragBegin: () -> Void
    var onDrag: (Movement) -> Void
    var onDragEnd: (Movement, _ isCancelled: Bool) -> Void
    var onThreeFingerDoubleTap: () -> Void

    func makeUIView(context: Context) -> TouchView { TouchView(handlers: self) }

    func updateUIView(_ view: TouchView, context: Context) { view.handlers = self }

    final class TouchView: UIView {
        var handlers: FlowTouches
        private var landing = CGPoint.zero

        override var canBecomeFirstResponder: Bool { true }
        override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }

        init(handlers: FlowTouches) {
            self.handlers = handlers
            super.init(frame: .zero)
            isMultipleTouchEnabled = true
            let tap = PressTap(target: self, action: #selector(tapped))
            tap.pressed = { [weak self] point in
                if let point { self?.landing = point }
                self?.handlers.onPress(point)
            }
            let pan = UIPanGestureRecognizer(target: self, action: #selector(dragged))
            pan.maximumNumberOfTouches = 1
            let exit = UITapGestureRecognizer(target: self, action: #selector(tappedWithThreeFingers))
            exit.numberOfTouchesRequired = 3
            exit.numberOfTapsRequired = 2
            for recognizer in [tap, pan, exit] { addGestureRecognizer(recognizer) }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { becomeFirstResponder() }
        }

        @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
            handlers.onTap(recognizer.location(in: self))
        }

        @objc private func tappedWithThreeFingers() {
            handlers.onThreeFingerDoubleTap()
        }

        @objc private func dragged(_ recognizer: UIPanGestureRecognizer) {
            let moved = recognizer.translation(in: self)
            let speed = recognizer.velocity(in: self)
            let movement = Movement(start: landing, translation: CGSize(width: moved.x, height: moved.y),
                                    velocity: CGSize(width: speed.x, height: speed.y))
            switch recognizer.state {
            case .began: handlers.onDragBegin()
            case .changed: handlers.onDrag(movement)
            case .ended: handlers.onDragEnd(movement, false)
            case .cancelled, .failed: handlers.onDragEnd(movement, true)
            default: break
            }
        }
    }

    final class PressTap: UITapGestureRecognizer {
        var pressed: (CGPoint?) -> Void = { _ in }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesBegan(touches, with: event)
            if event.allTouches?.count ?? 0 > 1 {
                state = .failed
            } else {
                pressed(location(in: view))
            }
        }

        override func reset() {
            super.reset()
            pressed(nil)
        }
    }
}
