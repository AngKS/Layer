import CoreGraphics
import Foundation

extension DesignStore {
    @discardableResult
    func place(_ node: LayerNode, centredAt point: CGPoint, sizedAsNew: Bool = true) -> NodeRef? {
        var placed = node
        let size = node.frame.size
        func cornered(on centre: CGPoint) -> CGPoint {
            CGPoint(x: (centre.x - size.width / 2).rounded(), y: (centre.y - size.height / 2).rounded())
        }

        if node.kind.belongsOnScreens, let screen = treeScreen(at: point) {
            if screen.root.resolvedLayout == .free {
                let bounds = tree.device(of: screen).size
                var centre = screen.placement.localPoint(for: point)
                let half = CGSize(width: size.width / 2, height: size.height / 2)
                if size.width <= bounds.width { centre.x = min(max(centre.x, half.width), bounds.width - half.width) }
                if size.height <= bounds.height { centre.y = min(max(centre.y, half.height), bounds.height - half.height) }
                placed.frame.origin = cornered(on: centre)
            } else if sizedAsNew {
                placed.settleAsNew(in: screen.root)
            }
            placed.scale = nil
            guard add(placed, to: .screen(screen.id)) else { return nil }
            return NodeRef(host: .screen(screen.id), node: placed.id)
        }

        let scale = looseScale
        placed.frame.origin = cornered(on: Placement(origin: .zero, scale: scale).localPoint(for: point))
        placed.scale = scale
        guard add(placed, to: .canvas) else { return nil }
        return NodeRef(host: .canvas, node: placed.id)
    }

    @discardableResult
    func placeLoose(_ kind: ElementKind, sketchedAs sketch: CGRect) -> NodeRef? {
        var node = LayerNode.standard(kind)
        let scale = looseScale
        let drawn = CGSize(width: sketch.width / scale, height: sketch.height / scale)
        node.frame.size = kind.spec.looseSize.size(from: node.frame.size, drawn: drawn)
        return place(node, centredAt: CGPoint(x: sketch.midX, y: sketch.midY))
    }
}
