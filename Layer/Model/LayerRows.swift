import Foundation

struct LayerLine: Equatable, Identifiable, Sendable {
    var id: UUID
    var ref: NodeRef
    var name: String
    var symbol: String
    var depth: Int
    var isContainer: Bool
    var isOpen: Bool
    var isLocked: Bool
    var isHidden: Bool
    var isLockedByAncestor: Bool
    var isDimmed: Bool
    var list: NodeParent
    var isLayoutOrder: Bool
}

enum LayerRows {
    static func lines(on host: TreeIndex.Host, in content: TreeContent, index: TreeIndex, open: Set<UUID>) -> [LayerLine] {
        var lines: [LayerLine] = []
        var seen: Set<UUID> = []
        func add(_ list: NodeParent, _ children: [LayerNode], layout: LayerNode.Layout, depth: Int) {
            for line in Self.lines(of: children, in: list, layout: layout, depth: depth, index: index, open: open)
            where seen.insert(line.id).inserted {
                lines.append(line)
                guard line.isOpen, let node = index.node(line.id, in: content) else { continue }
                add(.node(line.id), node.children, layout: node.resolvedLayout, depth: depth + 1)
            }
        }
        switch host {
        case .screen(let id):
            guard let root = content.screens.first(where: { $0.id == id })?.root else { return [] }
            add(.screen(id), root.children, layout: root.resolvedLayout, depth: 0)
        case .canvas:
            add(.canvas, content.canvas, layout: .free, depth: 0)
        }
        return lines
    }

    static func lines(in list: NodeParent, content: TreeContent, index: TreeIndex) -> [LayerLine] {
        let held: (children: [LayerNode], layout: LayerNode.Layout)? = switch list {
        case .screen(let id): content.screens.first { $0.id == id }.map { ($0.root.children, $0.root.resolvedLayout) }
        case .canvas: (content.canvas, .free)
        case .node(let id): index.node(id, in: content).map { ($0.children, $0.resolvedLayout) }
        }
        guard let held else { return [] }
        return lines(of: held.children, in: list, layout: held.layout, depth: 0, index: index, open: [])
    }

    private static func lines(
        of children: [LayerNode], in list: NodeParent, layout: LayerNode.Layout, depth: Int, index: TreeIndex, open: Set<UUID>
    ) -> [LayerLine] {
        let isLayoutOrder = Self.isLayoutOrder(layout)
        let shown = children.filter { $0.kind != .drawing }
        return (isLayoutOrder ? shown : shown.reversed()).compactMap { node in
            line(for: node, in: list, isLayoutOrder: isLayoutOrder, depth: depth, index: index, open: open)
        }
    }

    static func line(
        for node: LayerNode, in list: NodeParent, isLayoutOrder: Bool = false, depth: Int = 0, index: TreeIndex, open: Set<UUID> = []
    ) -> LayerLine? {
        guard let entry = index[node.id] else { return nil }
        return LayerLine(
            id: node.id, ref: NodeRef(host: entry.host, node: node.id),
            name: node.displayName, symbol: symbol(for: node), depth: depth,
            isContainer: node.isContainer, isOpen: node.isContainer && open.contains(node.id),
            isLocked: node.isLocked, isHidden: node.isHidden,
            isLockedByAncestor: entry.isLockedWithAncestors && !node.isLocked, isDimmed: entry.isHiddenWithAncestors,
            list: list, isLayoutOrder: isLayoutOrder
        )
    }

    static func isLayoutOrder(_ layout: LayerNode.Layout) -> Bool {
        switch layout {
        case .stack, .grid: true
        case .free, .overlay: false
        }
    }

    static func symbol(for node: LayerNode) -> String {
        switch node.kind {
        case .card:
            return ElementKind.card.symbol
        case .group:
            switch node.resolvedLayout {
            case .free: return "rectangle.3.group"
            case .stack(let stack): return stack.axis == .horizontal ? "rectangle.split.3x1" : "rectangle.split.1x2"
            case .grid: return "square.grid.2x2"
            case .overlay: return "square.stack"
            }
        default:
            return node.content.symbol.map(SystemSymbol.resolve) ?? node.kind.symbol
        }
    }

    static func drawings(in content: TreeContent) -> [UUID] {
        content.canvas.filter { $0.kind == .drawing }.reversed().map(\.id)
    }

    static func before(_ row: UUID?, in list: [LayerLine], layoutOrder: Bool) -> UUID? {
        guard layoutOrder else { return row }
        guard let row, let place = list.firstIndex(where: { $0.id == row }), place > 0 else { return nil }
        return list[place - 1].id
    }

    @MainActor @discardableResult
    static func drop(_ ids: [UUID], in list: NodeParent, above row: UUID?, layoutOrder: Bool, store: DesignStore) -> Bool {
        let all = lines(in: list, content: store.tree, index: store.index)
        let moving = Set(ids)
        var row = row
        if let dragged = row, moving.contains(dragged) {
            row = all.drop { $0.id != dragged }.dropFirst().first { !moving.contains($0.id) }?.id
        }
        var moved = false
        store.asOneStep {
            if layoutOrder, row == nil {
                for id in ids { moved = store.moveLayerToTop(id, of: list) || moved }
                return
            }
            let before = before(row, in: all.filter { !moving.contains($0.id) }, layoutOrder: layoutOrder)
            for id in layoutOrder ? ids.reversed() : ids { moved = store.moveLayer(id, to: list, before: before) || moved }
        }
        return moved
    }
}
