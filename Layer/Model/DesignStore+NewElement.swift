import CoreGraphics
import Foundation

// A new leaf: where it goes on a screen, and what it is. Siri's Add Element, voice's add and the library's drops share
// these (plan 6, F13).

extension DesignStore {
    /// Where a new leaf goes on a screen: `ElementLayout.newElementFrame` below the host shapes of the root's visible
    /// children, containers whole, so a card's padding below its last leaf isn't taken (F28). The pinned children sit
    /// at the bottom whatever is above them, so it goes below the others, not below the pins. Nil for an unknown screen.
    func newElementFrame(_ kind: ElementKind, on screenID: TreeScreen.ID) -> CGRect? {
        let tree = tree, index = index
        guard let screen = tree.screens.first(where: { $0.id == screenID }) else { return nil }
        let visible = screen.root.children.filter { !$0.isHidden && $0.pin == nil }.compactMap { index[$0.id]?.hostShape.rect }
        return ElementLayout.newElementFrame(for: kind, on: tree.device(of: screen), below: visible)
    }
}

extension DesignStore {
    /// The tab bar on the screen's root, if it has one: the rules keep it there, and keep it the only one (`TabBars`).
    /// Voice, Siri and the Library look for it before adding another (plan 4, call 18).
    func tabBar(on screenID: TreeScreen.ID) -> LayerNode? {
        treeScreen(screenID)?.root.children.first { $0.kind == .tabBar }
    }

    /// The screen whose tab bar `ref` is: there a copy of it would join it at once and be gone, so voice and the app
    /// refuse to duplicate it, as they refuse a second one asked for. Nil for anything else, a loose draft on the canvas
    /// among them.
    func screenWhoseTabBar(is ref: NodeRef) -> TreeScreen? {
        guard case .screen(let id) = ref.host, tabBar(on: id)?.id == ref.node else { return nil }
        return treeScreen(id)
    }

    /// The node `parent` names: a node, or a screen's root; nil for the canvas or one the design doesn't have.
    func container(_ parent: NodeParent) -> LayerNode? {
        switch parent {
        case .node(let id): node(id)
        case .screen(let id): treeScreen(id)?.root
        case .canvas: nil
        }
    }
}

extension LayerNode {
    /// A new leaf of `kind`: the kind's placeholder text, `style.tint` the kind's tint, its standard size, `.fixed` on
    /// both axes, at the origin. Siri's Add, voice's add and the library use it (F13).
    static func standard(_ kind: ElementKind, symbol: String? = nil) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.frame = CGRect(origin: .zero, size: ElementLayout.size(for: kind, sketch: .zero))
        node.content.text = kind.placeholder
        node.content.symbol = symbol
        node.style.tint = kind.spec.tint
        return node
    }

    /// A new leaf of `kind` made for `parent` (nil: the open canvas): `standard(_:symbol:)`, then `settleAsNew(in:)`.
    /// Every add path makes its node with this (spec §8).
    static func standard(_ kind: ElementKind, in parent: LayerNode?, symbol: String? = nil) -> LayerNode {
        var node = standard(kind, symbol: symbol)
        node.settleAsNew(in: parent)
        return node
    }

    /// What a new leaf takes from the container it joins: in a row, column, grid or overlay, the sizing a generated leaf
    /// of its kind starts with (`defaultSizing`), and, for text with no alignment of its own, the container's
    /// (`textAlignmentForChildren`). In a free container, or none, nothing: it keeps its fixed size.
    mutating func settleAsNew(in parent: LayerNode?) {
        guard !isContainer, let parent, parent.isContainer, parent.resolvedLayout != .free else { return }
        (width, height) = NaturalSize.defaultSizing(for: kind)
        if kind.spec.alignsWithItsContainer, style.textAlignment == nil {
            style.textAlignment = parent.textAlignmentForChildren
        }
    }
}
