import CoreGraphics
import Foundation

extension DesignStore {
    @discardableResult
    func addSketched(_ kind: ElementKind, from sketch: CGRect, confidence: Double, decidedBy: LayerNode.DecidedBy,
                     adjust: (inout LayerNode) -> Void = { _ in }) -> UUID? {
        guard var made = SketchedNode.make(kind, sketch: sketch, in: tree, index: index, confidence: confidence,
                                           decidedBy: decidedBy) else { return nil }
        adjust(&made.node)
        let finished = made
        guard reconcile(finished.landing.screen, { $0 = SketchedNode.inserting(finished, into: $0) }) else { return nil }
        return index[finished.node.id] != nil ? finished.node.id : nil
    }

    @discardableResult
    func changeKind(of id: UUID, to kind: ElementKind, fallback: CGRect? = nil,
                    adjust: (inout LayerNode) -> Void = { _ in }) -> UUID? {
        guard let old = node(id), let entry = index[id], case .screen(let screenID) = entry.host,
              var made = SketchedNode.remade(old, as: kind, fallback: fallback, in: tree, index: index) else { return nil }
        adjust(&made.node)
        let finished = made
        guard reconcile(screenID, { $0 = SketchedNode.replacing(id, with: finished, in: $0) }) else { return nil }
        return index[id] != nil ? id : nil
    }

    func screenID(under sketch: CGRect) -> TreeScreen.ID? {
        treeScreen(at: CGPoint(x: sketch.midX, y: sketch.midY))?.id
    }

    func sketchNeighbours(on screenID: TreeScreen.ID) -> [ExistingElement] {
        guard let screen = treeScreen(screenID) else { return [] }
        var neighbours: [ExistingElement] = []
        func visit(_ node: LayerNode, in space: TreeIndex.OwnSpace) {
            for child in node.children {
                let placed = space.placing(child)
                if child.isContainer {
                    visit(child, in: placed.space)
                } else {
                    neighbours.append(ExistingElement(kind: child.kind, frame: placed.frame))
                }
            }
        }
        visit(screen.root, in: TreeIndex.OwnSpace.host.placing(screen.root).space)
        return neighbours
    }
}
