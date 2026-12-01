import CoreGraphics
import Foundation

/// The compact indented format the on-device model writes whole screens in (spec §6):
///
///     column:
///       title: Profile
///       row:
///         avatar
///         text: Alex Tan [bold]
///       card:
///         text: About me
///       grid 2:
///         text: 24 Projects
///         text: 8 Teams
///     row: text: Wi-Fi | toggle [on]
///
/// It reads into a `LayerNode` tree. Parsing is tolerant and streaming: it never throws, and
/// each finished line extends the tree.
enum Outline {
    /// The deepest a container may nest. A line that would open a deeper one is read as its
    /// children's sibling instead, so a runaway outline can't build a runaway tree.
    static let maxNesting = 30

    /// The screen root: a column with spacing 24 holding the outline's sections. A run of lines
    /// at the top level is a section (a column, spacing 12), ended by a blank line. A container
    /// written straight after a section's lines, with no blank line between, joins that section,
    /// so a heading stays with the grid under it and a form's fields with the row among them. A
    /// container that starts a section, first or after a blank line, is a section of its own,
    /// and the lines after it start the next one; a one-line row aside, which begins a section
    /// the lines after it join.
    /// When `isComplete` is false the last line is ignored, since it may be half written.
    /// Each node's `source.key` is its path of `kind:ordinal` steps from the root, where a
    /// container's kind is `row`, `column`, `grid`, `card` or, for an implicit section, `group`.
    static func parse(_ text: String, isComplete: Bool) -> LayerNode {
        parse(text, isComplete: isComplete, tokens: .standard)
    }

    /// As `parse(_:isComplete:)`, with the spacings the design's tokens give: the screen root 24, sections, `column:`,
    /// rows and grids 12, and cards 8 each become `tokens.spacing(nearest:)`, and a card's padding is `tokens.card.padding`.
    /// `readsLookNumbers` is false for an outline a model wrote (generation and Build Screen): no model picks a number
    /// (spec §14), so a text size such as `28pt`, a radius, a border width and an opacity are passed over, and the
    /// kind keeps its own (`Look.withoutNumbers`). Its other looks apply, and so does a progress bar's `40%`, which is
    /// what the bar shows. A hand-written outline, a template and an import read every number.
    static func parse(_ text: String, isComplete: Bool, tokens: DesignTokens, readsLookNumbers: Bool = true) -> LayerNode {
        var builder = Builder(tokens: tokens, readsLookNumbers: readsLookNumbers)
        var lines = text.replacingOccurrences(of: ";", with: "\n").components(separatedBy: .newlines)
        if !isComplete, !lines.isEmpty { lines.removeLast() }
        for line in lines { builder.add(line) }
        return builder.finish()
    }

    // MARK: Building

    private struct Frame {
        var node: LayerNode
        /// The indent step its line was written at; the root is -1.
        var depth: Int
        /// At the top level: it belongs to the section being collected, as a one-line `row: a | b`
        /// does, and a container written straight after the section's lines.
        var joinsSection = false
        /// For a block: the lines written beneath it, which fill its slots when it closes (`fillSlots`).
        var blockLines: [String]? = nil
    }

    private struct Builder {
        let tokens: DesignTokens
        let readsLookNumbers: Bool
        var frames: [Frame]
        /// The run of top-level leaves being collected, not yet in the root.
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

            // Beneath a block, every line is one of its own: a leaf fills a slot when the block closes, and a
            // container's lines are read as the leaves they hold (a one-line row's items each), the container itself
            // passed over.
            if frames[frames.count - 1].blockLines != nil {
                if let opener = Outline.container(from: line, tokens: tokens) {
                    frames[frames.count - 1].blockLines? += opener.inlineItems ?? []
                } else if Outline.blockOpener(from: line) == nil {
                    frames[frames.count - 1].blockLines?.append(line)
                }
                return
            }

            // A block's name is read before a kind's (spec §7): `profile header:` opens a block, `header:` is a title.
            if let (block, values) = Outline.blockOpener(from: line) {
                guard frames.count <= Outline.maxNesting else { return }
                // A block that stands on the screen is a section of its own, the screen's own child.
                let joinsSection = frames.count == 1 && section != nil && !block.standsOnTheScreen
                frames.append(Frame(node: LayerNode.block(block, setting: values, tokens: tokens), depth: steps,
                                    joinsSection: joinsSection, blockLines: []))
            } else if let opener = Outline.container(from: line, tokens: tokens) {
                guard frames.count <= Outline.maxNesting else { return }
                // Decided as it opens, so its key never changes as the lines after it come.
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

        /// Closes the innermost container into its parent.
        private mutating func pop() {
            var frame = frames.removeLast()
            guard !frame.node.children.isEmpty else { return }
            // A block's lines fill its slots; a line that fits none goes after it, in the same section.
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
            // Text in a row, column, grid or overlay takes its container's alignment, unless it was given its own
            // (spec §8; plan 3, call 3).
            root.alignTextWithContainers()
            return root
        }
    }

    // MARK: Lines

    /// A line's indent in steps of two spaces (a tab is one step), and the line without it.
    private static func indent(of raw: String) -> (steps: Int, line: String) {
        var width = 0
        for character in raw {
            if character == "\t" { width += 2 } else if character == " " { width += 1 } else { break }
        }
        return (width / 2, raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// A container opener, with the items an inline row carries.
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
        // The other spellings of a row, which Shortcuts written before the outline use: `row - …` and `side by side: …`.
        let rowPrefix = ["row:", "row -", "side by side:"].first { lower.hasPrefix($0) }
        if let rowPrefix {
            let rest = String(line.dropFirst(rowPrefix.count)).trimmingCharacters(in: .whitespaces)
            let items = rest.isEmpty ? nil : rest.split(separator: "|").map(String.init)
            return (makeRow(tokens), items)
        }
        return nil
    }

    /// A line's look words in brackets at its end, and the line before them.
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

    /// A leaf line's kind, words and look words: `kind: words [look, …]`; a line with no known kind is text. Nil for a
    /// line with nothing in it.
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

    /// The look a line's look words ask for: the outline doesn't pin (plan 3, call 15), and without `readsLookNumbers`
    /// its numbers are passed over.
    private static func asked(_ look: [String], readsLookNumbers: Bool) -> Look {
        var asked = LookWords.look(from: look)
        asked.pinned = nil
        return readsLookNumbers ? asked : asked.withoutNumbers
    }

    /// Gives `node` the look its line's look words ask for (`asked`). A fill that is its kind's own colour is none of
    /// its own: the canvas picture tells every fill, its kind's too (`CanvasPicture.look(of:)`), and what it tells
    /// reads back as it was.
    private static func apply(_ look: [String], to node: inout LayerNode, readsLookNumbers: Bool) {
        var asked = asked(look, readsLookNumbers: readsLookNumbers)
        if asked.tint == node.kind.spec.tint { asked.tint = nil }
        asked.apply(to: &node)
    }

    /// A block opener: a line whose words before its `:` or `[` are a block's written name, with its properties from
    /// its look words, in brackets or after the colon: `image gallery [3 columns, 6]`, `profile header:`,
    /// `stat row: 4`. Nil for any other line.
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

    /// Fills `block`'s slots with `lines`, each the next unfilled leaf of its kind in reading order, a title, body or
    /// text line taking any of the three when none of its own kind is left: its words, when it has some, and its look.
    /// Words not given keep the block's placeholders. Returns, as leaves, the lines that fit no slot.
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

    /// Changes the node at `path` below `node`.
    private static func edit(_ path: [Int], in node: inout LayerNode, _ change: (inout LayerNode) -> Void) {
        guard let first = path.first, node.children.indices.contains(first) else { return change(&node) }
        if path.count == 1 { change(&node.children[first]) } else { edit(Array(path.dropFirst()), in: &node.children[first], change) }
    }

    /// A leaf from `kind: words [look, …]`; a line with no known kind is text. Without `readsLookNumbers` a look's
    /// numbers are passed over.
    private static func leaf(_ written: String, readsLookNumbers: Bool) -> LayerNode? {
        guard let (kind, text, look) = parts(of: written) else { return nil }

        var node = LayerNode(kind: kind)
        node.source = LayerNode.Source(origin: .generated, key: nil)
        (node.width, node.height) = NaturalSize.defaultSizing(for: kind)
        // The words fill the kind's words property, by its rule: its text, a symbol's name, a list's words. A kind with
        // none keeps them as text. Without words, or words that leave a list empty, that property starts as its
        // placeholder, and a list reads as its default; a kind whose words key isn't its own has none.
        let key = kind.spec.wordsKey
        if kind.spec.hasWords {
            if text.isEmpty || !node.setWords(text), let placeholder = kind.spec.property(key)?.placeholder {
                node.content[key] = placeholder
            }
        } else if !text.isEmpty {
            node.content[key] = .text(text)
        }
        // The outline doesn't pin (plan 3, call 15): the tab bar and the bottom action bar pin themselves.
        apply(look, to: &node, readsLookNumbers: readsLookNumbers)
        return node
    }

    // MARK: Containers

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

    private static func makeRow(_ tokens: DesignTokens) -> LayerNode {
        container(kind: .group, layout: .stack(LayerNode.Stack(axis: .horizontal, spacing: tokens.spacing(nearest: 12), alignment: .center)))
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

    // MARK: Keys and the primary action

    /// What a node is called in a key.
    private static func keyName(_ node: LayerNode) -> String {
        // A block keeps its mark as its step, so that its key still names it (`Catalogue.block(markedBy:)`).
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

    /// Plan 1's one-primary-action rule, on any tree.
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

    /// Keeps one filled button: a bottom action bar's (spec §10), else the only explicitly filled one, else the
    /// first. The others become bordered, or plain inside a row. When every button was bordered the last one outside a
    /// row becomes filled. Plain buttons stay plain.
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
                    case .filled?: filled.append(childPath); explicit.append(childPath)
                    case .bordered?: if !inRow { bordered.append(childPath) }
                    case .plain?: break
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
