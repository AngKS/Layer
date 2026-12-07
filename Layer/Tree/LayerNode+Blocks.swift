import CoreGraphics
import Foundation

extension LayerNode {
    var block: BlockSpec? {
        guard isContainer, let source, source.origin == .template, let key = source.key,
              key.contains(BlockSpec.markPrefix) else { return nil }
        return Catalogue.block(markedBy: key)
    }

    static func block(_ block: BlockSpec, setting values: [PropertyKey: PropertyValue] = [:],
                      tokens: DesignTokens = .standard) -> LayerNode {
        var held = Content()
        for property in block.properties {
            if let value = values[property.spec.key] { held.set(property.spec.key, to: value, among: block.propertySpecs) }
        }
        return block.template(held, tokens)
    }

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

    var blockHolderPlace: [Int]? {
        guard let block else { return nil }
        guard let kind = block.repeats.holder else { return [] }
        return children.firstIndex { $0.kind == kind && $0.isContainer }.map { [$0] }
    }

    var blockHolder: LayerNode? {
        guard let place = blockHolderPlace else { return nil }
        return place.first.map { children[$0] } ?? self
    }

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
            if kids.count != wanted.count, case .number = values[key] ?? block.property(key)?.spec.defaultValue {
                values.set(key, to: .number(Double(kids.count)), among: block.propertySpecs)
                after = block.template(values, tokens)
            }
        }
        if let first = place.first {
            children[first].children = kids.flatMap(\.self) + rest
        } else {
            children = kids.flatMap(\.self) + rest
        }
        content = values
        followColumns(from: before.layout, to: after.layout)
        return true
    }

    private mutating func followColumns(from was: Layout?, to made: Layout?) {
        guard case .grid(let old)? = was, case .grid(let new)? = made, old.columns != new.columns,
              case .grid(var own) = resolvedLayout, own.columns != new.columns else { return }
        own.columns = new.columns
        layout = .grid(own)
    }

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

    static func slots(wordedBy values: [PropertyKey: PropertyValue], in block: BlockSpec,
                      tokens: DesignTokens = .standard) -> Set<[Int]> {
        var worded = Set<[Int]>()
        for property in block.propertySpecs where values[property.key] != nil && [.text, .symbol].contains(property.type) {
            var marked = values
            let mark = PropertyValue.text(UUID().uuidString)
            marked[property.key] = mark
            for slot in Self.block(block, setting: marked, tokens: tokens).slots
            where slot.leaf.content[slot.leaf.kind.spec.wordsKey] == mark {
                worded.insert(slot.path)
            }
        }
        return worded
    }

    private var slots: [(path: [Int], leaf: LayerNode)] {
        var slots: [(path: [Int], leaf: LayerNode)] = []
        func collect(_ node: LayerNode, _ path: [Int]) {
            for (index, child) in node.children.enumerated() {
                if child.isContainer { collect(child, path + [index]) } else { slots.append((path + [index], child)) }
            }
        }
        collect(self, [])
        return slots
    }

    mutating func fillSlots<Filler>(with fillers: [Filler], startingFilled taken: Set<[Int]> = [],
                                    kinds: (Filler) -> Set<ElementKind>,
                                    fill: (inout LayerNode, Filler) -> Void) -> [Filler] {
        let slots = self.slots.map { (path: $0.path, kind: $0.leaf.kind) }
        let words: Set<ElementKind> = [.title, .body, .text]
        var filled = Set(slots.indices.filter { taken.contains(slots[$0].path) })
        var rest: [Filler] = []
        for filler in fillers {
            let wanted = kinds(filler)
            guard let slot = slots.indices.first(where: { !filled.contains($0) && wanted.contains(slots[$0].kind) })
                ?? (wanted.isDisjoint(with: words) ? nil : slots.indices.first { !filled.contains($0) && words.contains(slots[$0].kind) })
            else {
                rest.append(filler)
                continue
            }
            filled.insert(slot)
            Self.edit(slots[slot].path, in: &self) { fill(&$0, filler) }
        }
        return rest
    }

    private static func edit(_ path: [Int], in node: inout LayerNode, _ change: (inout LayerNode) -> Void) {
        guard let first = path.first, node.children.indices.contains(first) else {
            change(&node)
            return
        }
        if path.count == 1 { change(&node.children[first]) } else { edit(Array(path.dropFirst()), in: &node.children[first], change) }
    }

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

    private var firstWordsLeaf: Bool {
        isContainer ? children.contains(where: \.firstWordsLeaf) : [.title, .body, .text, .button].contains(kind)
    }

    mutating func keepBlockSizes(tokens: DesignTokens = .standard) {
        if let block { keepFixedSizes(of: block.template(content, tokens)) }
        for index in children.indices { children[index].keepBlockSizes(tokens: tokens) }
    }

    private mutating func keepFixedSizes(of made: LayerNode) {
        guard kind == made.kind else { return }
        if width.mode == .fixed, made.width.mode == .fixed { frame.size.width = made.frame.width }
        if height.mode == .fixed, made.height.mode == .fixed { frame.size.height = made.frame.height }
        for (index, child) in zip(children.indices, made.children) { children[index].keepFixedSizes(of: child) }
    }

    mutating func keepBlockValues() {
        guard let kept = keptBlockValues, let block else { return }
        let was = content
        content = kept
        if !block.properties.contains(where: { $0.reads == .gridColumns }) {
            followColumns(from: block.template(was, .standard).layout, to: block.template(kept, .standard).layout)
        }
    }

    private var keptBlockValues: Content? {
        guard let block else { return nil }
        var content = content, changed = false
        for property in block.properties {
            let read: Int
            switch property.reads {
            case .gridColumns:
                guard case .grid(let grid) = resolvedLayout else { continue }
                read = grid.columns
            case .childCount:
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

    mutating func keepBlockValuesInside() {
        guard isContainer else { return }
        keepBlockValues()
        for index in children.indices where children[index].needsBlockValuesKept {
            children[index].keepBlockValuesInside()
        }
    }

    var needsBlockValuesKept: Bool {
        isContainer && (keptBlockValues != nil || children.contains(where: \.needsBlockValuesKept))
    }

    func isUntouched(asMade made: LayerNode) -> Bool {
        guard kind == made.kind, content == made.content, style == made.style, name == made.name,
              width == made.width, height == made.height, layout == made.layout, padding == made.padding,
              rotation == made.rotation, isHidden == made.isHidden, isLocked == made.isLocked,
              accessibility == made.accessibility, children.count == made.children.count else { return false }
        return zip(children, made.children).allSatisfy { $0.isUntouched(asMade: $1) }
    }

    private static func laysOutAlike(_ a: Layout?, _ b: Layout?) -> Bool {
        switch (a ?? .free, b ?? .free) {
        case (.free, .free), (.grid, .grid), (.overlay, .overlay): true
        case (.stack(let first), .stack(let second)): first.axis == second.axis
        default: false
        }
    }
}
