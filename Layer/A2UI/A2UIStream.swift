import Foundation
import OrderedJSON

struct A2UIStream: Sendable {
    private let tokens: DesignTokens
    private var linesLooked = 0
    private var good: [String] = []
    private var goodImported = 0
    private var broken: [A2UIDiagnostic] = []
    private var written: [String: OrderedJSON.JSONValue] = [:]
    private var rewritten: [A2UIDiagnostic] = []
    private var lastImport: [A2UIDiagnostic] = []
    private var handedOn: [Shown] = []
    private var isComplete = false
    private(set) var mends: [Mend] = []

    struct Mend: Equatable, Sendable {
        enum Kind: Sendable {
            case controlCharacters
            case closingPairTooMany
        }

        let line: Int
        let kind: Kind
    }

    init(tokens: DesignTokens) {
        self.tokens = tokens
    }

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
        let shown = root.leaves.map(Shown.init)
        guard shown.count > handedOn.count || (shown.count == handedOn.count && shown != handedOn) else { return nil }
        handedOn = shown
        return root
    }

    var diagnostics: [A2UIDiagnostic] {
        isComplete ? broken + rewritten + lastImport : []
    }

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

    private static func lines(of text: String) -> [String] {
        text.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false).map { String(Substring($0)) }
    }

    private static func isFence(_ line: String) -> Bool {
        line.hasPrefix("```")
    }

    private static let messageNames: Set<String> = [
        "createSurface", "updateComponents", "updateDataModel", "deleteSurface", "callRendererFunction", "agentFunctionResponse",
    ]

    private enum Reading {
        case message(String, OrderedJSON.JSONValue, mends: [Mend.Kind])
        case skipped(String)
    }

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

    private enum Decoded {
        case message(OrderedJSON.JSONValue)
        case skipped(String)
    }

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

    private struct StringScanner {
        enum Place {
            case outside
            case opening
            case inside(afterBackslash: Bool)
            case closing
        }

        private(set) var isInString = false
        private var afterBackslash = false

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

    private static func holdsComponents(_ message: OrderedJSON.JSONValue) -> Bool {
        guard let update = message.objectValue?["updateComponents"]?.objectValue,
              update["surfaceId"]?.stringValue != nil,
              let components = update["components"]?.arrayValue
        else { return false }
        return !components.isEmpty
    }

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

    private struct Shown: Equatable {
        var kind: ElementKind
        var content: LayerNode.Content
        var name: String?

        init(_ leaf: LayerNode) {
            kind = leaf.kind
            content = leaf.content
            name = leaf.name
        }
    }

    private static func markGenerated(_ node: inout LayerNode) {
        if node.source?.origin != .template { node.source?.origin = .generated }
        for index in node.children.indices {
            markGenerated(&node.children[index])
        }
    }
}
