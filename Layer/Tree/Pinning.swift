import CoreGraphics
import Foundation

/// The pin rules (spec §8). A pin holds only on a screen root's own child: the rules take it off anything else, however
/// it got there (grouped, dropped into a card, pasted, taken to the canvas, read from a file or A2UI). A root's pinned
/// children come after its others, each group in its own order, so a column's order is its order on screen (plan 3,
/// calls 4 and 5).
enum Pinning {
    /// A screen's root kept to the pin rules: the root's own pin, and any below its own children, removed; the pinned
    /// children after the others, each group in its order (call 5). Unread children keep their indices. Idempotent.
    static func keepToScreenRoot(_ root: inout LayerNode) {
        if root.pin != nil { root.pin = nil }
        for index in root.children.indices where holdsAPin(root.children[index]) {
            for inner in root.children[index].children.indices where isOrHoldsAPin(root.children[index].children[inner]) {
                unpinAll(&root.children[index].children[inner])
            }
        }
        keepPinnedLast(&root.children)
    }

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
