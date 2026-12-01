import CoreGraphics
import Foundation

// Blocks on a design (spec §7, §11, §12): where one goes when voice, typed edits or the Library place it, and a live
// property changed from the Format panel. A block is put down whole, as one step, and laid out as any container is.

extension DesignStore {
    /// Where a block goes beside `target` (a node on a screen), `after` it or before it: in the nearest column at or above
    /// it, before or after whatever there holds it, never in a row, a grid, an overlay or another block. A target inside a
    /// block stands for the outermost block holding it, since what a block holds (a list section's card, a stat's
    /// column) carries no mark of its own. A block that stands on the screen (`BlockSpec.standsOnTheScreen`) goes on the
    /// screen's root. Nil when the target is on no screen, or its screen's root doesn't lay things out.
    func blockSlot(beside target: UUID, after: Bool, standsOnTheScreen: Bool) -> (parent: NodeParent, index: Int)? {
        var child = target
        var above = target
        while case .node(let id)? = parent(of: above) {
            if node(id)?.block != nil { child = id }
            above = id
        }
        while let parent = parent(of: child), let holder = container(parent) {
            let isColumn: Bool = if case .stack(let stack) = holder.resolvedLayout { stack.axis == .vertical } else { false }
            let isRoot: Bool = if case .screen = parent { true } else { false }
            if isRoot, holder.resolvedLayout == .free { return nil }
            if isRoot || (!standsOnTheScreen && isColumn && holder.block == nil) {
                guard let place = index[child]?.siblingIndex else { return nil }
                return (parent, place + (after ? 1 : 0))
            }
            guard case .node(let id) = parent else { return nil }
            child = id
        }
        return nil
    }

    /// Puts down a block's container on a screen, as one step: in `slot` when given; otherwise on the root, last where
    /// it lays things out, and on a free root below what is there, across the screen inside its margins. One that stands
    /// on the screen always goes on its root. False, and nothing changes, when the design refuses it.
    @discardableResult
    func placeBlock(_ node: LayerNode, on screenID: TreeScreen.ID, in slot: (parent: NodeParent, index: Int)? = nil) -> Bool {
        guard let screen = treeScreen(screenID) else { return false }
        if let slot { return add(node, to: slot.parent, at: slot.index) }
        guard screen.root.resolvedLayout == .free else { return add(node, to: .screen(screenID)) }
        return add(onAFreeRoot(node, of: screen), to: .screen(screenID))
    }

    /// A block dropped from the Library at `point` (canvas points), as one step: on the screen under it, where it lands
    /// in a root that lays things out, centred on it on a free root; otherwise loose on the canvas, as wide as the
    /// standard phone's column. Nil if refused.
    @discardableResult
    func placeBlock(_ node: LayerNode, centredAt point: CGPoint) -> NodeRef? {
        if let screen = treeScreen(at: point) {
            let local = screen.placement.localPoint(for: point)
            guard screen.root.resolvedLayout == .free else {
                // Where it lands in the column: after the last of the root's own shown, unpinned children whose middle
                // is above it, whatever is hidden among them.
                let above = screen.root.children.lastIndex { $0.pin == nil && !$0.isHidden && $0.frame.midY < local.y }
                guard add(node, to: .screen(screen.id), at: above.map { $0 + 1 } ?? 0) else { return nil }
                return NodeRef(host: .screen(screen.id), node: node.id)
            }
            var placed = onAFreeRoot(node, of: screen)
            if placed.height.mode == .fit {
                placed.frame.origin.y = min(max(local.y, 0), tree.device(of: screen).size.height).rounded()
            }
            guard add(placed, to: .screen(screen.id)) else { return nil }
            return NodeRef(host: .screen(screen.id), node: placed.id)
        }
        var loose = node
        loose.pin = nil
        loose.width = LayerNode.Sizing(.fixed)
        if loose.height.mode != .fit { loose.height = LayerNode.Sizing(.fit) }
        loose.frame.size = CGSize(width: 353, height: 0)
        let scale = looseScale
        let centre = Placement(origin: .zero, scale: scale).localPoint(for: point)
        loose.frame.origin = CGPoint(x: (centre.x - 353 / 2).rounded(), y: centre.y.rounded())
        loose.scale = scale
        guard add(loose, to: .canvas) else { return nil }
        return NodeRef(host: .canvas, node: loose.id)
    }

    /// Sets a live property of the block `id` is, as one step, with the design's tokens, and lays it out again. False,
    /// and nothing changes, when it isn't a block or the property can't be set (`LayerNode.setBlockProperty`).
    @discardableResult
    func setBlockProperty(_ key: PropertyKey, to value: PropertyValue, of id: UUID) -> Bool {
        guard let before = node(id) else { return false }
        var node = before
        guard node.setBlockProperty(key, to: value, tokens: canvas.tokens) else { return false }
        asOneStep {
            update(id) { ($0.content, $0.layout) = (node.content, node.layout) }
            // What holds its repeated things (itself, or a list section's card) is changed apart: `update` keeps a
            // node's children.
            if let holder = node.blockHolder, let old = before.blockHolder, holder.children.map(\.id) != old.children.map(\.id) {
                replaceChildren(of: .node(holder.id), with: holder.children)
            }
        }
        return true
    }

    /// `node` for a free root: across the screen inside its margins, below what the root shows (the pinned children
    /// aside), as tall as it holds; an empty state down to the bottom of the room left.
    private func onAFreeRoot(_ node: LayerNode, of screen: TreeScreen) -> LayerNode {
        let device = tree.device(of: screen)
        let margin = TreeRules.margin(for: device)
        let visible = screen.root.children.filter { !$0.isHidden && $0.pin == nil }.compactMap { index[$0.id]?.hostShape.rect }
        let top = (visible.map(\.maxY).max().map { $0 + 16 } ?? device.safeTop + 16).rounded()
        var placed = node
        placed.width = LayerNode.Sizing(.fixed)
        placed.frame = CGRect(x: margin, y: top, width: device.size.width - 2 * margin, height: 0)
        if case .fill = placed.height.mode {
            placed.height = LayerNode.Sizing(.fixed)
            placed.frame.size.height = max(Pinning.bottom(on: device) - top, 0)
        }
        return placed
    }
}
