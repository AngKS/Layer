import PencilKit
import UIKit

enum TwistClassifier {
    enum Decision { case undecided, twist, pinch, pan }

    static let turnThreshold = 8.0
    static let spreadThreshold = 0.08
    static let panThreshold = 12.0
    static let panShareOfSpread = 0.12

    static func turn(from start: (CGPoint, CGPoint), to now: (CGPoint, CGPoint)) -> Double {
        Rotation.shortestTurn(from: direction(start), to: direction(now))
    }

    static func decide(from start: (CGPoint, CGPoint), to now: (CGPoint, CGPoint)) -> Decision {
        let turned = abs(turn(from: start, to: now)) / turnThreshold
        let spread = abs(distance(now) / max(distance(start), 1) - 1) / spreadThreshold
        let (was, mid) = (middle(start), middle(now))
        let panMark = max(panThreshold, panShareOfSpread * distance(start))
        let travelled = hypot(mid.x - was.x, mid.y - was.y) / panMark
        guard max(turned, spread, travelled) >= 1 else { return .undecided }
        if turned > spread, turned > travelled { return .twist }
        return spread >= travelled ? .pinch : .pan
    }

    private static func direction(_ fingers: (CGPoint, CGPoint)) -> Double {
        atan2(fingers.1.y - fingers.0.y, fingers.1.x - fingers.0.x) * 180 / .pi
    }

    private static func distance(_ fingers: (CGPoint, CGPoint)) -> Double {
        hypot(fingers.1.x - fingers.0.x, fingers.1.y - fingers.0.y)
    }

    private static func middle(_ fingers: (CGPoint, CGPoint)) -> CGPoint {
        CGPoint(x: (fingers.0.x + fingers.1.x) / 2, y: (fingers.0.y + fingers.1.y) / 2)
    }
}

struct TwistTracker {
    enum Verdict { case undecided, twist, notATwist }

    static let secondFingerWait: TimeInterval = 0.25
    static let firstFingerDrift: CGFloat = 10

    private(set) var verdict = Verdict.undecided
    private(set) var turn: Double = 0

    private var fingers = 0
    private var landing: (point: CGPoint, time: TimeInterval)?
    private var start: (CGPoint, CGPoint)?
    private var last: (CGPoint, CGPoint)?

    mutating func landed(
        at point: CGPoint, time: TimeInterval, first: CGPoint,
        isOnSelection: @autoclosure () -> Bool, canTurn: @autoclosure () -> Bool
    ) {
        guard verdict == .undecided else { return }
        fingers += 1
        switch fingers {
        case 1:
            guard canTurn(), isOnSelection() else { verdict = .notATwist
return }
            landing = (point, time)
        case 2:
            guard let landing, time - landing.time <= Self.secondFingerWait, isOnSelection() else { verdict = .notATwist
return }
            start = (first, point)
            last = start
        default:
            verdict = .notATwist
        }
    }

    mutating func moved(first: CGPoint, second: CGPoint?, time: TimeInterval) {
        guard verdict != .notATwist else { return }
        guard let second, let start, let last else {
            guard let landing else { return }
            if time - landing.time > Self.secondFingerWait
                || hypot(first.x - landing.point.x, first.y - landing.point.y) > Self.firstFingerDrift {
                verdict = .notATwist
            }
            return
        }
        let now = (first, second)
        turn += TwistClassifier.turn(from: last, to: now)
        self.last = now
        guard verdict == .undecided else { return }
        switch TwistClassifier.decide(from: start, to: now) {
        case .twist: verdict = .twist
        case .pinch, .pan: verdict = .notATwist
        case .undecided: break
        }
    }
}

final class TwistGestureRecognizer: UIGestureRecognizer {
    var isOnSelection: (CGPoint, UIView?) -> Bool = { _, _ in false }
    var canTurn: () -> Bool = { false }
    var turn: Double { tracker.turn }

    private var tracker = TwistTracker()
    private weak var first: UITouch?
    private weak var second: UITouch?

    init() {
        super.init(target: nil, action: nil)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        cancelsTouchesInView = true
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func canBePrevented(by preventing: UIGestureRecognizer) -> Bool {
        preventing.view is PKCanvasView
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible else {
            state = .cancelled
            return
        }
        for touch in touches {
            if first == nil { first = touch } else if second == nil { second = touch }
            let point = touch.location(in: view)
            tracker.landed(
                at: point, time: touch.timestamp, first: first?.location(in: view) ?? point,
                isOnSelection: isOnSelection(point, touch.view), canTurn: canTurn()
            )
            if tracker.verdict == .notATwist { fail()
return }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let first else { return }
        tracker.moved(first: first.location(in: view), second: second?.location(in: view), time: event.timestamp)
        switch tracker.verdict {
        case .twist where state == .possible:
            if canTurn() { state = .began } else { fail() }
        case .twist: state = .changed
        case .notATwist: fail()
        case .undecided: break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        state = state == .possible ? .failed : .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = state == .possible ? .failed : .cancelled
    }

    override func reset() {
        super.reset()
        tracker = TwistTracker()
        first = nil
        second = nil
    }

    private func fail() {
        state = .failed
    }
}
