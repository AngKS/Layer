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
    /// has been laid out another way than its template lays it (a grid made a column), or no longer holds what its
    /// repeated things are in (a list section's card), where they no longer make sense. Nor is one that follows its
    /// grid's columns while they are more or fewer than it can say (a gallery's grid made 5 across), where it would show
    /// a number its grid doesn't have.
    func liveBlockProperties(tokens: DesignTokens = .standard) -> [BlockProperty] {
        guard let block, Self.laysOutAlike(layout, block.template(content, tokens).layout), blockHolderPlace != nil else {
            return []
        }
        return block.liveProperties.filter { property in
            guard property.reads == .gridColumns, case .grid(let grid) = resolvedLayout else { return true }
            let columns = PropertyValue.number(Double(grid.columns))
            return property.spec.kept(columns) == columns
        }
    }

    /// Where its block's repeated things are (`BlockSpec.repeats`): [] for itself, [i] for its first child of the
    /// holder's kind; nil when it isn't a block, or has no such child.
    var blockHolderPlace: [Int]? {
        guard let block else { return nil }
        guard let kind = block.repeats.holder else { return [] }
        return children.firstIndex { $0.kind == kind && $0.isContainer }.map { [$0] }
    }

    /// The container its block's repeated things are in: itself, or its card; nil when there is none.
    var blockHolder: LayerNode? {
        guard let place = blockHolderPlace else { return nil }
        return place.first.map { children[$0] } ?? self
    }

    /// Sets one of its block's live properties, kept by its rule, and reshapes what it holds to match, as its template
    /// makes it with `tokens`. Its grid takes the template's columns where they change with it. What changes
    /// is what holds its repeated things (`BlockSpec.repeats`): itself, or its card. Each repeated thing goes with what
    /// comes before it since the last (a row with its divider). One is added after the last for each one more, and for
    /// each one fewer an untouched one goes, the last first (`isUntouched(asMade:)`); one a person has changed is never
    /// taken, nor a list's first row, which has no divider to go with it. What is left after the last (a divider whose
    /// row was deleted) is no repeated thing: it isn't counted, and stays last. When too few are untouched, as many go
    /// as can, and the property holds the number reached. False, and nothing changes, when it isn't a block, the
    /// property isn't live here or the value can't be kept.
    @discardableResult
    mutating func setBlockProperty(_ key: PropertyKey, to value: PropertyValue, tokens: DesignTokens = .standard) -> Bool {
        guard let block, liveBlockProperties(tokens: tokens).contains(where: { $0.spec.key == key }),
              let place = blockHolderPlace else { return false }
        let before = block.template(content, tokens)
        var values = content
        guard values.set(key, to: value, among: block.propertySpecs) else { return false }
        var after = block.template(values, tokens)
        guard values != content else { return true }

        let item = block.repeats.item
        let made = Self.units(before.blockHolder?.children ?? [], item: item).units
        let wanted = Self.units(after.blockHolder?.children ?? [], item: item).units
        let held = Self.units(blockHolder?.children ?? [], item: item)
        var kids = held.units
        let rest = held.rest
        if kids.count < wanted.count {
            kids += wanted[kids.count...]
        } else if kids.count > wanted.count {
            var surplus = kids.count - wanted.count
            for index in kids.indices.reversed() where surplus > 0 {
                guard index < made.count, index > 0 || item == nil, kids[index].count == made[index].count,
                      zip(kids[index], made[index]).allSatisfy({ $0.isUntouched(asMade: $1) }) else { continue }
                kids.remove(at: index)
                surplus -= 1
            }
            // Fewer could go than were asked: the count is what is left, as far as its rule keeps it.
            if kids.count != wanted.count, case .number = values[key] ?? block.property(key)?.spec.defaultValue {
                values.set(key, to: .number(Double(kids.count)), among: block.propertySpecs)
                after = block.template(values, tokens)
            }
        }
        if let first = place.first {
            children[first].children = kids.flatMap { $0 } + rest
        } else {
            children = kids.flatMap { $0 } + rest
        }
        content = values
        followColumns(from: before.layout, to: after.layout)
        return true
    }

    /// Its grid's columns set to `made`'s where the template's change from `was` to `made` (a gallery's columns, a stat
    /// row's count), and only those: the rest of its layout, a gap or an alignment a person may have set, stays.
    private mutating func followColumns(from was: Layout?, to made: Layout?) {
        guard case .grid(let old)? = was, case .grid(let new)? = made, old.columns != new.columns,
              case .grid(var own) = resolvedLayout, own.columns != new.columns else { return }
        own.columns = new.columns
        layout = .grid(own)
    }

    /// `children` as a block's repeated things (`BlockRepeats.item`): each child by itself when `item` is nil; otherwise
    /// each `item` with what comes before it since the last, and apart from them, `rest`, what is left after the last,
    /// which holds no `item` and so is none: as many units as `keepBlockValues` counts.
    private static func units(_ children: [LayerNode], item: ElementKind?) -> (units: [[LayerNode]], rest: [LayerNode]) {
        guard let item else { return (children.map { [$0] }, []) }
        var units: [[LayerNode]] = []
        var unit: [LayerNode] = []
        for child in children {
            unit.append(child)
            if child.kind == item {
                units.append(unit)
                unit = []
            }
        }
        return (units, unit)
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
    /// A grid whose columns its template makes from its values, none following the grid itself, takes the template's
    /// columns as they change with them: a stat row's columns are its count.
    mutating func keepBlockValues() {
        guard let kept = keptBlockValues, let block else { return }
        let was = content
        content = kept
        if !block.properties.contains(where: { $0.reads == .gridColumns }) {
            // Only the columns are read from either: the tokens don't change them.
            followColumns(from: block.template(was, .standard).layout, to: block.template(kept, .standard).layout)
        }
    }

    /// Its content with its block's values kept to what it holds (`keepBlockValues`); nil when it is no block, or when
    /// they are already.
    private var keptBlockValues: Content? {
        guard let block else { return nil }
        var content = content, changed = false
        for property in block.properties {
            let read: Int
            switch property.reads {
            case .gridColumns?:
                guard case .grid(let grid) = resolvedLayout else { continue }
                read = grid.columns
            case .childCount?:
                guard let holder = blockHolder else { continue }
                read = block.repeats.item.map { item in holder.children.count { $0.kind == item } } ?? holder.children.count
            case nil:
                continue
            }
            let value = PropertyValue.number(Double(read))
            if property.spec.kept(value) != content.value(of: property.spec) {
                content.set(property.spec.key, to: value, among: block.propertySpecs)
                changed = true
            }
        }
        return changed ? content : nil
    }

    /// `keepBlockValues` for every block at or below this node. Only a container can be one, and only a marked one is.
    /// Only what changes is written: a container whose blocks' values are kept already, or which holds none, keeps its
    /// very list of children, as an unchanged one is known by (`isShared(with:)`).
    mutating func keepBlockValuesInside() {
        guard isContainer else { return }
        keepBlockValues()
        for index in children.indices where children[index].needsBlockValuesKept {
            children[index].keepBlockValuesInside()
        }
    }

    /// Whether `keepBlockValuesInside` changes anything at or below this node.
    var needsBlockValuesKept: Bool {
        isContainer && (keptBlockValues != nil || children.contains(where: \.needsBlockValuesKept))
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
