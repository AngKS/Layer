import CoreGraphics
import Foundation

extension DesignStore {
    func groups(holding ref: NodeRef) -> [NodeRef] {
        let memo = index
        return memo.ancestors(of: ref.node).compactMap { id in
            guard let entry = memo[id], !entry.path.isEmpty else { return nil }
            return NodeRef(host: ref.host, node: id)
        }
    }

    func pickTarget(for leaf: NodeRef, entered: Set<UUID>) -> NodeRef {
        groups(holding: leaf).last { !entered.contains($0.node) } ?? leaf
    }

    func nextLevel(in outer: NodeRef, towards leaf: NodeRef) -> NodeRef {
        let path = [leaf] + groups(holding: leaf)
        guard let index = path.firstIndex(of: outer), index > 0 else { return leaf }
        return path[index - 1]
    }

    struct GroupPose: Equatable, Sendable {
        var box: CGRect
        var node: LayerNode
        var smallestScale: CGFloat
        var isLaidOut = false
        var parentSpace: TreeIndex.OwnSpace = .host
    }

    func groupPose(of ref: NodeRef) -> GroupPose? {
        guard let placed = placed(ref), placed.node.isContainer,
              let parentSpace = index.posed(ref.node, in: tree)?.parentSpace else { return nil }
        let isLaidOut = placed.node.resolvedLayout != .free
        var pose = GroupPose(box: placed.frame, node: placed.node, smallestScale: 0, isLaidOut: isLaidOut, parentSpace: parentSpace)
        func consider(_ leaf: LayerNode) {
            let spec = leaf.kind.spec
            var smallest = leaf.frame.width > 0 ? spec.minimumSize.width / leaf.frame.width : 1
            if !spec.hasFixedHeight, leaf.frame.height > 0 { smallest = max(smallest, spec.minimumSize.height / leaf.frame.height) }
            pose.smallestScale = max(pose.smallestScale, min(smallest, 1))
        }
        func visit(_ node: LayerNode) {
            for child in node.children {
                if child.isContainer, child.resolvedLayout == .free { visit(child) } else { consider(child) }
            }
        }
        if isLaidOut { consider(placed.node) } else { visit(placed.node) }
        return pose
    }

    static let largestGroupScale: CGFloat = 100

    func setBox(of ref: NodeRef, x: CGFloat? = nil, y: CGFloat? = nil, width: CGFloat? = nil, height: CGFloat? = nil) {
        if x != nil || y != nil, let item = placed(ref), item.node.isContainer {
            let box = item.canvasShape.bounds
            let across = ((x ?? item.frame.minX) - item.frame.minX) * item.placement.scale
            let down = ((y ?? item.frame.minY) - item.frame.minY) * item.placement.scale
            position([.element(ref): CGPoint(x: box.minX + across, y: box.minY + down)])
        }
        if width != nil || height != nil, let item = placed(ref), item.node.isContainer,
           item.frame.width > 0, item.frame.height > 0 {
            let box = item.frame
            let size = width.map { CGSize(width: $0, height: box.height * $0 / box.width) }
                ?? CGSize(width: box.width * (height ?? box.height) / box.height, height: height ?? box.height)
            resizeGroup(ref, to: CGRect(origin: box.origin, size: size))
        }
    }

    func resizeGroup(_ ref: NodeRef, to frame: CGRect, from start: GroupPose? = nil) {
        guard let group = placed(ref), group.node.isContainer, !group.isLocked,
              let pose = start ?? groupPose(of: ref), pose.box.width > 0, pose.box.height > 0, frame.width > 0, frame.height > 0
        else { return }
        guard frame.origin.x.isFinite, frame.origin.y.isFinite, frame.width.isFinite, frame.height.isFinite else { return }
        var frame = frame
        frame.size.width = min(frame.width, pose.box.width * Self.largestGroupScale)
        frame.size.height = min(frame.height, pose.box.height * Self.largestGroupScale)
        var scale = frame.width / pose.box.width
        if scale < pose.smallestScale {
            let from = CGPoint(x: pose.box.midX, y: pose.box.midY), to = CGPoint(x: frame.midX, y: frame.midY)
            let fixed = CGPoint(x: (to.x - scale * from.x) / (1 - scale), y: (to.y - scale * from.y) / (1 - scale))
            scale = pose.smallestScale
            let size = CGSize(width: pose.box.width * scale, height: pose.box.height * scale)
            let centre = CGPoint(x: fixed.x + (from.x - fixed.x) * scale, y: fixed.y + (from.y - fixed.y) * scale)
            frame = CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
        }
        guard let entry = index[ref.node], let posed = index.posed(ref.node, in: tree) else { return }
        var resized = posed.node
        resized.frame = frame == pose.box && posed.parentSpace == pose.parentSpace ? pose.node.frame : posed.parentSpace.local(of: frame)
        if pose.isLaidOut {
            (resized.width, resized.height) = (pose.node.width, pose.node.height)
            Self.fix(&resized, from: pose.node.frame.size, to: frame.size)
        } else {
            let across = CGSize(width: frame.width / pose.box.width, height: frame.height / pose.box.height)
            resized = Self.scaling(resized, from: pose.node, across: across, by: scale)
        }
        guard resized != posed.node else { return }
        let written = resized
        changeTree(writing: 1) { tree in
            tree.changeNode(on: entry.host, at: entry.path) { $0 = written }
        }
    }

    private static func scaling(_ node: LayerNode, from start: LayerNode, across: CGSize, by scale: CGFloat) -> LayerNode {
        var node = node
        let was = Dictionary(start.children.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for index in node.children.indices {
            guard let before = was[node.children[index].id] else { continue }
            var child = node.children[index]
            let keepsHeight = !before.isContainer && before.kind.spec.hasFixedHeight
            let size = CGSize(width: before.frame.width * scale, height: keepsHeight ? before.frame.height : before.frame.height * scale)
            child.frame = CGRect(x: before.frame.minX * across.width + (before.frame.width * across.width - size.width) / 2,
                                 y: before.frame.minY * across.height + (before.frame.height * across.height - size.height) / 2,
                                 width: size.width, height: size.height)
            if before.isContainer, before.resolvedLayout == .free {
                child = scaling(child, from: before, across: CGSize(width: scale, height: scale), by: scale)
            } else if before.isContainer {
                (child.width, child.height) = (before.width, before.height)
                fix(&child, from: before.frame.size, to: size)
            }
            node.children[index] = child
        }
        return node
    }

    private static func fix(_ node: inout LayerNode, from old: CGSize, to new: CGSize) {
        if new.width != old.width { node.width.mode = .fixed }
        if new.height != old.height { node.height.mode = .fixed }
    }

    func canGroup(_ selection: CanvasSelection) -> Bool {
        canGroup(selection, as: .group)
    }

    @discardableResult
    func group(_ selection: CanvasSelection) -> NodeRef? {
        group(selection, as: .group)
    }

    func groupable(_ selection: CanvasSelection, minimum: Int, refusingAllOfAFreeGroup: Bool) -> [UUID]? {
        var members: [UUID] = []
        for thing in things(in: selection) {
            guard case .element(let ref) = thing else { return nil }
            guard let placed = placed(ref), placed.node.kind != .drawing, !placed.isLocked else { continue }
            members.append(ref.node)
        }
        guard members.count >= max(minimum, 1), let first = members.first, let shared = parent(of: first),
              members.allSatisfy({ parent(of: $0) == shared }) else { return nil }
        if refusingAllOfAFreeGroup, case .node(let id) = shared, let group = node(id), group.kind == .group,
           group.resolvedLayout == .free, group.children.count == members.count {
            return nil
        }
        return members
    }

    @discardableResult
    func ungroup(_ ref: NodeRef) -> CanvasSelection? {
        guard let item = placed(ref), item.node.isContainer else { return nil }
        let wasThePasses = item.node.sketch?.decidedBy == .structure
        var members: [UUID] = []
        asOneStep {
            members = unwrap(ref.node)
            if wasThePasses { apply { $0 = Self.declining(Set(members), in: $0) } }
        }
        return CanvasSelection(members.map { .element(NodeRef(host: ref.host, node: $0)) })
    }

    func unlock(_ selection: CanvasSelection) {
        let memo = index, tree = tree
        var nodes: [UUID] = []
        var screens: [TreeScreen.ID] = []
        for thing in things(in: selection) {
            switch thing {
            case .element(let ref):
                nodes.append(ref.node)
                nodes += memo.ancestors(of: ref.node).filter { id in
                    memo[id].map { !$0.path.isEmpty } == true && memo.node(id, in: tree)?.isLocked == true
                }
            case .screen(let id):
                screens.append(id)
            case .several:
                continue
            }
        }
        setOwnLocks(false, nodes: nodes, screens: screens)
    }
}
