import CoreGraphics
import Foundation

extension DesignStore {
    func newElementFrame(_ kind: ElementKind, on screenID: TreeScreen.ID) -> CGRect? {
        let tree = tree, index = index
        guard let screen = tree.screens.first(where: { $0.id == screenID }) else { return nil }
        let visible = screen.root.children.filter { !$0.isHidden && $0.pin == nil }.compactMap { index[$0.id]?.hostShape.rect }
        return ElementLayout.newElementFrame(for: kind, on: tree.device(of: screen), below: visible)
    }
}

extension DesignStore {
    func tabBar(on screenID: TreeScreen.ID) -> LayerNode? {
        treeScreen(screenID)?.root.children.first { $0.kind == .tabBar }
    }

    func screenWhoseTabBar(is ref: NodeRef) -> TreeScreen? {
        guard case .screen(let id) = ref.host, tabBar(on: id)?.id == ref.node else { return nil }
        return treeScreen(id)
    }

    func container(_ parent: NodeParent) -> LayerNode? {
        switch parent {
        case .node(let id): node(id)
        case .screen(let id): treeScreen(id)?.root
        case .canvas: nil
        }
    }
}

extension LayerNode {
    static func standard(_ kind: ElementKind, symbol: String? = nil) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.frame = CGRect(origin: .zero, size: ElementLayout.size(for: kind, sketch: .zero))
        node.content.text = kind.placeholder
        node.content.symbol = symbol
        node.style.tint = kind.spec.tint
        return node
    }

    static func standard(_ kind: ElementKind, in parent: LayerNode?, symbol: String? = nil) -> LayerNode {
        var node = standard(kind, symbol: symbol)
        node.settleAsNew(in: parent)
        return node
    }

    mutating func settleAsNew(in parent: LayerNode?) {
        guard !isContainer, let parent, parent.isContainer, parent.resolvedLayout != .free else { return }
        (width, height) = NaturalSize.defaultSizing(for: kind)
        if kind.spec.alignsWithItsContainer, style.textAlignment == nil {
            style.textAlignment = parent.textAlignmentForChildren
        }
    }
}
