import CoreGraphics
import Foundation

// Blocks on the tree (spec §7): the container a block places, marked `source = .template` with key `block.<id>` and
// holding the block's properties among its content; and its live properties, which reshape what it holds without
// touching what a person has changed. Everything a block places stays an ordinary node.

extension LayerNode {
    /// The block this container was placed as: its mark (`Catalogue.block(markedBy:)`) on a group or card. Nil for
    /// anything else, and for a container whose mark names no block this build knows.
    var block: BlockSpec? {
        guard isContainer, let source, source.origin == .template, let key = source.key,
              key.contains(BlockSpec.markPrefix) else { return nil }
        return Catalogue.block(markedBy: key)
    }

    /// A new `block`, with `values` set over its defaults, each kept by its rule (a value it can't keep, or a key it
    /// doesn't have, is passed over), as its template makes it with `tokens`.
    static func block(_ block: BlockSpec, setting values: [PropertyKey: PropertyValue] = [:],
                      tokens: DesignTokens = .standard) -> LayerNode {
        var held = Content()
        for property in block.properties {
            if let value = values[property.spec.key] { held.set(property.spec.key, to: value, among: block.propertySpecs) }
        }
        return block.template(held, tokens)
    }

    /// The live properties a person can change here, in order: none when this is no block, or when what holds the block
    /// has been laid out another way than its template lays it (a grid made a column), where they no longer make sense.
    func liveBlockProperties(tokens: DesignTokens = .standard) -> [BlockProperty] {
        guard let block, Self.laysOutAlike(layout, block.template(content, tokens).layout) else { return [] }
        return block.liveProperties
    }

    /// Sets one of its block's live properties, kept by its rule, and reshapes what it holds to match, as its template
    /// makes it with `tokens`. Its own layout takes the template's where the template's changes with it. A child is added at the end for each one more, and
    /// for each one fewer an untouched one goes, the last first (`isUntouched(asMade:)`); one a person has changed is
    /// never taken. When too few are untouched, as many go as can, and the property holds the number reached.
    /// False, and nothing changes, when it isn't a block, the property isn't live here or the value can't be kept.
    @discardableResult
    mutating func setBlockProperty(_ key: PropertyKey, to value: PropertyValue, tokens: DesignTokens = .standard) -> Bool {
        guard let block, liveBlockProperties(tokens: tokens).contains(where: { $0.spec.key == key }) else { return false }
        let before = block.template(content, tokens)
        var values = content
        guard values.set(key, to: value, among: block.propertySpecs) else { return false }
        var after = block.template(values, tokens)
        guard values != content else { return true }

        var kids = children
        if kids.count < after.children.count {
            kids += after.children[kids.count...]
        } else if kids.count > after.children.count {
            var surplus = kids.count - after.children.count
            for index in kids.indices.reversed() where surplus > 0 {
                guard index < before.children.count, kids[index].isUntouched(asMade: before.children[index]) else { continue }
                kids.remove(at: index)
                surplus -= 1
            }
            // Fewer could go than were asked: the count is what is left, as far as its rule keeps it.
            if kids.count != after.children.count, case .number = values[key] ?? block.property(key)?.spec.defaultValue {
                values.set(key, to: .number(Double(kids.count)), among: block.propertySpecs)
                after = block.template(values, tokens)
            }
        }
        children = kids
        content = values
        // Its layout is the template's where the change is to it (a gallery's columns, a stat row's count), and
        // otherwise stays as a person may have set it.
        if after.layout != before.layout { layout = after.layout }
        return true
    }

    /// Puts `words` on the first leaf that shows words of its own (a title, a body, a text or a button), depth first:
    /// a profile header's name, a bottom action bar's button. Nothing changes when none does.
    mutating func fillFirstWords(_ words: String) {
        if !isContainer {
            content[kind.spec.wordsKey] = .text(words)
            return
        }
        for index in children.indices where children[index].firstWordsLeaf {
            children[index].fillFirstWords(words)
            return
        }
    }

    /// Whether this is, or holds, a title, body, text or button.
    private var firstWordsLeaf: Bool {
        isContainer ? children.contains(where: \.firstWordsLeaf) : [.title, .body, .text, .button].contains(kind)
    }

    /// Every block at or below this node given the fixed sizes its template gives its leaves, by place, where the leaf
    /// there is of the same kind and fixed on that axis: an A2UI file writes no frame for a child its parent lays out,
    /// so a profile header's 88 pt avatar would come back with none.
    mutating func keepBlockSizes(tokens: DesignTokens = .standard) {
        if let block { keepFixedSizes(of: block.template(content, tokens)) }
        for index in children.indices { children[index].keepBlockSizes(tokens: tokens) }
    }

    private mutating func keepFixedSizes(of made: LayerNode) {
        guard kind == made.kind else { return }
        if !isContainer {
            if width.mode == .fixed, made.width.mode == .fixed { frame.size.width = made.frame.width }
            if height.mode == .fixed, made.height.mode == .fixed { frame.size.height = made.frame.height }
        }
        for (index, child) in zip(children.indices, made.children) { children[index].keepFixedSizes(of: child) }
    }

    /// Its block's values that follow what it holds (`BlockProperty.reads`) set to what it holds now, each kept by its
    /// rule: a gallery's columns to its grid's, while it is a grid, and its images, like a stat row's stats, to how many
    /// it holds. So however it changed (the Layout section, voice, a delete or a duplicate), nothing tells an old number.
    mutating func keepBlockValues() {
        guard let block else { return }
        for property in block.properties {
            let read: Int
            switch property.reads {
            case .gridColumns?:
                guard case .grid(let grid) = resolvedLayout else { continue }
                read = grid.columns
            case .childCount?:
                read = children.count
            case nil:
                continue
            }
            let value = PropertyValue.number(Double(read))
            if property.spec.kept(value) != content.value(of: property.spec) {
                content.set(property.spec.key, to: value, among: block.propertySpecs)
            }
        }
    }

    /// `keepBlockValues` for every block at or below this node. Only a container can be one, and only a marked one is.
    mutating func keepBlockValuesInside() {
        guard isContainer else { return }
        if source?.origin == .template { keepBlockValues() }
        for index in children.indices where children[index].isContainer { children[index].keepBlockValuesInside() }
    }

    /// Whether this node is still as `made` was made: of its kind, holding and showing what it held and showing it the
    /// same way, sized, turned, named, shown and locked as it was, and what it holds likewise. Its id, frame, source and
    /// what a sketch said aren't looked at: they change as it is placed, keyed and laid out.
    func isUntouched(asMade made: LayerNode) -> Bool {
        guard kind == made.kind, content == made.content, style == made.style, name == made.name,
              width == made.width, height == made.height, layout == made.layout, padding == made.padding,
              rotation == made.rotation, isHidden == made.isHidden, isLocked == made.isLocked,
              accessibility == made.accessibility, children.count == made.children.count else { return false }
        return zip(children, made.children).allSatisfy { $0.isUntouched(asMade: $1) }
    }

    /// Whether two layouts are of one kind: both free, rows, columns, grids or overlays.
    private static func laysOutAlike(_ a: Layout?, _ b: Layout?) -> Bool {
        switch (a ?? .free, b ?? .free) {
        case (.free, .free), (.grid, .grid), (.overlay, .overlay): true
        case (.stack(let first), .stack(let second)): first.axis == second.axis
        default: false
        }
    }
}
