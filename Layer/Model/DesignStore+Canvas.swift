import CoreGraphics
import Foundation

struct PlacedNode: Equatable {
    var ref: NodeRef
    var node: LayerNode
    var frame: CGRect
    var degrees: Double
    var placement: Placement
    var parentLayout: LayerNode.Layout
    var isLocked: Bool
    var isHidden: Bool

    var isLaidOut: Bool { parentLayout != .free }

    var canvasShape: TurnedRect {
        TurnedRect(rect: placement.canvasRect(for: frame), degrees: degrees)
    }

    var isPickedByItsFrame: Bool { node.kind != .drawing || isLocked }
}

extension DesignStore {
    func treeScreen(_ id: TreeScreen.ID) -> TreeScreen? {
        tree.screens.first { $0.id == id }
    }

    func ref(of id: UUID) -> NodeRef? {
        guard let entry = index[id], !entry.path.isEmpty else { return nil }
        return NodeRef(host: entry.host, node: id)
    }

    func placed(_ id: UUID) -> PlacedNode? {
        let memo = index, tree = tree
        guard let ref = ref(of: id), let entry = memo[id], let posed = memo.posed(id, in: tree),
              let placement = memo.placement(of: id, in: tree) else { return nil }
        return PlacedNode(ref: ref, node: posed.node, frame: posed.frame, degrees: Rotation.kept(posed.degrees) ?? 0,
                          placement: placement, parentLayout: posed.parent?.resolvedLayout ?? .free,
                          isLocked: entry.isLockedWithAncestors, isHidden: entry.isHiddenWithAncestors)
    }

    func placed(_ ref: NodeRef) -> PlacedNode? {
        placed(ref.node).flatMap { $0.ref == ref ? $0 : nil }
    }

    func treeScreen(at point: CGPoint) -> TreeScreen? {
        let tree = tree
        return tree.screens.last { $0.canvasFrame(on: tree.device(of: $0)).contains(point) }
    }

    func leafBounds(on host: NodeRef.Host, besides id: UUID, in placement: Placement) -> [CGRect] {
        let memo = index, tree = tree
        let nodes: [LayerNode]
        switch host {
        case .screen(let screenID):
            nodes = tree.screens.first { $0.id == screenID }?.root.children ?? []
        case .canvas:
            nodes = tree.canvas
        }
        var bounds: [CGRect] = []
        func visit(_ node: LayerNode) {
            guard !node.isHidden, node.id != id else { return }
            guard node.isContainer else {
                guard let shape = memo[node.id]?.hostShape.bounds else { return }
                bounds.append(host == .canvas ? placement.localRect(for: shape) : shape)
                return
            }
            node.children.forEach(visit)
        }
        nodes.forEach(visit)
        return bounds
    }

    func place(_ id: UUID, at ownFrame: CGRect) {
        guard let placing = placing(id, at: ownFrame) else { return }
        changeTree(writing: 1) { Self.write([placing], to: &$0) }
    }

    func placing(_ id: UUID, at ownFrame: CGRect) -> Placing? {
        let memo = index, tree = tree
        guard let entry = memo[id], !entry.path.isEmpty, let posed = memo.posed(id, in: tree),
              [ownFrame.minX, ownFrame.minY, ownFrame.width, ownFrame.height].allSatisfy(\.isFinite),
              ownFrame.width >= 0, ownFrame.height >= 0 else { return nil }
        let node = posed.node
        var frame = ownFrame
        let isMoved = frame.origin != posed.frame.origin
        if isMoved, node.kind != .drawing { frame.origin = CGPoint(x: frame.minX.rounded(), y: frame.minY.rounded()) }
        var placed = node

        guard let parent = posed.parent, parent.resolvedLayout != .free else {
            placed.frame = posed.parentSpace.local(of: frame)
            if node.isContainer, node.resolvedLayout != .free { Self.fix(&placed, from: node.frame.size, to: frame.size) }
            return placed == node ? nil : Placing(host: entry.host, path: entry.path, node: placed)
        }

        let hostRootIsFree: Bool = switch entry.host {
        case .screen(let screenID): tree.screens.first { $0.id == screenID }?.root.resolvedLayout ?? .free == .free
        case .canvas: true
        }
        guard isMoved, hostRootIsFree else {
            Self.fix(&placed, from: node.frame.size, to: frame.size)
            placed.frame.size = frame.size
            return placed == node ? nil : Placing(host: entry.host, path: entry.path, node: placed)
        }

        var scale = node.scale
        if entry.host == .canvas, let top = entry.path.first, tree.canvas.indices.contains(top) { scale = tree.canvas[top].scale }
        return Placing(host: entry.host, path: entry.path, node: Self.takenOut(node, at: frame, degrees: posed.degrees, scale: scale),
                       takenOutTo: entry.host)
    }

    @discardableResult
    func takeOut(_ id: UUID, to host: TreeIndex.Host, centredAt centre: CGPoint) -> Bool {
        let memo = index, tree = tree
        guard let entry = memo[id], !entry.path.isEmpty, let posed = memo.posed(id, in: tree),
              centre.x.isFinite, centre.y.isFinite else { return false }
        let node = posed.node
        let drawnAt: CGFloat? = switch entry.host {
        case .screen(let screenID): tree.screens.first { $0.id == screenID }?.scale
        case .canvas: entry.path.first.flatMap { tree.canvas.indices.contains($0) ? tree.canvas[$0].scale : nil }
        }
        let placement: Placement
        switch host {
        case .screen(let screenID):
            guard let screen = tree.screens.first(where: { $0.id == screenID }),
                  !TreeEdit.holds(node, where: { !$0.kind.belongsOnScreens }) else { return false }
            placement = screen.placement
        case .canvas:
            placement = Placement(origin: .zero, scale: drawnAt.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1)
        }
        let local = placement.localPoint(for: centre), size = node.frame.size
        let frame = CGRect(x: (local.x - size.width / 2).rounded(), y: (local.y - size.height / 2).rounded(),
                           width: size.width, height: size.height)
        let placing = Placing(host: entry.host, path: entry.path,
                              node: Self.takenOut(node, at: frame, degrees: posed.degrees, scale: host == .canvas ? drawnAt : nil),
                              takenOutTo: host)
        changeTree(writing: 1) { Self.write([placing], to: &$0) }
        return true
    }

    func updateTreeScreen(_ id: TreeScreen.ID, _ body: (inout TreeScreen) -> Void) {
        guard var screen = treeScreen(id) else { return }
        let before = screen
        body(&screen)
        screen.id = before.id
        screen.root.id = before.root.id
        screen.root.children = before.root.children
        screen.root.unreadChildren = before.root.unreadChildren
        guard screen != before else { return }
        let changed = screen
        apply { content in
            guard let index = content.screens.firstIndex(where: { $0.id == id }) else { return }
            content.screens[index] = changed
        }
    }

    struct Placing {
        var host: TreeIndex.Host
        var path: [Int]
        var node: LayerNode
        var takenOutTo: TreeIndex.Host?
    }

    private static func takenOut(_ node: LayerNode, at frame: CGRect, degrees: Double, scale: CGFloat?) -> LayerNode {
        var taken = node
        taken.frame = frame
        taken.rotation = Rotation.kept(degrees)
        taken.width.mode = .fixed
        taken.height.mode = .fixed
        taken.scale = scale
        return taken
    }

    static func write(_ placings: [Placing], to tree: inout TreeContent) {
        for placing in placings where placing.takenOutTo == nil {
            let node = placing.node
            tree.changeNode(on: placing.host, at: placing.path) { $0 = node }
        }
        let out = placings.filter { $0.takenOutTo != nil }.sorted { $0.path.lexicographicallyPrecedes($1.path) }
        for placing in out.reversed() {
            guard let slot = placing.path.last else { continue }
            tree.changeChildren(on: placing.host, at: Array(placing.path.dropLast())) { children in
                if children.indices.contains(slot) { children.remove(at: slot) }
            }
        }
        for placing in out {
            guard let host = placing.takenOutTo else { continue }
            tree.changeChildren(on: host, at: []) { $0.append(placing.node) }
        }
    }

    private static func fix(_ node: inout LayerNode, from old: CGSize, to new: CGSize) {
        if new.width != old.width { node.width.mode = .fixed }
        if new.height != old.height { node.height.mode = .fixed }
    }
}
