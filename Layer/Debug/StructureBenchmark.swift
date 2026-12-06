#if DEBUG
import CoreGraphics
import Foundation

struct StructureFixture: Codable, Sendable, Identifiable {
    enum Variant: String, Codable, Sendable { case clean, jittered, noisy, nearMiss }

    var id: String
    var label: String
    var variant: Variant
    var screenSize: [Double]
    var existing: [SketchFixture.ExistingFixture]
    var sketches: [[[[Double]]]]
    var expected: String
}

extension StructureFixture {
    func isAsExpected(label found: String, decision: String) -> Bool {
        switch variant {
        case .clean, .jittered: found == label && decision == expected
        case .nearMiss: decision == "none" && (found == "none" || found == label)
        case .noisy: found == label || found == "none"
        }
    }
}

enum StructureBenchmark {
    static func load(from directory: URL) throws -> [StructureFixture] {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix("structure-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let decoder = JSONDecoder()
        return try files.map { try decoder.decode(StructureFixture.self, from: Data(contentsOf: $0)) }
    }

    static func place(_ fixture: StructureFixture) -> (content: TreeContent, batch: Set<UUID>, cards: [UUID]) {
        let size = CGSize(width: fixture.screenSize[0], height: fixture.screenSize[1])
        var screen = TreeScreen(name: "Screen", origin: .zero, scale: 1, deviceID: nil)
        screen.root.children = fixture.existing.map { existing in
            var node = LayerNode(kind: existing.kind)
            node.frame = CGRect(x: existing.frame[0], y: existing.frame[1], width: existing.frame[2], height: existing.frame[3])
            node.content.text = existing.kind.placeholder
            node.isLocked = existing.locked ?? false
            return node
        }
        var content = TreeContent()
        content.screens = [screen]

        var batch: Set<UUID> = []
        var cards: [UUID] = []
        for strokes in fixture.sketches {
            let paths = strokes.map { $0.map { CGPoint(x: $0[0], y: $0[1]) } }
            guard let observation = SketchAnalyzer.observe(SketchSamples.strokes(paths)) else { continue }
            let root = content.screens[0].root
            let placed = root.children.filter { !$0.isHidden }
                .map { ExistingElement(kind: $0.kind, frame: $0.frame) }
            let request = SketchRequest(observation: observation,
                                        placement: .onScreen(local: observation.bounds, existing: placed, size: size),
                                        strokes: paths)
            guard case .element(let kind) = RuleInterpreter().reading(for: request) else { continue }
            let confidence = request.scoredReadings.first { $0.reading == .element(kind) }?.score ?? 1
            guard let made = SketchedNode.make(kind, sketch: observation.bounds, in: content, index: TreeIndex(content),
                                               confidence: confidence, decidedBy: .rules)
            else { continue }
            content.screens[0].root = SketchedNode.inserting(made, into: root)
            batch.insert(made.node.id)
            if !made.takes.isEmpty { cards.append(made.node.id) }
        }

        return (content, batch, cards)
    }

    static func run(_ fixture: StructureFixture) -> (label: String, decision: String, passSeconds: Double) {
        let (content, batch, cards) = place(fixture)
        let tokens = content.settings.tokens
        let root = content.screens[0].root
        var decisions: [StructureInference.Decision] = []
        let start = ContinuousClock.now
        if cards.isEmpty {
            decisions = StructureInference.infer(in: root, new: batch, tokens: tokens)
        } else {
            for card in root.children where cards.contains(card.id) {
                decisions += StructureInference.infer(in: card, new: Set(card.children.map(\.id)), tokens: tokens, depth: 1)
            }
        }
        let seconds = (ContinuousClock.now - start).secondsValue

        let found = decisions.last
        let decision: String
        switch found {
        case .apply: decision = "apply"
        case .offer: decision = "offer"
        case nil: decision = "none"
        }
        guard !cards.isEmpty else { return (label(of: found), decision, seconds) }
        return ("card", decision, seconds)
    }

    private static func label(of decision: StructureInference.Decision?) -> String {
        let structure: StructureInference.Structure
        switch decision {
        case .apply(let found), .offer(let found): structure = found
        case nil: return "none"
        }
        switch structure.kind {
        case .row: return "row"
        case .column, .cardColumn: return "column"
        case .grid: return "grid"
        }
    }
}
#endif
