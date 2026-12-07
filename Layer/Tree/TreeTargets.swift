import CoreGraphics
import Foundation

struct TreeTargets: Equatable, Sendable {
    struct Target: Equatable, Sendable {
        var id: UUID
        var shape: TurnedRect
        var isContainer: Bool
        var isLocked: Bool
    }

    private(set) var hosts: [TreeIndex.Host: [Target]] = [:]

    init(_ content: TreeContent, index: TreeIndex, entered: Set<UUID>) {
        for screen in content.screens {
            var found: [Target] = []
            let placement = screen.placement
            let root = TreeIndex.OwnSpace.host.placing(screen.root).space
            for child in screen.root.children {
                Self.collect(child, in: root, at: placement, entered: entered, index: index, into: &found)
            }
            if !found.isEmpty { hosts[.screen(screen.id)] = found }
        }
        var floating: [Target] = []
        for node in content.canvas {
            Self.collect(node, in: .host, at: Self.placement(of: node), entered: entered, index: index, into: &floating)
        }
        let drawings = Set(content.canvas.lazy.filter { $0.kind == .drawing }.map(\.id))
        if !drawings.isEmpty {
            floating = floating.filter { !drawings.contains($0.id) } + floating.filter { drawings.contains($0.id) }
        }
        if !floating.isEmpty { hosts[.canvas] = floating }
    }

    private static func collect(_ node: LayerNode, in space: TreeIndex.OwnSpace, at placement: Placement,
                                entered: Set<UUID>, index: TreeIndex, clip: TurnedRect? = nil, into found: inout [Target]) {
        guard !node.isHidden else { return }
        let placed = space.placing(node)
        let whole = canvasShape(placed, at: placement)
        guard let shape = clip.map({ whole.clipped(to: $0) }) ?? whole else { return }
        if node.isContainer, entered.contains(node.id) {
            for child in node.children {
                collect(child, in: placed.space, at: placement, entered: entered, index: index,
                        clip: node.scrolls ? shape : clip, into: &found)
            }
            return
        }
        guard node.kind != .drawing || node.isLocked, !node.isContainer || isShowing(node) else { return }
        found.append(Target(
            id: node.id, shape: shape, isContainer: node.isContainer,
            isLocked: index[node.id]?.isLockedWithAncestors ?? node.isLocked
        ))
    }

    private static func isShowing(_ node: LayerNode) -> Bool {
        guard node.isContainer else {
            #if DEBUG
            GroupWork.leafLookedAt()
            #endif
            return true
        }
        if node.kind == .card || (node.resolvedLayout != .free && node.children.isEmpty) { return true }
        return node.children.contains { !$0.isHidden && isShowing($0) }
    }

    static func leaf(at point: CGPoint, in container: UUID, content: TreeContent, index: TreeIndex) -> UUID? {
        #if DEBUG
        GroupWork.leafWalked()
        #endif
        guard let entry = index[container], !entry.isHiddenWithAncestors, let posed = index.posed(container, in: content),
              posed.node.isContainer, let placement = index.placement(of: container, in: content) else { return nil }
        func search(_ node: LayerNode, in space: TreeIndex.OwnSpace) -> UUID? {
            for child in node.children.reversed() where !child.isHidden && child.kind != .drawing {
                let placed = space.placing(child)
                if child.isContainer {
                    if child.scrolls, !canvasShape(placed, at: placement).contains(point) { continue }
                    if let found = search(child, in: placed.space) { return found }
                } else if canvasShape(placed, at: placement).contains(point) {
                    return child.id
                }
            }
            return nil
        }
        return search(posed.node, in: posed.parentSpace.placing(posed.node).space)
    }

    private static func canvasShape(_ placed: TreeIndex.OwnSpace.Placed, at placement: Placement) -> TurnedRect {
        TurnedRect(rect: placement.canvasRect(for: placed.frame), degrees: Rotation.kept(placed.degrees) ?? 0)
    }

    private static func placement(of node: LayerNode) -> Placement {
        Placement(origin: .zero, scale: node.scale.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1)
    }
}

#if DEBUG
enum GroupWork {
    nonisolated(unsafe) private(set) static var leafWalks = 0
    nonisolated(unsafe) private(set) static var leavesLookedAt = 0

    static func leafWalked() {
        guard Thread.isMainThread else { return }
        leafWalks += 1
    }

    static func leafLookedAt() {
        guard Thread.isMainThread else { return }
        leavesLookedAt += 1
    }
}
#endif
