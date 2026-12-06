import Foundation

extension LayerNode {
    var leaves: [LayerNode] {
        guard isContainer else { return [self] }
        var found: [LayerNode] = []
        Self.collectLeaves(of: self, into: &found)
        return found
    }

    private static func collectLeaves(of node: LayerNode, into found: inout [LayerNode]) {
        for child in node.children {
            if child.isContainer {
                collectLeaves(of: child, into: &found)
            } else {
                found.append(child)
            }
        }
    }
}

extension TreeContent {
    func leaves(on screenID: TreeScreen.ID) -> [LayerNode] {
        screens.first { $0.id == screenID }?.root.leaves ?? []
    }

    var canvasLeaves: [LayerNode] { canvas.flatMap(\.leaves) }
}
