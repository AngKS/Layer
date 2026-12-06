import Foundation

enum PromptOverrides {
    enum Key: String, CaseIterable {
        case sketchInstructions = "sketch-instructions"
        case titleInstructions = "title-instructions"
        case screenGrammar = "screen-grammar"
        case screenRules = "screen-rules"
        case screenRulesCompact = "screen-rules-compact"
    }

    static func text(_ key: Key, default builtIn: @autoclosure () -> String) -> String {
        #if DEBUG
        if let folder = ProcessInfo.processInfo.environment["LAYER_PROMPT_DIR"], !folder.isEmpty,
           let text = try? String(contentsOf: URL(filePath: folder).appending(path: "\(key.rawValue).txt"), encoding: .utf8) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        #endif
        return builtIn()
    }
}
