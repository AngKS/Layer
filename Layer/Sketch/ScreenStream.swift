import Foundation

struct OutlineStream: Sendable {
    private let tokens: DesignTokens
    private var handedOn = 0

    init(tokens: DesignTokens) {
        self.tokens = tokens
    }

    mutating func take(_ text: String, isComplete: Bool) -> LayerNode? {
        var root = Outline.parse(text, isComplete: isComplete, tokens: tokens, readsLookNumbers: false)
        _ = TreeValidator.fixGenerated(&root)
        guard root.leafCount > handedOn else { return nil }
        handedOn = root.leafCount
        return root
    }
}

enum ScreenFormat: String, Sendable, CaseIterable {
    case outline
    case a2ui
}

enum ScreenReader {
    case outline(OutlineStream)
    case a2ui(A2UIStream)

    init(_ format: ScreenFormat, tokens: DesignTokens) {
        switch format {
        case .outline: self = .outline(OutlineStream(tokens: tokens))
        case .a2ui: self = .a2ui(A2UIStream(tokens: tokens))
        }
    }

    mutating func take(_ text: String, isComplete: Bool) -> LayerNode? {
        switch self {
        case .outline(var outline):
            defer { self = .outline(outline) }
            return outline.take(text, isComplete: isComplete)
        case .a2ui(var a2ui):
            defer { self = .a2ui(a2ui) }
            return a2ui.take(text, isComplete: isComplete)
        }
    }

    var leftOut: [A2UIDiagnostic] {
        guard case .a2ui(let a2ui) = self else { return [] }
        return a2ui.diagnostics.filter { $0.reason != .actionNotRun }
    }
}
