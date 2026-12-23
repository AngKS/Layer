import SwiftUI
import UIKit

@MainActor @Observable
final class Scrubber {
    enum Owner: Hashable { case panel, zoom, form }

    struct Target {
        var label: String
        var unit: String
        var frame: CGRect
        var range: ClosedRange<CGFloat>
        var get: () -> CGFloat
        var set: (CGFloat) -> Void
        var pointsPerStep: CGFloat = Scrubber.pointsPerStep
        var degreesPerStep: Double = Scrubber.degreesPerStep
        var wraps = false
        var ticksEvery = 1
        var owner: Owner = .panel
        var text: ((CGFloat) -> String)?
        var majorMarks: Set<Int>?

        func shown(_ value: CGFloat) -> String {
            text?(value) ?? "\(Int(value)) \(unit)"
        }

        func isMajor(_ unit: Int) -> Bool {
            if let majorMarks { return majorMarks.contains(unit) }
            return unit.isMultiple(of: ticksEvery > 1 ? ticksEvery : 10)
        }
    }

    nonisolated static let space = "scrubber"
    nonisolated static let pointsPerStep: CGFloat = 8
    nonisolated static let degreesPerStep = 10.0

    private(set) var target: Target? {
        didSet { updateWantsSqueeze() }
    }
    private(set) var value: CGFloat = 0

    @ObservationIgnored var hovered: Target? {
        didSet { updateWantsSqueeze() }
    }
    private(set) var wantsSqueeze = false
    @ObservationIgnored var onBegin: () -> Void = {}
    @ObservationIgnored var onEnd: () -> Void = {}
    @ObservationIgnored var onStep: (CGPoint) -> Void = { _ in }
    @ObservationIgnored var panelOrigin: CGPoint = .zero
    @ObservationIgnored var formOrigin: CGPoint = .zero

    @ObservationIgnored private var start: CGFloat = 0
    @ObservationIgnored private var steps = 0
    @ObservationIgnored private var dragBase: CGFloat?
    @ObservationIgnored private var lastRoll: Angle?
    @ObservationIgnored private var rolled = Angle.zero

    func begin(_ target: Target) {
        guard self.target == nil else { return }
        let shown = target.get()
        start = Self.typed(shown.isFinite ? shown.rounded() : target.range.lowerBound, in: target.range, wraps: target.wraps)
        value = start
        steps = 0
        lastRoll = nil
        rolled = .zero
        self.target = target
        if target.owner != .zoom { onBegin() }
    }

    func scrub(to steps: Int) {
        guard let target, steps != self.steps else { return }
        self.steps = steps
        let new = Self.value(from: start, steps: steps, in: target.range, wraps: target.wraps)
        guard new != value else { return }
        value = new
        target.set(new)
        if Int(new.rounded()).isMultiple(of: target.ticksEvery) {
            let origin = switch target.owner {
            case .panel: panelOrigin
            case .form: formOrigin
            case .zoom: CGPoint.zero
            }
            onStep(CGPoint(x: origin.x + target.frame.midX, y: origin.y + target.frame.midY))
        }
    }

    func end() {
        guard let ended = target else { return }
        target = nil
        if ended.owner != .zoom { onEnd() }
    }

    func end(_ owner: Owner) {
        guard target?.owner == owner else { return }
        end()
    }

    func forgetHovered(_ owner: Owner) {
        guard hovered?.owner == owner else { return }
        hovered = nil
    }

    private func updateWantsSqueeze() {
        let wants = hovered != nil || target != nil
        if wants != wantsSqueeze { wantsSqueeze = wants }
    }

    func hold(_ field: Target) {
        if let target, Self.isAnother(field, than: target) { end() }
        begin(field)
    }

    private static func isAnother(_ field: Target, than target: Target) -> Bool {
        guard target.owner == field.owner else { return true }
        return field.owner != .zoom && (target.label != field.label || target.frame != field.frame)
    }

    func fingerDragged(_ field: Target, by width: CGFloat) {
        let wasRunning = target != nil
        hold(field)
        if dragBase == nil {
            dragBase = 0
        } else if !wasRunning {
            dragBase = width
        }
        scrub(to: Self.steps(forDrag: width - (dragBase ?? 0), pointsPerStep: field.pointsPerStep))
    }

    func fingerLifted(_ owner: Owner) {
        dragBase = nil
        end(owner)
    }

    @discardableResult
    func squeezeBegan(roll: Angle?) -> Bool {
        if target != nil {
            end()
            return true
        }
        guard let hovered else { return false }
        begin(hovered)
        lastRoll = roll
        return true
    }

    func hover(_ state: UIGestureRecognizer.State, roll: Angle) {
        switch state {
        case .began:
            lastRoll = nil
            rolled(to: roll)
        case .changed:
            rolled(to: roll)
        default:
            lastRoll = nil
        }
    }

    func rolled(to roll: Angle) {
        guard target != nil, dragBase == nil else { return }
        if let lastRoll { rolled += Self.turn(from: lastRoll, to: roll) }
        lastRoll = roll
        scrub(to: Self.steps(forRoll: rolled, degreesPerStep: target?.degreesPerStep ?? Self.degreesPerStep))
    }

    static func value(from start: CGFloat, steps: Int, in range: ClosedRange<CGFloat>, wraps: Bool = false) -> CGFloat {
        typed(start + CGFloat(steps), in: range, wraps: wraps)
    }

    static func typed(_ value: CGFloat, in range: ClosedRange<CGFloat>, wraps: Bool) -> CGFloat {
        guard wraps else { return min(max(value, range.lowerBound), range.upperBound) }
        let span = range.upperBound - range.lowerBound
        let offset = (value - range.lowerBound).truncatingRemainder(dividingBy: span)
        return range.lowerBound + (offset < 0 ? offset + span : offset)
    }

    static func steps(forDrag width: CGFloat, pointsPerStep: CGFloat = pointsPerStep) -> Int {
        Int((width / pointsPerStep).rounded(.towardZero))
    }

    static func steps(forRoll turn: Angle, degreesPerStep: Double = degreesPerStep) -> Int {
        let exact = (turn.degrees / degreesPerStep * 1e6).rounded() / 1e6
        return Int(exact.rounded(.towardZero))
    }

    static func turn(from: Angle, to: Angle) -> Angle {
        var degrees = (to - from).degrees.truncatingRemainder(dividingBy: 360)
        if degrees > 180 { degrees -= 360 } else if degrees < -180 { degrees += 360 }
        return .degrees(degrees)
    }
}

struct ScrubberRuler: View {
    let value: CGFloat
    let text: String
    var spacing = Scrubber.pointsPerStep
    var isMajor: (Int) -> Bool

    var body: some View {
        VStack(spacing: 2) {
            Text(text)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .contentTransition(.numericText(value: value))
            Canvas { context, size in
                let middle = size.width / 2
                let reach = Int(middle / spacing) + 1
                let first = Int(value.rounded()) - reach
                for unit in first...(first + reach * 2) {
                    let x = middle + (CGFloat(unit) - value) * spacing
                    let isMajor = isMajor(unit)
                    let height: CGFloat = isMajor ? 14 : 7
                    let fade = 1 - min(abs(x - middle) / middle, 1)
                    let tick = Path(CGRect(x: x - 0.5, y: size.height - height, width: 1, height: height))
                    context.fill(tick, with: .color(Color.primary.opacity((isMajor ? 0.7 : 0.35) * fade)))
                }
                let needle = Path(roundedRect: CGRect(x: middle - 1, y: 0, width: 2, height: size.height), cornerRadius: 1)
                context.fill(needle, with: .color(Color.accentColor))
            }
            .frame(height: 18)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .accessibilityHidden(true)
    }
}

struct ScrubberOverlay: View {
    @Environment(Scrubber.self) private var scrubber
    var owner = Scrubber.Owner.panel

    var body: some View {
        GeometryReader { proxy in
            if let target = scrubber.target, target.owner == owner {
                ScrubberRuler(
                    value: scrubber.value, text: target.shown(scrubber.value),
                    spacing: target.pointsPerStep, isMajor: target.isMajor
                )
                    .frame(width: proxy.size.width - 24)
                    .position(x: proxy.size.width / 2, y: max(target.frame.minY - 30, 30))
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(.snappy(duration: 0.18), value: scrubber.target != nil)
        .allowsHitTesting(false)
    }
}

extension View {
    func reportsPanelOrigin(to scrubber: Scrubber) -> some View {
        modifier(PanelOriginReporting(scrubber: scrubber, owner: .panel))
    }

    func reportsFormOrigin(to scrubber: Scrubber) -> some View {
        modifier(PanelOriginReporting(scrubber: scrubber, owner: .form))
    }
}

private struct PanelOriginReporting: ViewModifier {
    let scrubber: Scrubber
    let owner: Scrubber.Owner
    @State private var moved = CGPoint.zero

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { moved = $0 }
            .background { PanelOriginReporter(scrubber: scrubber, owner: owner, moved: moved) }
    }
}

struct PanelOriginReporter: UIViewRepresentable {
    let scrubber: Scrubber
    var owner = Scrubber.Owner.panel
    var moved = CGPoint.zero

    func makeUIView(context: Context) -> ReportingView {
        let view = ReportingView()
        view.isUserInteractionEnabled = false
        view.scrubber = scrubber
        view.owner = owner
        return view
    }

    func updateUIView(_ view: ReportingView, context: Context) {
        view.scrubber = scrubber
        view.owner = owner
        view.report()
        view.setNeedsLayout()
    }

    final class ReportingView: UIView {
        weak var scrubber: Scrubber?
        var owner = Scrubber.Owner.panel

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        func report() {
            guard let window, let scrubber else { return }
            let origin = convert(bounds.origin, to: window)
            if owner == .form {
                if scrubber.formOrigin != origin { scrubber.formOrigin = origin }
            } else if scrubber.panelOrigin != origin {
                scrubber.panelOrigin = origin
            }
        }
    }
}

extension EnvironmentValues {
    @Entry var scrubberOwner = Scrubber.Owner.panel
}

struct PencilBridge: UIViewRepresentable {
    let scrubber: Scrubber

    func makeUIView(context: Context) -> BridgeView {
        let view = BridgeView()
        view.isUserInteractionEnabled = false
        view.scrubber = scrubber
        view.wantsHover = scrubber.wantsSqueeze
        scrubber.onStep = { [weak view] point in
            guard let view else { return }
            view.feedback?.alignmentOccurred(at: view.convert(point, from: nil))
        }
        return view
    }

    func updateUIView(_ view: BridgeView, context: Context) {
        view.wantsHover = scrubber.wantsSqueeze
    }

    final class BridgeView: UIView {
        weak var scrubber: Scrubber?
        private(set) var feedback: UICanvasFeedbackGenerator?
        private var hover: UIHoverGestureRecognizer?
        var wantsHover = false {
            didSet { if wantsHover != oldValue { followsHover() } }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let hover { hover.view?.removeGestureRecognizer(hover) }
            hover = nil
            guard window != nil else { return }
            feedback = UICanvasFeedbackGenerator(view: self)
            followsHover()
        }

        private func followsHover() {
            guard let window else { return }
            if !wantsHover {
                if let hover { window.removeGestureRecognizer(hover) }
                hover = nil
            } else if hover == nil {
                let recognizer = UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:)))
                recognizer.cancelsTouchesInView = false
                window.addGestureRecognizer(recognizer)
                hover = recognizer
            }
        }

        @objc func hovered(_ recognizer: UIHoverGestureRecognizer) {
            guard let scrubber, scrubber.target != nil else { return }
            scrubber.hover(recognizer.state, roll: .radians(recognizer.rollAngle))
        }
    }
}

struct SwipeCatcher: UIViewRepresentable {
    let scrubber: Scrubber
    let target: Scrubber.Target

    func makeUIView(context: Context) -> CatchingView {
        let view = CatchingView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: CatchingView, context: Context) {
        view.scrubber = scrubber
        view.target = target
        view.isUserInteractionEnabled = context.environment.isEnabled
    }

    final class CatchingView: UIView {
        weak var scrubber: Scrubber?
        var target: Scrubber.Target?
        private lazy var swipe: UIPanGestureRecognizer = .init(target: self, action: #selector(followSwipe))

        override init(frame: CGRect) {
            super.init(frame: frame)
            swipe.allowedScrollTypesMask = .all
            swipe.allowedTouchTypes = []
            addGestureRecognizer(swipe)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            event?.type == .scroll ? super.hitTest(point, with: event) : nil
        }

        override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            let moved = swipe.translation(in: self), speed = swipe.velocity(in: self)
            return Self.isSideways(moved, speed: speed)
        }

        static func isSideways(_ moved: CGPoint, speed: CGPoint) -> Bool {
            abs(moved.x) + abs(speed.x) > abs(moved.y) + abs(speed.y)
        }

        func swiped(_ state: UIGestureRecognizer.State, by width: CGFloat) {
            guard let target else { return }
            switch state {
            case .began, .changed: scrubber?.fingerDragged(target, by: width)
            default: scrubber?.fingerLifted(target.owner)
            }
        }

        @objc private func followSwipe() {
            swiped(swipe.state, by: swipe.translation(in: self).x)
        }
    }
}
