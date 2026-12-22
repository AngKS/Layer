import CoreGraphics
import Foundation

struct FlowItem: Identifiable, Sendable {
    struct ID: Hashable, Sendable {
        var nodeID: UUID
        var instanceID: UUID?
        var outerID: UUID?
    }

    struct Clip: Sendable {
        var toScreen: CGAffineTransform
        var size: CGSize
    }

    var node: LayerNode
    var instanceID: UUID?
    var outerID: UUID?
    var toScreen: CGAffineTransform
    var clips: [Clip]

    var id: ID { ID(nodeID: node.id, instanceID: instanceID, outerID: outerID) }
    var frame: CGRect { CGRect(origin: .zero, size: node.frame.size).applying(toScreen) }

    var isVisible: Bool {
        clips.allSatisfy { frame.intersects(CGRect(origin: .zero, size: $0.size).applying($0.toScreen)) }
    }

    func contains(_ point: CGPoint) -> Bool {
        Self.contains(point, size: node.frame.size, toScreen: toScreen)
            && clips.allSatisfy { Self.contains(point, size: $0.size, toScreen: $0.toScreen) }
    }

    static func all(in root: LayerNode, components: [UserComponent]) -> [FlowItem] {
        var found: [FlowItem] = []
        collect(root, parent: .identity, clips: [], instanceID: nil, outerID: nil, components: components, into: &found)
        return found
    }

    private static func contains(_ point: CGPoint, size: CGSize, toScreen: CGAffineTransform) -> Bool {
        CGRect(origin: .zero, size: size).contains(point.applying(toScreen.inverted()))
    }

    private static func collect(_ node: LayerNode, parent: CGAffineTransform, clips: [Clip], instanceID: UUID?, outerID: UUID?,
                                components: [UserComponent], into found: inout [FlowItem]) {
        guard !node.isHidden else { return }
        let toScreen = node.transformToParent.concatenating(parent)
        let drawn = ComponentResolver.resolved(node, in: components)
        let isInstance = node.instance.flatMap { ComponentResolver.component($0.componentID, in: components) } != nil
        if isInstance, node.interaction == nil, drawn.interaction != nil || drawn.kind == .button || PreviewPlay.isStateful(drawn) {
            found.append(FlowItem(node: drawn, instanceID: node.id, outerID: outerID ?? node.id, toScreen: toScreen, clips: clips))
        } else {
            found.append(FlowItem(node: node, instanceID: instanceID, outerID: outerID, toScreen: toScreen, clips: clips))
        }
        let inner = drawn.scrolls ? clips + [Clip(toScreen: toScreen, size: node.frame.size)] : clips
        for child in drawn.children {
            collect(child, parent: toScreen, clips: inner, instanceID: isInstance ? node.id : instanceID,
                    outerID: isInstance ? outerID ?? node.id : outerID, components: components, into: &found)
        }
    }
}

extension LayerNode {
    func descendant(_ id: UUID) -> LayerNode? {
        if self.id == id { return self }
        return children.lazy.compactMap { $0.descendant(id) }.first
    }

    @discardableResult
    mutating func change(_ id: UUID, _ body: (inout LayerNode) -> Void) -> Bool {
        if self.id == id {
            body(&self)
            return true
        }
        for index in children.indices where children[index].change(id, body) { return true }
        return false
    }

    mutating func unlink(from screenID: UUID) {
        if interaction?.screenID == screenID { interaction = nil }
        for index in children.indices { children[index].unlink(from: screenID) }
    }
}
