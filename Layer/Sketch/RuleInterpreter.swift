import CoreGraphics

struct RuleInterpreter: SketchInterpreter {
    func read(_ request: SketchRequest) async -> SketchReading {
        reading(for: request)
    }

    func reading(for request: SketchRequest) -> SketchReading {
        request.scoredReadings.first?.reading ?? .unknown
    }

    func isCloseCall(_ request: SketchRequest) -> Bool {
        guard case .onScreen = request.placement else { return false }
        let scored = request.scoredReadings
        guard let top = scored.first else { return false }
        let lowConfidence = top.score < SketchConventions.closeCallConfidence
        let smallMargin = scored.count > 1 && (top.score - scored[1].score) < SketchConventions.closeCallMargin
        return lowConfidence || smallMargin
    }

    func suggestTitle(for board: String) async -> String {
        "Untitled Board"
    }

    func title(for content: TreeContent) -> String {
        let texts = (content.screens.flatMap(\.root.leaves) + content.canvasLeaves)
            .filter { $0.kind == .title || $0.kind == .text }
            .map { $0.content.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let written = texts.first(where: { !$0.isEmpty && $0 != ElementKind.title.placeholder && $0 != ElementKind.text.placeholder }) {
            return String(written.prefix(40))
        }
        guard let screen = content.screens.first else { return "Untitled Board" }
        return "\(content.device(of: screen).name) Wireframe"
    }
}
