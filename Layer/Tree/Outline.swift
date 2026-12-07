import CoreGraphics
import Foundation

enum Outline {
    static let maxNesting = 30

    static func parse(_ text: String, isComplete: Bool) -> LayerNode {
        parse(text, isComplete: isComplete, tokens: .standard)
    }

    static func parse(_ text: String, isComplete: Bool, tokens: DesignTokens, readsLookNumbers: Bool = true) -> LayerNode {
        var builder = Builder(tokens: tokens, readsLookNumbers: readsLookNumbers)
        var lines = text.replacingOccurrences(of: ";", with: "\n").components(separatedBy: .newlines)
        if !isComplete, !lines.isEmpty { lines.removeLast() }
        for line in lines { builder.add(line) }
        return builder.finish()
    }

    private struct Frame {
        var node: LayerNode
        var depth: Int
        var joinsSection = false
        var blockLines: [String]?
    }

    private struct Builder {
        let tokens: DesignTokens
        let readsLookNumbers: Bool
        var frames: [Frame]
        var section: LayerNode?
        var breakPending = false

        init(tokens: DesignTokens, readsLookNumbers: Bool) {
            self.tokens = tokens
            self.readsLookNumbers = readsLookNumbers
            frames = [Frame(node: Outline.root(tokens), depth: -1)]
        }

        mutating func add(_ rawLine: String) {
            var (steps, line) = Outline.indent(of: rawLine)
            if line.isEmpty || line.allSatisfy({ $0 == "-" }) {
                breakPending = true
                return
            }
            if line.hasPrefix("```") || line.hasPrefix("#") { return }
            if line.hasPrefix("- ") || line.hasPrefix("• ") {
                line = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if line.isEmpty { return }
            }

            while frames.count > 1, frames[frames.count - 1].depth >= steps { pop() }
            steps = min(steps, frames[frames.count - 1].depth + 1)
            defer { breakPending = false }
            if steps == 0, breakPending { closeSection() }

            if frames[frames.count - 1].blockLines != nil {
                if let opener = Outline.container(from: line, tokens: tokens) {
                    frames[frames.count - 1].blockLines? += opener.inlineItems ?? []
                } else if Outline.blockOpener(from: line) == nil {
                    frames[frames.count - 1].blockLines?.append(line)
                }
                return
            }

            if let (block, values) = Outline.blockOpener(from: line) {
                guard frames.count <= Outline.maxNesting else { return }
                let joinsSection = frames.count == 1 && section != nil && !block.standsOnTheScreen
                frames.append(Frame(node: LayerNode.block(block, setting: values, tokens: tokens), depth: steps,
                                    joinsSection: joinsSection, blockLines: []))
            } else if let opener = Outline.container(from: line, tokens: tokens) {
                guard frames.count <= Outline.maxNesting else { return }
                let joinsSection = frames.count == 1 && (opener.inlineItems != nil || section != nil)
                var container = opener.node
                if let items = opener.inlineItems {
                    container.children = items.compactMap { Outline.leaf($0, readsLookNumbers: readsLookNumbers) }
                }
                frames.append(Frame(node: container, depth: steps, joinsSection: joinsSection))
            } else if let leaf = Outline.leaf(line, readsLookNumbers: readsLookNumbers) {
                if frames.count == 1 {
                    section = section ?? Outline.section(tokens)
                    section?.children.append(leaf)
                } else {
                    frames[frames.count - 1].node.children.append(leaf)
                }
            }
        }

        private mutating func pop() {
            var frame = frames.removeLast()
            guard !frame.node.children.isEmpty else { return }
            let after = frame.blockLines.map { Outline.fillSlots(of: &frame.node, with: $0, readsLookNumbers: readsLookNumbers) } ?? []
            if frames.count == 1 {
                if frame.joinsSection {
                    section = section ?? Outline.section(tokens)
                    section?.children.append(frame.node)
                } else {
                    closeSection()
                    frames[0].node.children.append(frame.node)
                }
                if !after.isEmpty {
                    section = section ?? Outline.section(tokens)
                    section?.children += after
                }
            } else {
                frames[frames.count - 1].node.children.append(frame.node)
                frames[frames.count - 1].node.children += after
            }
        }

        private mutating func closeSection() {
            if let section, !section.children.isEmpty { frames[0].node.children.append(section) }
            section = nil
        }

        mutating func finish() -> LayerNode {
            while frames.count > 1 { pop() }
            closeSection()
            var root = frames[0].node
            Outline.keyAndPolish(&root)
            root.alignTextWithContainers()
            return root
        }
    }

    private static func indent(of raw: String) -> (steps: Int, line: String) {
        var width = 0
        for character in raw {
            if character == "\t" { width += 2 } else if character == " " { width += 1 } else { break }
        }
        return (width / 2, raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func container(from line: String, tokens: DesignTokens) -> (node: LayerNode, inlineItems: [String]?)? {
        let lower = line.lowercased()
        if lower == "column:" { return (makeColumn(spacing: tokens.spacing(nearest: 12)), nil) }
        if lower == "card:" { return (makeCard(tokens), nil) }
        if lower.hasPrefix("grid"), lower.hasSuffix(":") {
            let count = lower.dropFirst(4).dropLast().trimmingCharacters(in: .whitespaces)
            if count.isEmpty { return (makeGrid(columns: 2, tokens), nil) }
            if let columns = Int(count) { return (makeGrid(columns: columns, tokens), nil) }
            return nil
        }
        let scrolls = lower.hasPrefix(scrollingRow)
        let rowPrefix = scrolls ? scrollingRow : ["row:", "row -", "side by side:"].first { lower.hasPrefix($0) }
        if let rowPrefix {
            let rest = String(line.dropFirst(rowPrefix.count)).trimmingCharacters(in: .whitespaces)
            let items = rest.isEmpty ? nil : rest.split(separator: "|").map(String.init)
            return (makeRow(tokens, scrolls: scrolls), items)
        }
        return nil
    }

    private static func splitLook(_ written: String) -> (text: String, look: [String]) {
        var text = written.trimmingCharacters(in: .whitespaces)
        var look: [String] = []
        if let open = text.lastIndex(of: "["), text.hasSuffix("]") {
            look = text[text.index(after: open)..<text.index(before: text.endIndex)]
                .split(separator: ",").map { String($0) }
            text = String(text[..<open]).trimmingCharacters(in: .whitespaces)
        }
        return (text, look)
    }

    private static func parts(of written: String) -> (kind: ElementKind, words: String, look: [String])? {
        var (text, look) = splitLook(written)
        guard !text.isEmpty || !look.isEmpty else { return nil }

        var kind = ElementKind.text
        if let colon = text.firstIndex(of: ":"), let named = LookWords.kind(named: String(text[..<colon])) {
            kind = named
            text = String(text[text.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        } else if let named = LookWords.kind(named: text) {
            kind = named
            text = ""
        }
        return (kind, text.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”'")), look)
    }

    private static func asked(_ look: [String], readsLookNumbers: Bool) -> Look {
        var asked = LookWords.look(from: look)
        asked.pinned = nil
        return readsLookNumbers ? asked : asked.withoutNumbers
    }

    private static func apply(_ look: [String], to node: inout LayerNode, readsLookNumbers: Bool) {
        var asked = asked(look, readsLookNumbers: readsLookNumbers)
        if asked.tint == node.kind.spec.tint { asked.tint = nil }
        asked.apply(to: &node)
    }

    static func blockOpener(from line: String) -> (block: BlockSpec, values: [PropertyKey: PropertyValue])? {
        var written = line.trimmingCharacters(in: .whitespaces)
        if written.hasSuffix(":") { written.removeLast() }
        var (text, look) = splitLook(written)
        if let colon = text.firstIndex(of: ":") {
            look += text[text.index(after: colon)...].split(separator: ",").map(String.init)
            text = String(text[..<colon])
        }
        guard let block = Catalogue.block(named: text) else { return nil }
        return (block, block.values(fromLook: look))
    }

    fileprivate static func fillSlots(of block: inout LayerNode, with lines: [String], readsLookNumbers: Bool) -> [LayerNode] {
        var slots: [(path: [Int], kind: ElementKind)] = []
        func collect(_ node: LayerNode, _ path: [Int]) {
            for (index, child) in node.children.enumerated() {
                if child.isContainer { collect(child, path + [index]) } else { slots.append((path + [index], child.kind)) }
            }
        }
        collect(block, [])
        let words: Set<ElementKind> = [.title, .body, .text]
        var filled = Set<Int>()
        var rest: [LayerNode] = []
        for line in lines {
            guard let (kind, text, look) = parts(of: line) else { continue }
            let slot = slots.indices.first { !filled.contains($0) && slots[$0].kind == kind }
                ?? (words.contains(kind) ? slots.indices.first { !filled.contains($0) && words.contains(slots[$0].kind) } : nil)
            guard let slot else {
                if let leaf = leaf(line, readsLookNumbers: readsLookNumbers) { rest.append(leaf) }
                continue
            }
            filled.insert(slot)
            edit(slots[slot].path, in: &block) { leaf in
                if !text.isEmpty { leaf.content[leaf.kind.spec.wordsKey] = .text(text) }
                apply(look, to: &leaf, readsLookNumbers: readsLookNumbers)
            }
        }
        return rest
    }

    private static func edit(_ path: [Int], in node: inout LayerNode, _ change: (inout LayerNode) -> Void) {
        guard let first = path.first, node.children.indices.contains(first) else { change(&node)
return }
        if path.count == 1 { change(&node.children[first]) } else { edit(Array(path.dropFirst()), in: &node.children[first], change) }
    }

    private static func leaf(_ written: String, readsLookNumbers: Bool) -> LayerNode? {
        guard let (kind, text, look) = parts(of: written) else { return nil }

        var node = LayerNode(kind: kind)
        node.source = LayerNode.Source(origin: .generated, key: nil)
        (node.width, node.height) = NaturalSize.defaultSizing(for: kind)
        let key = kind.spec.wordsKey
        if kind.spec.hasWords {
            if text.isEmpty || !node.setWords(text), let placeholder = kind.spec.property(key)?.placeholder {
                node.content[key] = placeholder
            }
        } else if !text.isEmpty {
            node.content[key] = .text(text)
        }
        apply(look, to: &node, readsLookNumbers: readsLookNumbers)
        return node
    }

    private static func container(kind: ElementKind, layout: LayerNode.Layout) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.layout = layout
        node.source = LayerNode.Source(origin: .generated, key: nil)
        node.width = LayerNode.Sizing(.fill(weight: 1))
        node.height = LayerNode.Sizing(.fit)
        return node
    }

    private static func column(spacing: CGFloat, alignment: LayerNode.CrossAlignment = .start) -> LayerNode.Layout {
        .stack(LayerNode.Stack(axis: .vertical, spacing: spacing, alignment: alignment))
    }

    private static func root(_ tokens: DesignTokens) -> LayerNode {
        container(kind: .group, layout: column(spacing: tokens.spacing(nearest: 24)))
    }
    private static func section(_ tokens: DesignTokens) -> LayerNode { makeColumn(spacing: tokens.spacing(nearest: 12)) }
    private static func makeColumn(spacing: CGFloat) -> LayerNode { container(kind: .group, layout: column(spacing: spacing)) }

    static let scrollingRow = "scrolling row:"

    private static func makeRow(_ tokens: DesignTokens, scrolls: Bool) -> LayerNode {
        let stack = LayerNode.Stack(axis: .horizontal, spacing: tokens.spacing(nearest: 12), alignment: scrolls ? .start : .center,
                                    scrolls: scrolls)
        return container(kind: .group, layout: .stack(stack))
    }

    private static func makeGrid(columns: Int, _ tokens: DesignTokens) -> LayerNode {
        let gap = tokens.spacing(nearest: 12)
        return container(kind: .group, layout: .grid(LayerNode.Grid(
            columns: min(max(columns, 1), 12), columnSpacing: gap, rowSpacing: gap,
            alignment: LayerNode.Alignment(horizontal: .start, vertical: .start))))
    }

    private static func makeCard(_ tokens: DesignTokens) -> LayerNode {
        var node = container(kind: .card, layout: column(spacing: tokens.spacing(nearest: 8)))
        node.padding = LayerNode.Padding(all: tokens.card.padding)
        return node
    }

    private static func keyName(_ node: LayerNode) -> String {
        if let block = node.block { return block.mark }
        guard node.isContainer else { return node.kind.rawValue }
        if node.kind == .card { return "card" }
        switch node.resolvedLayout {
        case .grid: return "grid"
        case .stack(let stack): return stack.axis == .horizontal ? "row" : "group"
        case .free, .overlay: return "group"
        }
    }

    private static func keyAndPolish(_ root: inout LayerNode) {
        root.source?.key = ""
        key(&root)
        root = withOnePrimaryAction(root)
    }

    static func withOnePrimaryAction(_ root: LayerNode) -> LayerNode {
        var root = root
        onePrimaryAction(in: &root)
        return root
    }

    private static func key(_ node: inout LayerNode) {
        var counts: [String: Int] = [:]
        for index in node.children.indices {
            let name = keyName(node.children[index])
            let ordinal = counts[name, default: 0]
            counts[name] = ordinal + 1
            let prefix = (node.source?.key).flatMap { $0.isEmpty ? nil : $0 + "/" } ?? ""
            node.children[index].source?.key = "\(prefix)\(name):\(ordinal)"
            key(&node.children[index])
        }
    }

    private static func onePrimaryAction(in root: inout LayerNode) {
        var filled: [[Int]] = [], explicit: [[Int]] = [], bordered: [[Int]] = [], inBar: [[Int]] = []
        func scan(_ node: LayerNode, path: [Int], isBar: Bool = false) {
            let inRow: Bool = {
                if case .stack(let stack) = node.resolvedLayout { return stack.axis == .horizontal }
                return false
            }()
            for (index, child) in node.children.enumerated() {
                let childPath = path + [index]
                if child.kind == .button {
                    switch child.content.buttonLook {
                    case nil: filled.append(childPath)
                    case .filled: filled.append(childPath); explicit.append(childPath)
                    case .bordered: if !inRow { bordered.append(childPath) }
                    case .plain: break
                    }
                    if isBar, child.content.buttonLook == nil || child.content.buttonLook == .filled { inBar.append(childPath) }
                } else {
                    scan(child, path: childPath, isBar: isBar || child.block?.id == Catalogue.bottomActionBar.id)
                }
            }
        }
        func edit(_ path: [Int], in node: inout LayerNode, _ change: (inout LayerNode, _ parentIsRow: Bool) -> Void) {
            guard let first = path.first else { return }
            if path.count == 1 {
                var isRow = false
                if case .stack(let stack) = node.resolvedLayout { isRow = stack.axis == .horizontal }
                change(&node.children[first], isRow)
            } else {
                edit(Array(path.dropFirst()), in: &node.children[first], change)
            }
        }
        scan(root, path: [])
        if filled.isEmpty, let last = bordered.last {
            edit(last, in: &root) { button, _ in button.content.buttonLook = nil }
            return
        }
        guard filled.count > 1 else { return }
        let keeper = inBar.first ?? (explicit.count == 1 ? explicit[0] : filled[0])
        for path in filled where path != keeper {
            edit(path, in: &root) { button, inRow in button.content.buttonLook = inRow ? .plain : .bordered }
        }
    }
}
