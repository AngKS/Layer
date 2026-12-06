import CoreGraphics
@testable import Layer

func placedLeaves(of node: LayerNode, in origin: CGPoint = .zero) -> [(node: LayerNode, frame: CGRect)] {
    let frame = node.frame.offsetBy(dx: origin.x, dy: origin.y)
    return node.isContainer ? node.children.flatMap { placedLeaves(of: $0, in: frame.origin) } : [(node, frame)]
}
