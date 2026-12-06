import CoreGraphics
import Foundation

enum NodeParent: Hashable, Sendable {
    case node(UUID)
    case screen(TreeScreen.ID)
    case canvas
}

enum TreeEdit {
    static func readingOrder(_ nodes: [LayerNode], for layout: LayerNode.Layout) -> [LayerNode] {
        switch layout {
        case .free, .overlay:
            return nodes
        case .stack(let stack):
            let horizontal = stack.axis == .horizontal
            return sorted(nodes) { horizontal ? ($0.frame.minX, $0.frame.minY) : ($0.frame.minY, $0.frame.minX) }
        case .grid:
            return readingRows(nodes).flatMap(\.self)
        }
    }

    static func readingRows(_ nodes: [LayerNode]) -> [[LayerNode]] {
        var remaining = Array(nodes.indices), rows: [[LayerNode]] = []
        while let top = remaining.min(by: { (nodes[$0].frame.minY, nodes[$0].frame.minX) < (nodes[$1].frame.minY, nodes[$1].frame.minX) }) {
            let extent = nodes[top].frame
            let row = remaining.filter { $0 == top || (nodes[$0].frame.midY >= extent.minY && nodes[$0].frame.midY <= extent.maxY) }
            rows.append(sorted(row.map { nodes[$0] }) { ($0.frame.minX, $0.frame.minY) })
            remaining.removeAll { row.contains($0) }
        }
        return rows
    }

    static func reordered(_ children: [LayerNode], to order: [UUID]) -> [LayerNode] {
        var byID: [UUID: LayerNode] = [:]
        for child in children where child.kind != .drawing {
            guard byID.updateValue(child, forKey: child.id) == nil else { return children }
        }
        guard order.count == byID.count, Set(order).count == order.count, order.allSatisfy({ byID[$0] != nil })
        else { return children }
        var next = order.makeIterator()
        return children.map { child in
            child.kind == .drawing ? child : next.next().flatMap { byID[$0] } ?? child
        }
    }

    static func copyWithNewIDs(_ node: LayerNode) -> LayerNode {
        var copy = node
        copy.id = UUID()
        copy.children = node.children.map(copyWithNewIDs)
        return copy
    }

    static func renewIDs(below node: inout LayerNode, isTaken: (UUID) -> Bool) {
        var had: Set<UUID> = [node.id]
        renewIDs(below: &node, had: &had, isTaken: isTaken)
    }

    private static func renewIDs(below node: inout LayerNode, had: inout Set<UUID>, isTaken: (UUID) -> Bool) {
        for index in node.children.indices {
            if isTaken(node.children[index].id) || had.contains(node.children[index].id) { node.children[index].id = UUID() }
            had.insert(node.children[index].id)
            renewIDs(below: &node.children[index], had: &had, isTaken: isTaken)
        }
    }

    private static func sorted(_ nodes: [LayerNode], by key: (LayerNode) -> (CGFloat, CGFloat)) -> [LayerNode] {
        nodes.enumerated()
            .map { (key: key($0.element), place: $0.offset, node: $0.element) }
            .sorted { ($0.key.0, $0.key.1, $0.place) < ($1.key.0, $1.key.1, $1.place) }
            .map(\.node)
    }

    static func levels(below node: LayerNode) -> Int {
        node.children.reduce(0) { max($0, 1 + levels(below: $1)) }
    }

    static func count(of node: LayerNode) -> Int {
        node.children.reduce(1) { $0 + count(of: $1) }
    }

    static func holds(_ node: LayerNode, where isFound: (LayerNode) -> Bool) -> Bool {
        isFound(node) || node.children.contains { holds($0, where: isFound) }
    }

    static func ids(in node: LayerNode) -> [UUID] {
        var ids: [UUID] = []
        func visit(_ node: LayerNode) {
            ids.append(node.id)
            node.children.forEach(visit)
        }
        visit(node)
        return ids
    }

    static func shapesBox(of nodes: [LayerNode]) -> CGRect? {
        nodes.map { node -> CGRect in
            let degrees = node.rotation.flatMap { $0.isFinite ? $0 : nil } ?? 0
            return Rotation.normalized(degrees) == 0 ? node.frame : TurnedRect(rect: node.frame, degrees: degrees).bounds
        }.reduce(nil) { $0?.union($1) ?? $1 }
    }

    static func give(_ children: [LayerNode], to node: inout LayerNode) {
        if !node.unreadChildren.isEmpty {
            let staying = Set(children.map(\.id))
            TreeRules.keepUnreadPlaces(in: &node, removing: node.children.indices.filter { !staying.contains(node.children[$0].id) })
        }
        node.children = children
    }

    static func path(_ path: [Int], afterRemoving removed: [Int]) -> [Int] {
        let level = removed.count - 1
        guard level >= 0, path.count > level, path[..<level].elementsEqual(removed[..<level]),
              path[level] > removed[level] else { return path }
        var moved = path
        moved[level] -= 1
        return moved
    }
}

extension TreeContent {
    func children(on host: TreeIndex.Host, at path: [Int]) -> [LayerNode]? {
        if host == .canvas, path.isEmpty { return canvas }
        return node(on: host, at: path)?.children
    }

    func node(on host: TreeIndex.Host, at path: [Int]) -> LayerNode? {
        var current: LayerNode
        var rest = path[...]
        switch host {
        case .screen(let id):
            guard let screen = screens.first(where: { $0.id == id }) else { return nil }
            current = screen.root
        case .canvas:
            guard let first = rest.popFirst(), canvas.indices.contains(first) else { return nil }
            current = canvas[first]
        }
        for index in rest {
            guard current.children.indices.contains(index) else { return nil }
            current = current.children[index]
        }
        return current
    }

    mutating func changeNode(on host: TreeIndex.Host, at path: [Int], _ body: (inout LayerNode) -> Void) {
        switch host {
        case .screen(let id):
            guard let screen = screens.firstIndex(where: { $0.id == id }) else { return }
            screens[screen].root.changeNode(at: path[...], body)
        case .canvas:
            guard let first = path.first, canvas.indices.contains(first) else { return }
            canvas[first].changeNode(at: path.dropFirst(), body)
        }
    }

    mutating func changeChildren(on host: TreeIndex.Host, at path: [Int], _ body: (inout [LayerNode]) -> Void) {
        if host == .canvas, path.isEmpty {
            guard !unreadCanvas.isEmpty else { body(&canvas)
return }
            let before = canvas
            body(&canvas)
            let staying = Set(canvas.map(\.id))
            TreeRules.keepUnreadPlaces(&unreadCanvas, among: before.count,
                                       removing: before.indices.filter { !staying.contains(before[$0].id) })
            return
        }
        changeNode(on: host, at: path) { node in
            var children = node.children
            body(&children)
            TreeEdit.give(children, to: &node)
        }
    }
}

private extension LayerNode {
    mutating func changeNode(at path: ArraySlice<Int>, _ body: (inout LayerNode) -> Void) {
        guard let first = path.first else { body(&self)
return }
        guard children.indices.contains(first) else { return }
        children[first].changeNode(at: path.dropFirst(), body)
    }
}
