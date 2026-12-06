import Foundation

extension LayerNode {
    var leafCount: Int {
        children.reduce(0) { count, child in count + (child.isContainer ? 0 : 1) + child.leafCount }
    }
}
