import CoreGraphics
import Foundation
import os

/// The pin rules (spec §8). A pin holds only on a screen root's own child: the rules take it off anything else, however
/// it got there (grouped, dropped into a card, pasted, taken to the canvas, read from a file or A2UI). A root's pinned
/// children come after its others, each group in its own order, so a column's order is its order on screen (plan 3,
/// calls 4 and 5).
enum Pinning {
    /// A screen's root kept to the pin rules: the root's own pin, and any below its own children, removed; the pinned
    /// children after the others, each group in its order (call 5); then the tab bar rules (`TabBars.keep`, plan 4),
    /// logging the titles a merge had no room for. Unread children keep their indices. Idempotent.
    ///
    /// Returns whether a tab bar was taken out of a container below the root, which may leave it empty or alone for the
    /// structure's tidying (`TreeRules`).
    @discardableResult
    static func keepToScreenRoot(_ root: inout LayerNode) -> Bool {
        if root.pin != nil { root.pin = nil }
        for index in root.children.indices where holdsAPin(root.children[index]) {
            for inner in root.children[index].children.indices where isOrHoldsAPin(root.children[index].children[inner]) {
                unpinAll(&root.children[index].children[inner])
            }
        }
        keepPinnedLast(&root.children)
        let kept = TabBars.kept(&root)
        let dropped = kept.merged.flatMap(\.dropped)
        if !dropped.isEmpty {
            log.info("A tab bar merged into another had no room for \(dropped.joined(separator: ", "), privacy: .private).")
        }
        return kept.tookOutOfContainers
    }

    private static let log = Logger(subsystem: "kahshin.Layer", category: "rules")

    /// Every pin in `node` and below it removed: nothing on the open canvas is pinned.
    static func unpinAll(_ node: inout LayerNode) {
        if node.pin != nil { node.pin = nil }
        for index in node.children.indices where isOrHoldsAPin(node.children[index]) {
            unpinAll(&node.children[index])
        }
    }

    /// Whether `node`, or anything below it, is pinned.
    static func isOrHoldsAPin(_ node: LayerNode) -> Bool { node.pin != nil || holdsAPin(node) }

    /// Whether anything below `node` is pinned.
    private static func holdsAPin(_ node: LayerNode) -> Bool { node.children.contains(where: isOrHoldsAPin) }

    /// The pinned children after the others, each group keeping its order. Unread children keep their indices among
    /// all of them, since only the read ones change places.
    private static func keepPinnedLast(_ children: inout [LayerNode]) {
        guard let firstPinned = children.firstIndex(where: { $0.pin != nil }),
              children[firstPinned...].contains(where: { $0.pin == nil }) else { return }
        children = children.filter { $0.pin == nil } + children.filter { $0.pin != nil }
    }
}

// MARK: - On a free root

extension Pinning {
    /// The line a free root's pinned children sit on: the device's height less its bottom safe area and margin.
    static func bottom(on device: DeviceFrame) -> CGFloat {
        device.size.height - device.safeBottom - TreeRules.margin(for: device)
    }

    /// How far apart a free root's pinned children are: `tokens.spacing(nearest: 12)` (call 6).
    static func spacingOnAFreeRoot(_ tokens: DesignTokens) -> CGFloat {
        tokens.spacing(nearest: 12)
    }

    /// A free root's visible pinned children, each keeping its x and size, stacked upward from `bottom` in their
    /// order, the last lowest, `spacing` apart, on whole points. Nothing else moves. A free root has no padding, so
    /// the engine can't know where its safe area ends: the rules place these after it (call 18).
    static func placeOnFreeRoot(_ root: inout LayerNode, bottom: CGFloat, spacing: CGFloat) {
        guard root.children.contains(where: { $0.pin != nil }) else { return }
        var line = finite(bottom)
        let gap = finite(spacing) > 0 ? finite(spacing) : 0
        for index in root.children.indices.reversed() where root.children[index].pin != nil && !root.children[index].isHidden {
            let height = root.children[index].frame.size.height
            let top = snapped(line - (height.isFinite && height > 0 ? height : 0))
            if root.children[index].frame.origin.y != top { root.children[index].frame.origin.y = top }
            line = top - gap
        }
    }

    /// Whole points, half up, as the engine writes them.
    private static func snapped(_ value: CGFloat) -> CGFloat { (value + 0.5).rounded(.down) }

    /// A number as a frame can hold it: non-finite is 0, and it's never farther than the engine reaches.
    private static func finite(_ value: CGFloat) -> CGFloat {
        value.isFinite ? min(max(value, -LayoutEngine.maximumLength), LayoutEngine.maximumLength) : 0
    }
}

// MARK: - Dragged

extension Pinning {
    /// Whether a drag `translation` (its host's own points) takes a pinned child `height` tall off the bottom: up by
    /// more than its own height (spec §8, call 7), unless its kind stays pinned.
    static func comesLoose(by translation: CGSize, height: CGFloat, staysPinned: Bool) -> Bool {
        guard !staysPinned, translation.height.isFinite else { return false }
        return -translation.height > (height.isFinite ? max(0, height) : 0)
    }
}
