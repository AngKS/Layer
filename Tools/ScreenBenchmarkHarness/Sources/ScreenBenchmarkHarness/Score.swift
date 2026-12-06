import Foundation

typealias Format = ScreenFormat

struct ScreenScore {
    var valid = false
    var problems: [String] = []
    var filledBeforePolish = 0
    var filledAfterPolish = 0
    var coloured = 0
    var kinds = 0
    var leaves = 0
    var rows = 0
    var cards = 0
    var grids = 0
    var splitSections = 0
    var copiedLines = 0
    var mendedLines: [A2UIStream.Mend] = []

    var closingPairsMended: Int {
        mendedLines.filter { $0.kind == .closingPairTooMany }.count
    }

    var line: String {
        "--- valid=\(valid ? 1 : 0)\(problems.isEmpty ? "" : " (\(problems.joined(separator: "; ")))") "
            + "filledBefore=\(filledBeforePolish) filledAfter=\(filledAfterPolish) coloured=\(coloured) "
            + "kinds=\(kinds) leaves=\(leaves) rows=\(rows) cards=\(cards) grids=\(grids) "
            + "split=\(splitSections) copied=\(copiedLines) closingPairsMended=\(closingPairsMended)"
    }
}

enum Score {
    static func outline(_ text: String) -> ScreenScore {
        var root = Outline.parse(text, isComplete: true, tokens: .standard, readsLookNumbers: false)
        var score = tree(root)
        score.filledBeforePolish = filledAsWritten(text)
        score.splitSections = max(0, root.children.count - sectionsAsWritten(text))
        score.copiedLines = ScreenPrompt.library
            .flatMap { $0.lines.components(separatedBy: "\n") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.count > 12 && text.contains($0) }
            .count
        let fixes = TreeValidator.fixGenerated(&root)
        score.valid = score.leaves > 0 && fixes.isEmpty
        if score.leaves == 0 { score.problems.append("nothing in it") }
        if !fixes.isEmpty { score.problems.append("fixed: " + fixes.map { "\($0.kind)" }.joined(separator: ", ")) }
        return score
    }

    static func filledAsWritten(_ text: String) -> Int {
        var count = 0
        for raw in lines(of: text) {
            var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("- ") || line.hasPrefix("• ") { line = String(line.dropFirst(2)) }
            let lower = line.lowercased()
            var items = [line]
            if let prefix = ["row:", "row -", "side by side:"].first(where: { lower.hasPrefix($0) }) {
                items = line.dropFirst(prefix.count).split(separator: "|").map(String.init)
            } else if lower == "column:" || lower == "card:" || (lower.hasPrefix("grid") && lower.hasSuffix(":")) {
                items = []
            }
            count += items.filter(isFilledButton).count
        }
        return count
    }

    private static func isFilledButton(_ item: String) -> Bool {
        var text = item.trimmingCharacters(in: .whitespaces)
        var look: [String] = []
        if let open = text.lastIndex(of: "["), text.hasSuffix("]") {
            look = text[text.index(after: open)..<text.index(before: text.endIndex)].split(separator: ",").map(String.init)
            text = String(text[..<open])
        }
        let name = text.firstIndex(of: ":").map { String(text[..<$0]) } ?? text
        guard LookWords.kind(named: name) == .button else { return false }
        let buttonLook = LookWords.look(from: look).properties[.buttonLook]
        return buttonLook == nil || buttonLook == .text(ButtonLook.filled.rawValue)
    }

    static func sectionsAsWritten(_ text: String) -> Int {
        var sections = 0
        var inSection = false
        var blank = false
        for raw in lines(of: text) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.allSatisfy({ $0 == "-" }) {
                blank = true
                continue
            }
            if line.hasPrefix("```") || line.hasPrefix("#") { continue }
            let indent = raw.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) }
            if !inSection || (blank && indent < 2) { sections += 1 }
            inSection = true
            blank = false
        }
        return sections
    }

    private static func lines(of text: String) -> [String] {
        text.replacingOccurrences(of: ";", with: "\n").components(separatedBy: .newlines)
    }

    static func a2ui(_ text: String) -> ScreenScore {
        var stream = A2UIStream(tokens: .standard)
        let root = stream.take(text, isComplete: true) ?? LayerNode(kind: .group)
        var score = tree(root)
        score.mendedLines = stream.mends
        let asWritten = A2UIImporter.importJSON(Data(text.utf8), tokens: .standard, trustsLayerLook: false).screens.first?.root
        score.filledBeforePolish = asWritten.map(filled) ?? 0
        let texts = Set(leaves(of: root).compactMap(\.content.text))
        score.copiedLines = exampleTexts.filter(texts.contains).count
        var fixed = root
        let fixes = TreeValidator.fixGenerated(&fixed)
        let diagnostics = stream.diagnostics.filter { $0.reason != .actionNotRun }
        score.valid = score.leaves > 0 && fixes.isEmpty && diagnostics.isEmpty
        if score.leaves == 0 { score.problems.append("nothing in it") }
        if !fixes.isEmpty { score.problems.append("fixed: " + fixes.map { "\($0.kind)" }.joined(separator: ", ")) }
        for diagnostic in diagnostics {
            score.problems.append("\(diagnostic.reason)\(diagnostic.componentID.map { " " + $0 } ?? "")\(diagnostic.path.map { " " + $0 } ?? ""): \(diagnostic.message)")
        }
        return score
    }

    private static let exampleTexts: Set<String> = Set(A2UIPrompt.library.flatMap { example in
        A2UIImporter.importJSON(Data(example.lines.utf8), tokens: .standard, trustsLayerLook: false).screens
            .flatMap { leaves(of: $0.root) }
            .compactMap(\.content.text)
            .filter { $0.count > 12 }
    })

    private static func tree(_ root: LayerNode) -> ScreenScore {
        var score = ScreenScore()
        let leaves = leaves(of: root)
        score.leaves = leaves.count
        score.kinds = Set(leaves.map(\.kind)).count
        score.filledAfterPolish = filled(root)
        score.coloured = all(root).filter { $0.style.tint != nil }.count
        for node in all(root).dropFirst() where node.isContainer {
            if node.kind == .card {
                score.cards += 1
                continue
            }
            switch node.resolvedLayout {
            case .grid: score.grids += 1
            case .stack(let stack) where stack.axis == .horizontal: score.rows += 1
            default: break
            }
        }
        return score
    }

    private static func filled(_ root: LayerNode) -> Int {
        all(root).filter { $0.kind == .button && ($0.content.buttonLook == nil || $0.content.buttonLook == .filled) }.count
    }

    private static func all(_ node: LayerNode) -> [LayerNode] {
        [node] + node.children.flatMap(all)
    }

    private static func leaves(of node: LayerNode) -> [LayerNode] {
        all(node).filter { !$0.isContainer }
    }
}

struct Summary {
    var label: String
    var scores: [ScreenScore] = []
    var errors: [String] = []
    var firstContent: [Duration] = []
    var answerStart: [Duration] = []
    var completion: [Duration] = []
    var outputTokens: [Int] = []

    var screens: Int { scores.count + errors.count }
    var valid: Int { scores.filter(\.valid).count }

    var firstContentP50: Double {
        guard !firstContent.isEmpty else { return 0 }
        return Double(Self.percentile(firstContent.map { Int(($0 / .milliseconds(1)).rounded()) }, 0.5))
    }

    var line: String {
        let count = scores.count + errors.count
        func perScreen(_ value: (ScreenScore) -> Int) -> String {
            count == 0 ? "-" : String(format: "%.2f", Double(scores.map(value).reduce(0, +)) / Double(count))
        }
        var parts = [
            "screens=\(count)",
            "valid=\(scores.filter(\.valid).count)",
            "errors=\(errors.count)",
            "screens>1filledBeforePolish=\(scores.filter { $0.filledBeforePolish > 1 }.count)",
            "screens>1filledAfterPolish=\(scores.filter { $0.filledAfterPolish > 1 }.count)",
            "colouredNodes=\(scores.map(\.coloured).reduce(0, +))",
            "kinds/screen=\(perScreen(\.kinds))",
            "leaves/screen=\(perScreen(\.leaves))",
            "rows/screen=\(perScreen(\.rows))",
            "cards/screen=\(perScreen(\.cards))",
            "grids/screen=\(perScreen(\.grids))",
            "splitSections=\(scores.map(\.splitSections).reduce(0, +))",
            "copiedExampleLines=\(scores.map(\.copiedLines).reduce(0, +))",
            "firstContent p50=\(Self.milliseconds(firstContent, 0.5)) p95=\(Self.milliseconds(firstContent, 0.95)) ms",
            "completion p50=\(Self.milliseconds(completion, 0.5)) p95=\(Self.milliseconds(completion, 0.95)) ms",
            "answerStart p50=\(Self.milliseconds(answerStart, 0.5)) p95=\(Self.milliseconds(answerStart, 0.95)) ms",
        ]
        if !outputTokens.isEmpty {
            parts.append("outputTokens total=\(outputTokens.reduce(0, +)) p50=\(Self.percentile(outputTokens, 0.5)) max=\(outputTokens.max() ?? 0)")
        }
        return "SUMMARY \(label): " + parts.joined(separator: " ")
    }

    private static func milliseconds(_ durations: [Duration], _ fraction: Double) -> String {
        guard !durations.isEmpty else { return "-" }
        let values = durations.map { Int(($0 / .milliseconds(1)).rounded()) }
        return "\(percentile(values, fraction))"
    }

    private static func percentile(_ values: [Int], _ fraction: Double) -> Int {
        let sorted = values.sorted()
        let rank = Int((fraction * Double(sorted.count)).rounded(.up))
        return sorted[min(max(rank, 1), sorted.count) - 1]
    }
}

enum HostedFormatRule {
    struct Result: Sendable {
        var valid: Int
        var screens: Int
        var firstContentP50: Double
    }

    static func decide(outline: Result, a2ui: Result) -> String {
        if a2ui.valid < outline.valid { return "outline" }
        if a2ui.firstContentP50 > outline.firstContentP50 * 1.25 { return "outline" }
        return "a2ui"
    }

    static func line(outline: Result, a2ui: Result) -> String {
        let change: String
        if outline.firstContentP50 > 0 {
            let percent = (a2ui.firstContentP50 - outline.firstContentP50) / outline.firstContentP50 * 100
            change = String(format: "%@%.0f%%", percent < 0 ? "\u{2212}" : "+", abs(percent))
        } else {
            change = "n/a"
        }
        return "hosted default: \(decide(outline: outline, a2ui: a2ui)) \u{2014} valid \(a2ui.valid)/\(a2ui.screens) vs "
            + "\(outline.valid)/\(outline.screens); first content p50 \(Int(a2ui.firstContentP50.rounded())) ms vs "
            + "\(Int(outline.firstContentP50.rounded())) ms (\(change))"
    }

    static let cases: [(Int, Int, Double, Double, String)] = [
        (24, 23, 1000, 1000, "outline"),
        (24, 24, 1000, 1300, "outline"),
        (24, 24, 1000, 1250, "a2ui"),
        (22, 24, 1000, 1200, "a2ui"),
    ]

    static func check() -> Bool {
        var held = 0
        for (outlineValid, a2uiValid, outlineP50, a2uiP50, expected) in cases {
            let answer = decide(outline: Result(valid: outlineValid, screens: 24, firstContentP50: outlineP50),
                                a2ui: Result(valid: a2uiValid, screens: 24, firstContentP50: a2uiP50))
            if answer == expected {
                held += 1
            } else {
                print("ERR rule (\(outlineValid), \(a2uiValid), \(outlineP50), \(a2uiP50)) gave \(answer), not \(expected)")
            }
        }
        print("rule \(held == cases.count ? "ok" : "FAILED"): \(held)/\(cases.count)")
        return held == cases.count
    }
}
