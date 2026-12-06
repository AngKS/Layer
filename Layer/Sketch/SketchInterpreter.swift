import CoreGraphics
import Foundation

enum SketchPlacement: Sendable, Equatable {
    case openCanvas
    case onScreen(local: CGRect, existing: [ExistingElement], size: CGSize = DeviceFrame.iPhone.size)
}

struct ExistingElement: Sendable, Equatable {
    var kind: ElementKind
    var frame: CGRect
}

struct SketchRequest: Sendable {
    var observation: SketchObservation
    var placement: SketchPlacement
    var strokes: [[CGPoint]]
    var prompt: String? = nil
    var recognizedText: String? = nil

    var isAsked: Bool { prompt != nil }

    func renderImage(side: Int = 384) -> CGImage? {
        let bounds = observation.bounds
        guard bounds.width > 0 || bounds.height > 0,
              let context = CGContext(
                  data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              )
        else { return nil }

        let margin = CGFloat(side) * 0.1
        let scale = (CGFloat(side) - margin * 2) / max(bounds.width, bounds.height, 1)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.translateBy(x: 0, y: CGFloat(side))
        context.scaleBy(x: 1, y: -1)
        context.translateBy(
            x: (CGFloat(side) - bounds.width * scale) / 2 - bounds.minX * scale,
            y: (CGFloat(side) - bounds.height * scale) / 2 - bounds.minY * scale
        )
        context.scaleBy(x: scale, y: scale)
        context.setStrokeColor(CGColor(gray: 0.1, alpha: 1))
        context.setLineWidth(3 / scale)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for stroke in strokes where stroke.count >= 2 {
            context.addLines(between: stroke)
        }
        context.strokePath()
        return context.makeImage()
    }
}

extension SketchRequest {
    var candidates: [SketchReading] { scoredReadings.map(\.reading) }
}

extension SketchRequest {
    var askedCandidates: [SketchReading] {
        let shaped = candidates.filter { $0 != .scratchOut }
        let rest: [SketchReading] = switch placement {
        case .openCanvas: [.element(.text), .element(.stickyNote), .screen]
        case .onScreen: ElementKind.allCases.filter(\.spec.isAskedForOnScreens).map(SketchReading.element)
        }
        return shaped + rest.filter { !shaped.contains($0) }
    }

    var options: [SketchReading] { isAsked ? askedCandidates : candidates }
}

extension LayerNode {
    mutating func adoptMarks(of observation: SketchObservation) {
        let marks = SketchMarks(of: observation, for: kind)
        if let on = marks.isOn { content.isOn = on }
        if let shaded = marks.value { content.value = shaded }
    }
}

private struct SketchMarks {
    var isOn: Bool?
    var value: Double?

    init(of observation: SketchObservation, for kind: ElementKind) {
        guard case .enclosure(_, let inner) = observation.form, let marks = kind.spec.marks else { return }
        switch marks {
        case .knob:
            if let knob = observation.innerBounds { isOn = knob.midX >= 0.5 }
        case .mark:
            isOn = inner != .none
        case .shading:
            if let shading = observation.innerBounds { value = (Double(min(max(shading.maxX, 0), 1)) * 20).rounded() / 20 }
        }
    }
}

enum SketchReading: Sendable, Equatable {
    case screen
    case element(ElementKind)
    case scratchOut
    case unknown
}

struct SketchDecision: Sendable, Equatable {
    var chosen: SketchReading
    var runnerUp: SketchReading? = nil
}

extension SketchDecision {
    init(named chosen: String, runnerUp: String?, names: [String], candidates: [SketchReading]) {
        func reading(named name: String?) -> SketchReading? {
            zip(names, candidates).first { $0.0 == name }?.1
        }
        self.init(chosen: reading(named: chosen) ?? .unknown, runnerUp: reading(named: runnerUp))
    }
}

protocol SketchInterpreter: Sendable {
    func read(_ request: SketchRequest) async throws -> SketchReading
    func decide(_ request: SketchRequest) async throws -> SketchDecision
    func suggestTitle(for board: String) async throws -> String
}

extension SketchInterpreter {
    func decide(_ request: SketchRequest) async throws -> SketchDecision {
        SketchDecision(chosen: try await read(request))
    }
}

enum ProviderReadiness: Equatable, Sendable {
    case ready
    case unavailable(String)
}

struct SketchProvider: Identifiable, Sendable {
    var id: String
    var name: String
    var symbol: String
    var needsAPIKey: Bool
    var readiness: @Sendable () -> ProviderReadiness
    var makeInterpreter: @Sendable (_ apiKey: String?) -> any SketchInterpreter

    static let appleIntelligence = SketchProvider(
        id: "apple-intelligence",
        name: "Apple Intelligence",
        symbol: "apple.intelligence",
        needsAPIKey: false,
        readiness: { AppleIntelligenceInterpreter.readiness },
        makeInterpreter: { _ in AppleIntelligenceInterpreter() }
    )

    static let all = [appleIntelligence]
}

enum SketchConventions {
    static let wideRatio: CGFloat = 1.8
    static let wideBand: ClosedRange<CGFloat> = 1.5...2.2
    static let tallRatio: CGFloat = 1.3
    static let pillRoundness = 0.55
    static let pillBand: ClosedRange<Double> = 0.3...0.75
    static let shortFraction: CGFloat = 0.45
    static let shortBand: ClosedRange<CGFloat> = 0.35...0.55
    static let smallFraction: CGFloat = 0.3
    static let circleRoundness = 0.75
    static let roundRatio: ClosedRange<CGFloat> = 0.75...1.33
    static let toggleRatio: ClosedRange<CGFloat> = 1.34...3
    static let noteSide: CGFloat = 60
    static let tinyFraction: CGFloat = 0.12
    static let radioFraction: CGFloat = 0.085
    static var radioPoints: Int { Int((radioFraction * DeviceFrame.iPhone.size.width).rounded(.down)) }
    static let progressRatio: CGFloat = 7
    static let progressHeight: CGFloat = 28

    static let cardAroundSeveral = 0.95
    static let cardElsewhere = 0.5
    static let cardAroundOne = 0.6

    static let closeCallConfidence = 0.65
    static let closeCallMargin = 0.15
}

enum SketchPrompt {
    enum HintPlacement: String, Sendable {
        case all
        case candidates
    }

    static var hintPlacement: HintPlacement {
        #if DEBUG
        if let chosen = ProcessInfo.processInfo.environment["LAYER_SKETCH_HINTS"].flatMap(HintPlacement.init) { return chosen }
        #endif
        return .all
    }

    static let hintOrder: [ElementKind] = [.button, .textField, .image, .title, .body, .checkbox, .radio, .progress, .avatar, .toggle]

    static func hints(for kinds: [ElementKind]) -> String {
        kinds.compactMap { kind in kind.spec.sketchHint.map { "- \(kind.spec.promptName): \($0)" } }.joined(separator: "\n")
    }

    static var instructions: String {
        PromptOverrides.text(.sketchInstructions, default: defaultInstructions(hintPlacement))
    }

    static func defaultInstructions(_ placement: HintPlacement) -> String {
        let intro = """
            You help a phone app design tool read hand-drawn wireframe sketches. Each message \
            describes one sketch the user drew on a phone screen, what else is on that screen, \
            and what the sketch could be. Its shape alone doesn't settle it, so use the \
            context to choose the one the user most likely meant.
            """
        let outro = """
            You're only asked about sketches the shape rules themselves found ambiguous, and \
            you're given their own ranked, scored guesses — read those scores as real evidence \
            of how the rules see it, not decoration. Answer with your choice, and a runner-up \
            only if a second reading is genuinely plausible.
            """
        switch placement {
        case .all: return "\(intro)\n\nWhat designers usually mean:\n\(hints(for: hintOrder))\n\n\(outro)"
        case .candidates: return "\(intro)\n\n\(outro)"
        }
    }

    static var titleInstructions: String {
        PromptOverrides.text(.titleInstructions, default: """
            You name design boards in an app design tool. Each message describes what is on \
            one board. Answer with a name for the board of two to four words, in title case, \
            and nothing else: no quotation marks, no full stop.
            """)
    }

    static func name(for reading: SketchReading) -> String {
        switch reading {
        case .screen: "phoneScreen"
        case .element(let kind): kind.spec.promptName
        case .scratchOut: "scratchOut"
        case .unknown: "unknown"
        }
    }

    static func describe(_ request: SketchRequest) -> String {
        let observation = request.observation
        var sentences: [String]
        switch request.placement {
        case .openCanvas:
            sentences = [
                "The sketch is \(shape(observation.form, bounds: observation.bounds, widthFraction: nil)).",
                "It is drawn on the open canvas, outside any phone screen.",
            ]

        case .onScreen(let local, let existing, let size):
            let position = local.midY < size.height / 3 ? "near the top" : local.midY > size.height * 2 / 3 ? "near the bottom" : "around the middle"
            let shape = shape(observation.form, bounds: local, widthFraction: local.width / size.width)
            sentences = ["The sketch is \(shape).", "It is drawn on a phone screen, \(position)."]
            if existing.isEmpty {
                sentences.append("The screen is empty so far.")
            } else {
                let names = existing.sorted { $0.frame.minY < $1.frame.minY }.map { $0.kind.layerName.lowercased() }
                sentences.append("On the screen so far, top to bottom: \(names.joined(separator: ", ")).")
            }
        }
        let options = request.options.map(name(for:))
        if options.count > 1 {
            sentences.append("It could be: \(options.dropLast().joined(separator: ", ")) or \(options[options.count - 1]).")
            if hintPlacement == .candidates {
                let kinds = request.options.compactMap { if case .element(let kind) = $0 { kind } else { nil } }
                let lines = hints(for: hintOrder.filter(kinds.contains))
                if !lines.isEmpty { sentences.append("\nWhat designers usually mean by these:\n\(lines)") }
            }
        }
        if let prompt = request.prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty {
            sentences.append("The designer says of it: “\(prompt)”. Go by what they say.")
        }
        return sentences.joined(separator: " ")
    }

    static func reading(namedIn prompt: String, among options: [SketchReading]) -> SketchReading? {
        let words: [(String, [SketchReading])] = [
            ("checkbox", [.element(.checkbox)]), ("check box", [.element(.checkbox)]), ("tick box", [.element(.checkbox)]),
            ("radio button", [.element(.radio)]), ("radio", [.element(.radio)]),
            ("progress bar", [.element(.progress)]), ("progress", [.element(.progress)]), ("loading bar", [.element(.progress)]),
            ("text field", [.element(.textField)]), ("textfield", [.element(.textField)]),
            ("input", [.element(.textField)]), ("search", [.element(.textField)]), ("field", [.element(.textField)]),
            ("sticky", [.element(.stickyNote)]), ("note", [.element(.stickyNote)]),
            ("button", [.element(.button)]), ("cta", [.element(.button)]),
            ("image", [.element(.image)]), ("photo", [.element(.image)]), ("picture", [.element(.image)]),
            ("heading", [.element(.title)]), ("header", [.element(.title)]), ("title", [.element(.title)]),
            ("divider", [.element(.divider)]), ("separator", [.element(.divider)]),
            ("toggle", [.element(.toggle)]), ("switch", [.element(.toggle)]),
            ("avatar", [.element(.avatar)]), ("profile", [.element(.avatar)]),
            ("screen", [.screen]), ("phone", [.screen]),
            ("paragraph", [.element(.body)]), ("description", [.element(.body)]), ("body", [.element(.body)]),
            ("label", [.element(.text), .element(.body)]), ("text", [.element(.text), .element(.body)]),
        ]
        let lowered = prompt.lowercased()
        for (word, readings) in words where lowered.range(of: "\\b\(word)\\b", options: .regularExpression) != nil {
            if let reading = readings.first(where: options.contains) { return reading }
        }
        return nil
    }

    static func label(in prompt: String) -> String? {
        let patterns = [
            #"[\"“”']([^\"“”']+)[\"“”']"#,
            #"(?i)\b(?:saying|says|reads|labell?ed|called|named)\s+(.+)$"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: prompt, range: NSRange(prompt.startIndex..., in: prompt)),
                  let range = Range(match.range(at: 1), in: prompt)
            else { continue }
            let label = prompt[range].trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            if !label.isEmpty { return label }
        }
        return nil
    }

    static func describe(board content: TreeContent) -> String {
        var sentences = [content.screens.count == 1 ? "The board has one screen." : "The board has \(content.screens.count) screens."]
        let index = content.screens.isEmpty ? nil : TreeIndex(content)
        for screen in content.screens {
            let top = { (leaf: LayerNode) in index?.ownPose(of: leaf.id, in: content)?.frame.minY ?? leaf.frame.minY }
            let parts = screen.root.leaves.sorted { top($0) < top($1) }.map(describe(leaf:))
            let device = content.device(of: screen)
            sentences.append(parts.isEmpty
                ? "\(screen.name) is an empty \(device.name) screen."
                : "\(screen.name), an \(device.name) screen, has from top to bottom: \(parts.joined(separator: ", ")).")
        }
        let loose = content.canvasLeaves.map(describe(leaf:))
        if !loose.isEmpty { sentences.append("Beside the screens: \(loose.joined(separator: ", ")).") }
        return sentences.joined(separator: " ")
    }

    private static func describe(leaf: LayerNode) -> String {
        let kind = leaf.kind.layerName.lowercased()
        if leaf.kind == .symbol, let symbol = leaf.content.symbol { return "a \(symbol.replacingOccurrences(of: ".", with: " ")) icon" }
        guard leaf.kind.hasText, !leaf.content.text.isEmpty else { return "a \(kind)" }
        return "a \(kind) saying “\(leaf.content.text.prefix(60))”"
    }

    private static func shape(_ form: SketchObservation.Form, bounds: CGRect, widthFraction: CGFloat?) -> String {
        let length = widthFraction.map { fraction in
            SketchConventions.shortBand.contains(fraction)
                ? "medium-length "
                : fraction < SketchConventions.shortFraction ? "short " : "long "
        } ?? ""
        switch form {
        case .enclosure(let roundness, let inner):
            let ratio = bounds.width / max(bounds.height, 1)
            let proportion = ratio > SketchConventions.wideBand.upperBound
                ? "wide, flat"
                : ratio >= SketchConventions.wideBand.lowerBound
                    ? "somewhat wider than tall"
                    : bounds.height >= bounds.width * SketchConventions.tallRatio ? "tall" : "boxy"
            let corners = roundness > SketchConventions.pillBand.upperBound
                ? "fully rounded ends, like a pill or an oval"
                : roundness >= SketchConventions.pillBand.lowerBound ? "rounded corners" : "squarish corners"
            let inside = switch inner {
            case .none: "empty inside"
            case .cross: "with an X drawn across the inside"
            case .tick: "with a tick drawn inside"
            case .dot: "with a dot in the middle"
            case .other: "with some marks inside"
            }
            let across = widthFraction.map { $0 < SketchConventions.tinyFraction } == true
                ? " about \(Int(bounds.width.rounded())) points across" : ""
            return "a \(proportion) closed outline\(across) with \(corners), \(inside)"
        case .wave(let humps):
            return "a \(length)squiggle with \(humps) humps, running left to right"
        case .stackedLines(let count):
            return "\(count) straight lines stacked on top of each other"
        case .line:
            return "a single straight horizontal line"
        case .scribble:
            return bounds.width >= bounds.height ? "a \(length)squiggle" : "a loose scribble, taller than it is wide"
        case .scratch(let passes):
            return "a zigzag scrubbed back and forth \(passes) times"
        }
    }
}
