import Foundation
import OrderedJSON

/// A screen read as a model asked for A2UI 1.0 writes it, one message per line (call 9): each time a finished line
/// adds to the screen, the screen so far is handed on, as `OutlineStream` hands on an outline's.
///
/// - Each finished line is decoded only through the importer's guarded `decodeJSON` (F1). It is good when it is a
///   JSON object that is an A2UI 1.0 message (F2). Any other line (not JSON, nested too deep, a bare string, number
///   or null, or JSON that isn't an A2UI 1.0 message) is skipped and reported once, by its line number, here: the
///   importer never sees it. A line that isn't JSON may be mended, in two ways that change no text (`read(_:)`): a raw
///   control character inside a string, such as a tab, is escaped (2026-11-26); and a line closed with a pair too
///   many, `…}]}]}}` where `…}]}}` belongs, has that `]` and `}` taken out, both outside every string (2026-11-27).
///   Any other slip in the JSON itself, a comma, a colon or any other bracket, is never guessed at. A mended line is
///   listed (`mends`) and said nowhere, since the screen is what the model wrote.
/// - The good lines go to the importer as they were written, a message per line and never wrapped in an array, with
///   the design's tokens and without trusting Layer's look: a model never picks a number (§14). The one change is to
///   an `Icon` a model named outside A2UI's set, which is read as the model meant it (`A2UIIcons.meant(byIconNamed:)`),
///   as an outline's `symbol:` line is read.
/// - A component a later line writes again, differently, is said (`noteRewrites`), as the importer says two
///   components with one id in one message.
/// - An answer that ends with no good line was most likely pretty-printed, so it is read whole, as one payload. Its
///   lines' failures are dropped, since they were parts of that payload.
/// - Blank lines, code fences and the half-written last line are passed over.
///
/// Each screen handed on is keyed by its component ids, with ids fresh from the import, so the reconciler maps the
/// keys to the ids the screen already has. It builds on macOS, for the screen harness.
struct A2UIStream: Sendable {
    private let tokens: DesignTokens
    /// How many of the answer's lines have been looked at.
    private var linesLooked = 0
    /// The lines that are A2UI 1.0 messages, as written.
    private var good: [String] = []
    /// How many good lines the last import read.
    private var goodImported = 0
    /// One for each line that isn't an A2UI 1.0 message.
    private var broken: [A2UIDiagnostic] = []
    /// Each component the good lines wrote, by its surface and id, as written.
    private var written: [String: OrderedJSON.JSONValue] = [:]
    /// One for each component a line wrote again, differently, after an earlier line wrote it.
    private var rewritten: [A2UIDiagnostic] = []
    /// What the last import couldn't bring in.
    private var lastImport: [A2UIDiagnostic] = []
    /// The leaves of the last screen handed on.
    private var handedOn = 0
    private var isComplete = false
    /// Each line read only once mended, in order: a line mended both ways is listed twice, its control characters
    /// first. Nothing is said of them; the screen harness counts them.
    private(set) var mends: [Mend] = []

    /// A line of the answer that was read only once mended, and how (`read(_:)`).
    struct Mend: Equatable, Sendable {
        enum Kind: Sendable {
            /// A raw control character inside a string, escaped.
            case controlCharacters
            /// A `]` and a `}` too many, straight before the line's last `}`, taken out.
            case closingPairTooMany
        }

        /// The line's number in the answer, from 1, as a skipped line is said.
        let line: Int
        let kind: Kind
    }

    /// `tokens` are the design's: the screen's spacings and a card's padding come from them, never from the model.
    init(tokens: DesignTokens) {
        self.tokens = tokens
    }

    /// The screen so far when it has more leaves than the last one handed on; nil otherwise. `text` is the whole
    /// answer so far; when it isn't complete, its last line may be half written and waits.
    mutating func take(_ text: String, isComplete: Bool) -> LayerNode? {
        var lines = Self.lines(of: text)
        if !isComplete { lines.removeLast() }
        self.isComplete = isComplete
        while linesLooked < lines.count {
            let number = linesLooked + 1
            let line = lines[linesLooked].trimmingCharacters(in: .whitespacesAndNewlines)
            linesLooked += 1
            guard !line.isEmpty, !Self.isFence(line) else { continue }
            switch Self.read(line) {
            case .skipped(let reason):
                broken.append(A2UIDiagnostic(reason: .parseFailed, path: "line \(number)", message: reason))
            case .message(let message, let value, let mended):
                good.append(message)
                noteRewrites(in: value, line: number)
                mends += mended.map { Mend(line: number, kind: $0) }
            }
        }

        let payload: String
        if isComplete, good.isEmpty {
            // Pretty-printed, most likely: its lines were parts of one payload, so they aren't reported one by one.
            broken = []
            payload = lines.filter { !Self.isFence($0.trimmingCharacters(in: .whitespacesAndNewlines)) }.joined(separator: "\n")
            guard !payload.allSatisfy(\.isWhitespace) else { return nil }
        } else {
            guard good.count > goodImported else { return nil }
            goodImported = good.count
            payload = good.joined(separator: "\n")
        }

        let imported = A2UIImporter.importJSON(Data(payload.utf8), tokens: tokens, trustsLayerLook: false)
        lastImport = imported.diagnostics
        guard var root = imported.screens.first?.root else { return nil }
        root = Outline.withOnePrimaryAction(root)
        Self.markGenerated(&root)
        guard root.leafCount > handedOn else { return nil }
        handedOn = root.leafCount
        return root
    }

    /// Once the answer is complete: the lines that weren't A2UI 1.0 messages, the components written again
    /// differently, then the last import's diagnostics. Empty until then, since a screen half written holds references
    /// that the lines still to come resolve.
    var diagnostics: [A2UIDiagnostic] {
        isComplete ? broken + rewritten + lastImport : []
    }

    /// Says each component `message` writes that an earlier line wrote differently. A model is told to write each
    /// component once, a component a message, so the same id given to two components is a component written again: the
    /// later one is used, as A2UI says, and what was written first isn't on the screen, which is said, as the importer
    /// says two components with one id in one message (2026-11-26). Written again the same, it changes nothing.
    private mutating func noteRewrites(in message: OrderedJSON.JSONValue, line number: Int) {
        guard let update = message.objectValue?["updateComponents"]?.objectValue,
              let surface = update["surfaceId"]?.stringValue,
              let components = update["components"]?.arrayValue
        else { return }
        var now: [String: OrderedJSON.JSONValue] = [:]
        for component in components {
            guard let id = component.objectValue?["id"]?.stringValue else { continue }
            let key = surface + "\u{0}" + id
            if let earlier = written[key], earlier != component {
                rewritten.append(A2UIDiagnostic(
                    reason: .duplicateID, componentID: id, path: "line \(number)",
                    message: "An earlier line wrote a different component with this id, so this later one is used."))
            }
            now[key] = component
        }
        written.merge(now) { _, new in new }
    }

    // MARK: Lines

    /// The answer's lines, split at the newline byte as the importer splits them: JSON never holds one in a string.
    private static func lines(of text: String) -> [String] {
        text.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false).map { String(Substring($0)) }
    }

    private static func isFence(_ line: String) -> Bool {
        line.hasPrefix("```")
    }

    /// The A2UI 1.0 messages: each is one of these, beside its `version`.
    private static let messageNames: Set<String> = [
        "createSurface", "updateComponents", "updateDataModel", "deleteSurface", "callRendererFunction", "agentFunctionResponse",
    ]

    /// A line as it is read: the message the importer is given, as text and decoded, with the mends that made it read;
    /// or why it's skipped.
    private enum Reading {
        case message(String, OrderedJSON.JSONValue, mends: [Mend.Kind])
        case skipped(String)
    }

    /// A line read as a model's message (`message(in:)`). A line that isn't JSON is mended, keeping the first of these
    /// that reads:
    /// 1. each raw control character inside a string, such as a tab, escaped, which is the same text
    ///    (`escapingControlCharacters(in:)`);
    /// 2. a closing pair too many taken out (`withoutAClosingPairTooMany(in:)`), from the line with its control
    ///    characters escaped when it had any, so a line may carry both slips. That removes one `]` and one `}`, outside
    ///    every string, and changes no text. It is kept only when the line is then an `updateComponents` message with
    ///    its surface and at least one component, the only line a model was seen to slip so.
    ///
    /// Neither is said anywhere; the stream lists the line (`mends`). Any other slip is never guessed at, so the line is
    /// skipped. Each `Icon` in a message is then what the model meant by it (`A2UIIcons.meant(byIconNamed:)`).
    private static func read(_ line: String) -> Reading {
        var text = line
        var mended: [Mend.Kind] = []
        var decoded = message(in: line)
        if case .skipped = decoded {
            let escaped = escapingControlCharacters(in: line)
            if let escaped, case .message(let value) = message(in: escaped) {
                text = escaped
                decoded = .message(value)
                mended = [.controlCharacters]
            } else if let paired = withoutAClosingPairTooMany(in: escaped ?? line), case .message(let value) = message(in: paired),
                      holdsComponents(value) {
                text = paired
                decoded = .message(value)
                mended = (escaped == nil ? [] : [.controlCharacters]) + [.closingPairTooMany]
            }
        }
        switch decoded {
        case .skipped(let reason):
            return .skipped(reason)
        case .message(let value):
            guard let meant = iconsAsMeant(in: value), let written = try? meant.serialized() else {
                return .message(text, value, mends: mended)
            }
            return .message(written, meant, mends: mended)
        }
    }

    /// A line decoded as an A2UI 1.0 message: a JSON object whose `version` is "1.0", holding one message, as an
    /// object, beside it. Otherwise why it's skipped.
    private static func message(in line: String) -> Decoded {
        switch A2UIImporter.decodeJSON(Data(line.utf8)) {
        case .tooDeep:
            return .skipped("This line is nested more than \(A2UIImporter.maximumJSONDepth) deep, deeper than any A2UI, so it's skipped.")
        case .notJSON:
            return .skipped("This line isn't JSON, so it's skipped.")
        case .value(let value):
            guard let fields = value.objectValue, fields["version"]?.stringValue == "1.0" else {
                return .skipped("This line isn't an A2UI 1.0 message, so it's skipped.")
            }
            let names = fields.keys.filter { $0 != "version" }
            guard names.count == 1, let name = names.first, messageNames.contains(name), fields[name]?.objectValue != nil else {
                return .skipped("This line isn't an A2UI 1.0 message, so it's skipped.")
            }
            return .message(value)
        }
    }

    /// A line decoded: the message, or why it's skipped.
    private enum Decoded {
        case message(OrderedJSON.JSONValue)
        case skipped(String)
    }

    /// The line with each raw control character inside a string written as JSON writes it (`\t`, `\u0001`); nil when
    /// there is none. One outside a string is left as it is, so the line still isn't JSON. Nil too when one comes
    /// straight after a backslash: that is a broken escape, and escaping the character would change the text (a
    /// backslash and a TAB would read as a backslash and a "t"). Strings are read as `StringScanner` reads them.
    private static func escapingControlCharacters(in line: String) -> String? {
        var escaped = ""
        var changed = false
        var scanner = StringScanner()
        for scalar in line.unicodeScalars {
            guard case .inside(let afterBackslash) = scanner.place(of: scalar), scalar.value < 0x20 else {
                escaped.unicodeScalars.append(scalar)
                continue
            }
            if afterBackslash { return nil }
            changed = true
            switch scalar {
            case "\t": escaped += "\\t"
            case "\r": escaped += "\\r"
            case "\n": escaped += "\\n"
            case "\u{8}": escaped += "\\b"
            case "\u{C}": escaped += "\\f"
            default: escaped += String(format: "\\u%04x", scalar.value)
            }
        }
        return changed ? escaped : nil
    }

    /// The line with the `]}` straight before its last `}` taken out: a line closed with a pair too many, as a model
    /// closes the line of the last thing a Column or Row holds when it closes that Column or Row too, `…}]}]}}` where
    /// `…}]}}` belongs (2026-11-26). Nil unless
    /// - the line, trimmed, ends `]}]}}`;
    /// - those five characters lie outside every string: none of them is a quote or a backslash, so they do when the
    ///   line ends outside one, read as `StringScanner` reads it, as the control-character mend does;
    /// - the line's strings, keys and values, read in order, are the same after as before, so no text changed.
    ///
    /// The line is trimmed as `take` trims each line, which changes nothing for the lines `read(_:)` gives it: `take`
    /// has trimmed them with the same set already, and escaping control characters leaves no whitespace at either end.
    /// So what it gives is what it is given less that `]` and `}`. Whether that is a message is for `read(_:)` to say.
    /// Not private, so its tests can read what it gives.
    static func withoutAClosingPairTooMany(in line: String) -> String? {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasSuffix("]}]}}") else { return nil }
        let before = strings(in: line)
        guard !before.endsInOne else { return nil }
        var mended = line
        let lastBrace = mended.index(before: mended.endIndex)
        mended.removeSubrange(mended.index(lastBrace, offsetBy: -2)..<lastBrace)
        let after = strings(in: mended)
        guard after.strings == before.strings, !after.endsInOne else { return nil }
        return mended
    }

    /// The strings in `line`, keys and values, in order and as written, escapes and all, read as `StringScanner` reads
    /// them. `endsInOne` when the line ends inside a string, which is then the last.
    private static func strings(in line: String) -> (strings: [String], endsInOne: Bool) {
        var strings: [String] = []
        var current = ""
        var scanner = StringScanner()
        for scalar in line.unicodeScalars {
            switch scanner.place(of: scalar) {
            case .outside: break
            case .opening: current = ""
            case .inside: current.unicodeScalars.append(scalar)
            case .closing: strings.append(current)
            }
        }
        return scanner.isInString ? (strings + [current], true) : (strings, false)
    }

    /// Reads a line a scalar at a time as JSON's strings go, for both mends, so that they agree on what is inside a
    /// string: a quote opens or closes one, but a quote straight after a backslash inside a string is part of it;
    /// outside a string a backslash is only a character.
    private struct StringScanner {
        /// Where a scalar lies.
        enum Place {
            case outside
            /// The quote that opens a string.
            case opening
            /// In a string, straight after a backslash or not.
            case inside(afterBackslash: Bool)
            /// The quote that closes a string.
            case closing
        }

        /// Whether the scalars read so far end inside a string.
        private(set) var isInString = false
        private var afterBackslash = false

        /// Where `scalar`, the line's next, lies.
        mutating func place(of scalar: Unicode.Scalar) -> Place {
            guard isInString else {
                guard scalar == "\"" else { return .outside }
                isInString = true
                return .opening
            }
            if afterBackslash {
                afterBackslash = false
                return .inside(afterBackslash: true)
            }
            switch scalar {
            case "\\":
                afterBackslash = true
                return .inside(afterBackslash: false)
            case "\"":
                isInString = false
                return .closing
            default:
                return .inside(afterBackslash: false)
            }
        }
    }

    /// Whether `message` is an `updateComponents` message with its surface and at least one component.
    private static func holdsComponents(_ message: OrderedJSON.JSONValue) -> Bool {
        guard let update = message.objectValue?["updateComponents"]?.objectValue,
              update["surfaceId"]?.stringValue != nil,
              let components = update["components"]?.arrayValue
        else { return false }
        return !components.isEmpty
    }

    /// `message` with each `Icon` named outside A2UI's set as the model meant it (`A2UIIcons.meant(byIconNamed:)`):
    /// A2UI's icon of the same letters, or Layer's own symbol by the name as written. Layer's symbol is in Layer's
    /// catalogue, so an Icon that names another catalogue of its own is left as written. Nil when there is none.
    private static func iconsAsMeant(in message: OrderedJSON.JSONValue) -> OrderedJSON.JSONValue? {
        guard case .object(var fields) = message, case .object(var update)? = fields["updateComponents"],
              case .array(var components)? = update["components"]
        else { return nil }
        var changed = false
        for index in components.indices {
            guard case .object(var component) = components[index], component["component"]?.stringValue == "Icon",
                  let name = component["name"]?.stringValue
            else { continue }
            switch A2UIIcons.meant(byIconNamed: name) {
            case .icon(let a2uiName) where a2uiName == name:
                continue
            case .icon(let a2uiName):
                component["name"] = .string(a2uiName)
            case .symbol(let symbol):
                guard component["@catalogId"].map({ $0.stringValue == LayerCatalog.id }) ?? true else { continue }
                component["component"] = .string("LayerSymbol")
                component["name"] = .string(symbol)
            }
            components[index] = .object(component)
            changed = true
        }
        guard changed else { return nil }
        update["components"] = .array(components)
        fields["updateComponents"] = .object(update)
        return .object(fields)
    }

    /// A model wrote it, so every node says so; the importer marks what it reads as imported.
    private static func markGenerated(_ node: inout LayerNode) {
        node.source?.origin = .generated
        for index in node.children.indices {
            markGenerated(&node.children[index])
        }
    }
}
