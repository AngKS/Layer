import SwiftUI
import UIKit

struct PencilVoiceLayer: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let pencil = model.pencilVoice
        ZStack(alignment: .topLeading) {
            if let bubble = pencil.bubble {
                PencilVoiceBubble(pencil: pencil, bubble: bubble, bounds: CGRect(origin: .zero, size: model.canvasSize), topInset: model.topBarBottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.spring(duration: 0.35, bounce: 0.3), value: pencil.bubble == nil)
        .background {
            PencilVoiceFeedback(bubble: pencil.bubble, retarget: pencil.retarget)
                .allowsHitTesting(false)
        }
    }
}

struct PencilVoiceBubble: View {
    static let chromeName = "pencil bubble"

    let pencil: PencilVoice
    let bubble: PencilVoice.Bubble
    let bounds: CGRect
    let topInset: CGFloat

    @Environment(AppModel.self) private var model
    @AppStorage("pencilVoice.showsWords") private var showsWords = true
    @State private var size = CGSize(width: 190, height: 52)
    @State private var isMeasured = false
    @State private var largest = CGSize.zero
    @State private var chosenTurn: Double?
    @State private var chosenFor: CGPoint?

    nonisolated static let gap: CGFloat = 28
    nonisolated static let margin: CGFloat = 12

    nonisolated static func origin(
        anchor: CGPoint, azimuth: Angle?, size: CGSize, in bounds: CGRect, topInset: CGFloat,
        avoiding obstacles: [CGRect] = [], subject: CGRect? = nil
    ) -> CGPoint {
        let turn = turn(anchor: anchor, azimuth: azimuth, size: size, in: bounds, topInset: topInset, avoiding: obstacles, subject: subject)
        return origin(anchor: anchor, azimuth: azimuth, turn: turn, size: size, in: bounds, topInset: topInset)
    }

    nonisolated static let turns: [Double] = [0, -1, 1, -2, 2, -3, 3].map { $0 * .pi / 4 }

    nonisolated static func turn(
        anchor: CGPoint, azimuth: Angle?, size: CGSize, in bounds: CGRect, topInset: CGFloat,
        avoiding obstacles: [CGRect] = [], subject: CGRect? = nil
    ) -> Double {
        turn(anchor: anchor, azimuth: azimuth, sizes: [size], in: bounds, topInset: topInset, avoiding: obstacles, subject: subject)
    }

    nonisolated static func turn(
        anchor: CGPoint, azimuth: Angle?, sizes: [CGSize], actual: CGSize? = nil, in bounds: CGRect, topInset: CGFloat,
        avoiding obstacles: [CGRect] = [], subject: CGRect? = nil
    ) -> Double {
        func clearness(_ turn: Double, _ size: CGSize) -> Clearness {
            let frame = place(towards: away(azimuth) + turn, anchor: anchor, size: size, in: bounds, topInset: topInset)
            return Self.clearness(of: frame, anchor: anchor, obstacles: obstacles, subject: subject)
        }
        let planned = turns.map { turn in (turn: turn, clearness: sizes.map { clearness(turn, $0) }.max() ?? .clear) }
        let bestPlanned = planned.map(\.clearness).min() ?? .clear
        if let actual {
            let now = turns.map { (turn: $0, clearness: clearness($0, actual)) }
            let bestNow = now.map(\.clearness).min() ?? .clear
            if bestNow < bestPlanned, let side = now.first(where: { $0.clearness == bestNow }) { return side.turn }
        }
        return planned.first { $0.clearness == bestPlanned }?.turn ?? turns[0]
    }

    nonisolated static func origin(anchor: CGPoint, azimuth: Angle?, turn: Double, size: CGSize, in bounds: CGRect, topInset: CGFloat) -> CGPoint {
        place(towards: away(azimuth) + turn, anchor: anchor, size: size, in: bounds, topInset: topInset).origin
    }

    nonisolated static func isBlocked(
        turn: Double, anchor: CGPoint, azimuth: Angle?, size: CGSize, in bounds: CGRect, topInset: CGFloat,
        avoiding obstacles: [CGRect], subject: CGRect? = nil
    ) -> Bool {
        func clearness(_ turn: Double) -> Clearness {
            let frame = place(towards: away(azimuth) + turn, anchor: anchor, size: size, in: bounds, topInset: topInset)
            return Self.clearness(of: frame, anchor: anchor, obstacles: obstacles, subject: subject)
        }
        return clearness(turn) > (turns.map(clearness).min() ?? .clear)
    }

    nonisolated enum Clearness: Int, Comparable {
        case clear
        case onSubject
        case onChrome
        case onTip

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    nonisolated private static func clearness(of frame: CGRect, anchor: CGPoint, obstacles: [CGRect], subject: CGRect?) -> Clearness {
        if !isClear(of: anchor, frame) { return .onTip }
        if obstacles.contains(where: { $0.intersects(frame) }) { return .onChrome }
        if let subject, subject.intersects(frame) { return .onSubject }
        return .clear
    }

    nonisolated static func plannedSizes(showsWords: Bool, largestMeasured: CGSize) -> [CGSize] {
        [CGSize(width: 80, height: 48), CGSize(width: 200, height: 52)]
            + (showsWords ? [CGSize(width: 64 + PencilVoiceWords.width, height: 64)] : [])
            + [CGSize(width: max(300, largestMeasured.width), height: max(52, largestMeasured.height))]
    }

    nonisolated private static func away(_ azimuth: Angle?) -> Double {
        azimuth.map { $0.radians + .pi } ?? .pi / 2
    }

    nonisolated private static func isClear(of anchor: CGPoint, _ frame: CGRect) -> Bool {
        !frame.insetBy(dx: -gap / 2, dy: -gap / 2).contains(anchor)
    }

    nonisolated private static func place(towards angle: Double, anchor: CGPoint, size: CGSize, in bounds: CGRect, topInset: CGFloat) -> CGRect {
        let dx = cos(angle), dy = sin(angle)
        let reach = gap + abs(dx) * size.width / 2 + abs(dy) * size.height / 2
        var origin = CGPoint(x: anchor.x + dx * reach - size.width / 2, y: anchor.y + dy * reach - size.height / 2)
        let inner = bounds.insetBy(dx: margin, dy: margin)
        let minY = max(inner.minY, topInset + margin)
        origin.x = max(min(origin.x, inner.maxX - size.width), inner.minX)
        origin.y = max(min(origin.y, inner.maxY - size.height), minY)
        return CGRect(origin: origin, size: size)
    }

    var body: some View {
        let canvas = model.store.canvas
        let chrome = model.chromeFrames.filter { $0.key != Self.chromeName }.map(\.value)
        let subject = model.selectionViewRect
        let turn: Double = if let chosenTurn, chosenFor == bubble.anchor,
            !Self.isBlocked(
                turn: chosenTurn, anchor: bubble.anchor, azimuth: bubble.azimuth, size: size, in: bounds, topInset: topInset,
                avoiding: chrome, subject: subject
            ) {
            chosenTurn
        } else {
            Self.turn(
                anchor: bubble.anchor, azimuth: bubble.azimuth, sizes: Self.plannedSizes(showsWords: showsWords, largestMeasured: largest),
                actual: size, in: bounds, topInset: topInset, avoiding: chrome, subject: subject
            )
        }
        let origin = Self.origin(anchor: bubble.anchor, azimuth: bubble.azimuth, turn: turn, size: size, in: bounds, topInset: topInset)
        let tip = UnitPoint(
            x: bounds.width > 0 ? bubble.anchor.x / bounds.width : 0.5,
            y: bounds.height > 0 ? bubble.anchor.y / bounds.height : 0.5
        )
        Button {
            pencil.tapBubble()
        } label: {
            content
                .padding(.vertical, 8)
                .padding(.leading, 8)
                .padding(.trailing, 14)
                .contentShape(.rect(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(canvas.resolvedBackground.color.opacity(0.7)).interactive(), in: .rect(cornerRadius: 26, style: .continuous))
        .environment(\.colorScheme, canvas.isDark ? .dark : .light)
        .fixedSize()
        .onGeometryChange(for: CGSize.self, of: \.size) { measured in
            if isMeasured {
                withAnimation(.snappy(duration: 0.25)) { size = measured }
            } else {
                size = measured
                isMeasured = true
            }
            largest = CGSize(width: max(largest.width, measured.width), height: max(largest.height, measured.height))
        }
        .onChange(of: Choice(turn: turn, anchor: bubble.anchor), initial: true) { _, choice in
            chosenTurn = choice.turn
            chosenFor = choice.anchor
        }
        .onChange(of: bubble.anchor) { largest = .zero }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Listening with \(model.modelChoice.displayName)")
        .accessibilityValue(accessibilityValue)
        .accessibilityHint("Stops listening")
        .accessibilityIdentifier("pencil bubble")
        .reportsChromeFrame(Self.chromeName, to: model)
        .offset(x: origin.x, y: origin.y)
        .frame(width: bounds.width, height: bounds.height, alignment: .topLeading)
        .animation(.snappy(duration: 0.25), value: bubble.state)
        .animation(.snappy(duration: 0.25), value: wordsShown)
        .transition(.modifier(
            active: Swivel(scale: 0.2, angle: .degrees(-12), opacity: 0, anchor: tip),
            identity: Swivel(scale: 1, angle: .zero, opacity: 1, anchor: tip)
        ))
    }

    @ViewBuilder private var content: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: model.modelChoice.symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 32, height: 32)
                .background(.primary.opacity(0.12), in: .circle)
            switch bubble.state {
            case .gettingReady, .listening:
                VStack(alignment: .leading, spacing: 4) {
                    PencilVoiceWaveform(pencil: pencil)
                        .opacity(bubble.state == .gettingReady ? 0.4 : 1)
                    if let words = wordsShown {
                        PencilVoiceWords(words: Self.newestWords(of: words))
                            .transition(.opacity)
                    }
                }
            case .working:
                ProgressView()
                    .controlSize(.small)
            case .done:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.green)
            case .problem(let message):
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(message)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .frame(maxWidth: 280, alignment: .leading)
                }
            }
            if let queued = pencil.call?.queuedCount, queued > 0 {
                Text("+\(queued)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(queued) more waiting")
            }
        }
    }

    nonisolated static let wordLimit = 8

    nonisolated static func newestWords(of words: String) -> String {
        let all = words.split(whereSeparator: \.isWhitespace)
        guard all.count > wordLimit else { return all.joined(separator: " ") }
        return "…" + all.suffix(wordLimit).joined(separator: " ") + "…"
    }

    private var wordsShown: String? {
        showsWords ? pencil.wordsHeard : nil
    }

    private var accessibilityValue: String {
        switch bubble.state {
        case .gettingReady: "Getting ready"
        case .listening: "Listening"
        case .working: "Working"
        case .done: "Done"
        case .problem(let message): message
        }
    }
}

private struct Choice: Equatable {
    var turn: Double
    var anchor: CGPoint
}

private struct PencilVoiceWaveform: View {
    let pencil: PencilVoice

    var body: some View {
        CallWaveform(levels: pencil.levels)
    }
}

struct PencilVoiceWords: View {
    let words: String

    nonisolated static let width: CGFloat = 220

    var body: some View {
        ScrollView(.horizontal) {
            Text(words)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .fixedSize()
        }
        .scrollIndicators(.hidden)
        .scrollDisabled(true)
        .defaultScrollAnchor(.trailing, for: .initialOffset)
        .defaultScrollAnchor(.trailing, for: .sizeChanges)
        .animation(.smooth(duration: 0.3), value: words)
        .frame(width: Self.width, alignment: .leading)
        .mask {
            LinearGradient(
                stops: [.init(color: words.hasPrefix("…") ? .clear : .black, location: 0), .init(color: .black, location: 0.12)],
                startPoint: .leading, endPoint: .trailing
            )
        }
        .accessibilityLabel(words)
    }
}

private struct Swivel: ViewModifier {
    let scale: CGFloat
    let angle: Angle
    let opacity: Double
    let anchor: UnitPoint

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale, anchor: anchor)
            .rotationEffect(angle, anchor: anchor)
            .opacity(opacity)
    }
}

private struct PencilVoiceFeedback: UIViewRepresentable {
    let bubble: PencilVoice.Bubble?
    let retarget: PencilVoice.Retarget?

    func makeUIView(context: Context) -> FeedbackView {
        FeedbackView()
    }

    func updateUIView(_ view: FeedbackView, context: Context) {
        view.update(to: bubble)
        view.update(to: retarget)
    }

    final class FeedbackView: UIView {
        private var feedback: UICanvasFeedbackGenerator?
        private var last: PencilVoice.State?
        private var lastRetarget: PencilVoice.Retarget?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            feedback = window == nil ? nil : UICanvasFeedbackGenerator(view: self)
        }

        func update(to retarget: PencilVoice.Retarget?) {
            defer { lastRetarget = retarget }
            guard let retarget, retarget != lastRetarget else { return }
            feedback?.alignmentOccurred(at: retarget.point)
        }

        func update(to bubble: PencilVoice.Bubble?) {
            let state = bubble?.state
            defer { last = state }
            guard let bubble, state != last else { return }
            switch state {
            case .listening:
                feedback?.alignmentOccurred(at: bubble.anchor)
            case .working where last == .listening || last == .gettingReady:
                feedback?.pathCompleted(at: bubble.anchor)
            default:
                break
            }
        }
    }
}
