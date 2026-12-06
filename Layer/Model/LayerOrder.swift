import Foundation

extension DesignStore {
    func arrange(_ selection: CanvasSelection, _ arrangement: Arrangement) {
        let orders = arranged(selection, arrangement)
        guard !orders.isEmpty else { return }
        reorder(orders)
    }

    func canArrange(_ selection: CanvasSelection, _ arrangement: Arrangement) -> Bool {
        !arranged(selection, arrangement).isEmpty
    }

    private func arranged(_ selection: CanvasSelection, _ arrangement: Arrangement) -> [NodeParent: [UUID]] {
        var moving: [NodeParent: Set<UUID>] = [:]
        for case .element(let ref) in selection.things {
            guard let placed = placed(ref), placed.node.kind != .drawing, !placed.isLocked,
                  let parent = parent(of: ref.node), !isOrderedByItsLayout(parent) else { continue }
            moving[parent, default: []].insert(ref.node)
        }
        var orders: [NodeParent: [UUID]] = [:]
        for (parent, moved) in moving {
            guard let siblings = children(of: parent)?.compactMap({ $0.kind == .drawing ? nil : $0.id }) else { continue }
            let order = Self.order(moving: moved, among: siblings, arrangement)
            if order != siblings { orders[parent] = order }
        }
        return orders
    }

    private func isOrderedByItsLayout(_ parent: NodeParent) -> Bool {
        let layout: LayerNode.Layout?
        switch parent {
        case .canvas: return false
        case .screen(let id): layout = tree.screens.first { $0.id == id }?.root.resolvedLayout
        case .node(let id): layout = node(id)?.resolvedLayout
        }
        switch layout {
        case .stack?, .grid?: return true
        case .free?, .overlay?, nil: return false
        }
    }

    private static func order(moving moved: Set<UUID>, among siblings: [UUID], _ arrangement: Arrangement) -> [UUID] {
        let block = siblings.filter(moved.contains)
        guard let backmost = siblings.firstIndex(where: moved.contains),
              let frontmost = siblings.lastIndex(where: moved.contains) else { return siblings }
        var rest = siblings.filter { !moved.contains($0) }
        let place: Int
        switch arrangement {
        case .front:
            place = rest.count
        case .back:
            place = 0
        case .forward:
            place = siblings[(frontmost + 1)...].first.flatMap(rest.firstIndex(of:)).map { $0 + 1 } ?? rest.count
        case .backward:
            place = siblings[..<backmost].last.flatMap(rest.firstIndex(of:)) ?? 0
        }
        rest.insert(contentsOf: block, at: place)
        return rest
    }
}

typealias LayerList = NodeParent

extension NodeParent {
    static func host(_ host: NodeRef.Host) -> NodeParent {
        switch host {
        case .screen(let id): .screen(id)
        case .canvas: .canvas
        }
    }

    static func group(_ id: UUID) -> NodeParent {
        .node(id)
    }
}

extension DesignStore {
    @discardableResult
    func moveLayer(_ id: UUID, to list: LayerList, before: UUID?) -> Bool {
        moveLayer(id, to: list, landing: before.map(Landing.above) ?? .bottom)
    }

    @discardableResult
    func moveLayerToTop(_ id: UUID, of list: LayerList) -> Bool {
        moveLayer(id, to: list, landing: .top)
    }

    private enum Landing {
        case above(UUID)
        case top
        case bottom
    }

    private func moveLayer(_ id: UUID, to list: NodeParent, landing: Landing) -> Bool {
        guard let thing = placed(id), thing.node.kind != .drawing, !thing.isLocked,
              let from = parent(of: id), let host = index[id]?.host, host == self.host(of: list),
              let held = children(of: list) else { return false }
        if case .node(let groupID) = list {
            guard groupID != id, !index.ancestors(of: groupID).contains(id),
                  let group = placed(groupID), group.node.isContainer, !group.isLocked else { return false }
        }
        let siblings = held.compactMap { $0.kind == .drawing ? nil : $0.id }
        var order = siblings.filter { $0 != id }
        switch landing {
        case .above(let row):
            guard row != id, let place = order.firstIndex(of: row) else { return false }
            order.insert(id, at: place + 1)
        case .top:
            order.append(id)
        case .bottom:
            order.insert(id, at: 0)
        }
        guard list != from else {
            reorder([list: order])
            return true
        }
        var moved = false
        asOneStep {
            moved = move(id, to: list)
            guard moved, let now = children(of: list)?.compactMap({ $0.kind == .drawing ? nil : $0.id }),
                  now.count == siblings.count + 1, now.last == id else { return }
            let place = Dictionary(siblings.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            reorder([list: order.compactMap { $0 == id ? id : place[$0].map { now[$0] } }])
        }
        return moved
    }
}
