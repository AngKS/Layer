import CoreGraphics
import Foundation

struct SketchLanding: Equatable, Sendable {
    var screen: TreeScreen.ID
    var parent: UUID
    var isLaidOut: Bool
    var local: CGRect
    var index: Int?

    static func of(_ sketch: CGRect, in content: TreeContent, index: TreeIndex, forCard: Bool = false) -> SketchLanding? {
        let canvasCentre = CGPoint(x: sketch.midX, y: sketch.midY)
        guard let screen = content.screens.last(where: { $0.canvasFrame(on: content.device(of: $0)).contains(canvasCentre) })
        else { return nil }
        let drawn = screen.placement.localRect(for: sketch)
        let centre = CGPoint(x: drawn.midX, y: drawn.midY)

        var chain = [screen.root]
        while let next = chain[chain.count - 1].children.last(where: { child in
            guard child.isContainer, !child.isHidden, let shape = index[child.id]?.hostShape else { return false }
            return shape.contains(centre)
        }) {
            if forCard, !cardGoesIn(next, drawn: drawn, on: screen, in: content, index: index) { break }
            chain.append(next)
        }
        let parent = chain.last { node in
            guard node.id != screen.root.id else { return true }
            guard let entry = index[node.id] else { return false }
            return !entry.isLockedWithAncestors && !entry.isHiddenWithAncestors && entry.depth + 1 <= TreeRules.maximumDepth
        } ?? screen.root
        guard let space = ownSpace(of: parent, on: screen, in: content, index: index) else { return nil }

        let local = space.local(of: drawn)
        let layout = parent.resolvedLayout
        let isLaidOut = layout != .free
        let slot = isLaidOut
            ? TreeDrop.slot(for: CGPoint(x: local.midX, y: local.midY), among: parent.children, skipping: UUID(), layout: layout)
            : nil
        return SketchLanding(screen: screen.id, parent: parent.id, isLaidOut: isLaidOut, local: local, index: slot)
    }

    static func within(_ parent: LayerNode, on screen: TreeScreen, drawn: CGRect, slot: Int?, in content: TreeContent,
                       index: TreeIndex) -> SketchLanding? {
        guard let space = ownSpace(of: parent, on: screen, in: content, index: index) else { return nil }
        return SketchLanding(screen: screen.id, parent: parent.id, isLaidOut: parent.resolvedLayout != .free,
                             local: space.local(of: drawn), index: slot)
    }

    static func enclosed(by rect: CGRect, in parent: LayerNode) -> [UUID] {
        parent.children.filter { canBeTaken($0) && isMostlyInside($0, rect) }.map(\.id)
    }

    static func takenInPlace(by rect: CGRect, in container: LayerNode) -> [UUID]? {
        let taken = Set(enclosed(by: rect, in: container))
        guard !taken.isEmpty else { return [] }
        if case .grid = container.resolvedLayout { return taken.count == 1 ? Array(taken) : nil }
        let shown = container.children.filter { !$0.isHidden }
        guard let first = shown.firstIndex(where: { taken.contains($0.id) }),
              let last = shown.lastIndex(where: { taken.contains($0.id) }),
              shown[first...last].allSatisfy({ taken.contains($0.id) }) else { return nil }
        return shown[first...last].map(\.id)
    }

    private static func cardGoesIn(_ container: LayerNode, drawn: CGRect, on screen: TreeScreen, in content: TreeContent,
                                   index: TreeIndex) -> Bool {
        guard let shape = index[container.id]?.hostShape,
              share(of: shape.bounds, inside: drawn) < StructureConventions.enclosedShare else { return false }
        guard container.resolvedLayout != .free else { return true }
        guard let space = ownSpace(of: container, on: screen, in: content, index: index) else { return false }
        return takenInPlace(by: space.local(of: drawn), in: container) != nil
    }

    private static func canBeTaken(_ node: LayerNode) -> Bool {
        if node.isLocked || node.isHidden || node.kind == .drawing { return false }
        if let rotation = node.rotation, rotation.isFinite, rotation != 0 { return false }
        return true
    }

    private static func isMostlyInside(_ node: LayerNode, _ rect: CGRect) -> Bool {
        share(of: TreeEdit.shapesBox(of: [node]) ?? node.frame, inside: rect) >= StructureConventions.enclosedShare
    }

    private static func share(of box: CGRect, inside rect: CGRect) -> Double {
        let area = box.width * box.height
        guard area > 0 else { return rect.contains(CGPoint(x: box.midX, y: box.midY)) ? 1 : 0 }
        let inside = box.intersection(rect)
        guard !inside.isNull else { return 0 }
        return Double(inside.width * inside.height / area)
    }

    private static func ownSpace(of node: LayerNode, on screen: TreeScreen, in content: TreeContent,
                                 index: TreeIndex) -> TreeIndex.OwnSpace? {
        guard node.id != screen.root.id else { return TreeIndex.OwnSpace.host.placing(screen.root).space }
        guard let posed = index.posed(node.id, in: content) else { return nil }
        return posed.parentSpace.placing(posed.node).space
    }
}
