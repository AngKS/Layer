import Foundation

/// What a model is told to write a screen in, and read back with: the app's own (`ScreenFormat`).
typealias Format = ScreenFormat

/// One screen's scores, from the model's whole answer.
struct ScreenScore {
    /// A tree with something in it that `TreeValidator.fixGenerated` had nothing to fix in; for
    /// A2UI also with no diagnostic but `actionNotRun`.
    var valid = false
    /// Why it isn't valid.
    var problems: [String] = []
    /// Buttons that would be filled as the model wrote them, and after `Outline.withOnePrimaryAction`. For A2UI the
    /// first is read by importing the whole answer, broken lines and all, so an answer that import can't read reads 0.
    var filledBeforePolish = 0
    var filledAfterPolish = 0
    /// Nodes given a colour (a tint; "text grey" isn't one).
    var coloured = 0
    /// Different kinds among the leaves.
    var kinds = 0
    var leaves = 0
    var rows = 0
    var cards = 0
    var grids = 0
    /// Outline only: sections the parser made beyond the ones the model's blank lines started, such as a
    /// container 24 points from the lines written right above it.
    var splitSections = 0
    /// Lines of the prompt's examples found in the answer word for word: for the outline, an example line of
    /// more than 12 characters; for A2UI, a text of more than 12 characters that an example's component holds.
    var copiedLines = 0
    /// A2UI only: the lines the reader mended (`A2UIStream.mends`). The mends say nothing, so a mended screen can be
    /// valid; this counts them.
    var mendedLines: [A2UIStream.Mend] = []

    /// The lines read only once a closing pair too many was taken out.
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
    // MARK: The outline

    static func outline(_ text: String) -> ScreenScore {
        // Read as generation reads it: the numbers in a model's looks are passed over.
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

    /// The buttons an outline asks to be filled as it is written, before `withOnePrimaryAction` keeps one. Its lines
    /// are read as `Outline` reads them: semicolons are line breaks, indents and list marks are passed over, an opener
    /// holds no element itself, and a one-line row holds its `|`-separated elements.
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

    /// Whether `item`, written `kind: words [look]`, is a button with no look or a filled one.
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

    /// How many sections the model's blank lines make: runs of lines, each begun by the first line or by a top-level
    /// line after a blank one. A blank line before an indented line doesn't end its container, as in `Outline`.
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

    // MARK: A2UI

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

    /// The texts of more than 12 characters that the A2UI examples' components hold.
    private static let exampleTexts: Set<String> = Set(A2UIPrompt.library.flatMap { example in
        A2UIImporter.importJSON(Data(example.lines.utf8), tokens: .standard, trustsLayerLook: false).screens
            .flatMap { leaves(of: $0.root) }
            .compactMap(\.content.text)
            .filter { $0.count > 12 }
    })

    // MARK: Trees

    /// The scores a tree gives whatever it was written in.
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

    /// The buttons that are filled: with no look, or a filled one.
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

/// What a run of screens adds up to.
struct Summary {
    var label: String
    var scores: [ScreenScore] = []
    /// Screens the model gave no answer for, with why.
    var errors: [String] = []
    var firstContent: [Duration] = []
    /// When the answer itself began, after any reasoning: what first content is made of, beside the lines it waits for.
    var answerStart: [Duration] = []
    var completion: [Duration] = []
    var outputTokens: [Int] = []

    /// The screens the model answered or failed to, and those among them that are valid.
    var screens: Int { scores.count + errors.count }
    var valid: Int { scores.filter(\.valid).count }

    /// The median first-content time in milliseconds (0 when no screen had content), as `HostedFormatRule` reads it.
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

    /// The nearest-rank percentile, in whole milliseconds.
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

/// My call 8, in one place: which format the hosted models write by default, from a run of both over the same briefs.
enum HostedFormatRule {
    struct Result: Sendable {
        var valid: Int
        var screens: Int
        /// The median time to the first screen handed on, in milliseconds.
        var firstContentP50: Double
    }

    /// "a2ui" unless A2UI has fewer valid screens, or its first-content median is more than 25% above the outline's.
    static func decide(outline: Result, a2ui: Result) -> String {
        if a2ui.valid < outline.valid { return "outline" }
        if a2ui.firstContentP50 > outline.firstContentP50 * 1.25 { return "outline" }
        return "a2ui"
    }

    /// The line `run.sh hosted <model> both` ends with.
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

    /// The four cases `run.sh check` holds the rule to: (outline valid, A2UI valid, outline p50, A2UI p50, the expected
    /// answer), each over 24 screens.
    static let cases: [(Int, Int, Double, Double, String)] = [
        (24, 23, 1000, 1000, "outline"),
        (24, 24, 1000, 1300, "outline"),
        (24, 24, 1000, 1250, "a2ui"),
        (22, 24, 1000, 1200, "a2ui"),
    ]

    /// Prints `rule ok: 4/4` when every case gives its answer; true then.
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
