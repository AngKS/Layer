import CoreGraphics
import Foundation

extension TreeIndex {
    struct OwnSpace: Equatable, Sendable {
        var toHost: CGAffineTransform
        var origin: CGPoint
        var degrees: Double
        var isUpright: Bool

        struct Placed: Sendable {
            var frame: CGRect
            var degrees: Double
            var space: OwnSpace
        }

        static let host = OwnSpace(toHost: .identity, origin: .zero, degrees: 0, isUpright: true)

        func placing(_ node: LayerNode) -> Placed {
            let own = node.rotation.flatMap { $0.isFinite ? $0 : nil } ?? 0
            let size = node.frame.size
            let frame: CGRect
            if isUpright {
                frame = CGRect(origin: CGPoint(x: origin.x + node.frame.origin.x, y: origin.y + node.frame.origin.y), size: size)
            } else {
                let centre = CGPoint(x: node.frame.origin.x + size.width / 2, y: node.frame.origin.y + size.height / 2)
                    .applying(toHost)
                frame = CGRect(origin: CGPoint(x: centre.x - size.width / 2, y: centre.y - size.height / 2), size: size)
            }
            let degrees = self.degrees + own
            let space = OwnSpace(toHost: node.transformToParent.concatenating(toHost), origin: frame.origin,
                                 degrees: degrees, isUpright: isUpright && Rotation.normalized(own) == 0)
            return Placed(frame: frame, degrees: degrees, space: space)
        }

        func local(of frame: CGRect) -> CGRect {
            guard !isUpright else {
                return CGRect(origin: CGPoint(x: frame.origin.x - origin.x, y: frame.origin.y - origin.y), size: frame.size)
            }
            let size = frame.size
            let centre = CGPoint(x: frame.origin.x + size.width / 2, y: frame.origin.y + size.height / 2)
                .applying(toHost.inverted())
            return CGRect(origin: CGPoint(x: centre.x - size.width / 2, y: centre.y - size.height / 2), size: size)
        }
    }

    struct Posed: Sendable {
        var node: LayerNode
        var frame: CGRect
        var degrees: Double
        var parent: LayerNode?
        var parentSpace: OwnSpace
    }

    func posed(_ id: UUID, in content: TreeContent) -> Posed? {
        guard let entry = self[id] else { return nil }
        var path = entry.path[...]
        var node: LayerNode
        switch entry.host {
        case .screen(let screenID):
            guard let screen = content.screens.first(where: { $0.id == screenID }) else { return nil }
            node = screen.root
        case .canvas:
            guard let first = path.popFirst(), content.canvas.indices.contains(first) else { return nil }
            node = content.canvas[first]
        }
        var placed = OwnSpace.host.placing(node)
        var parent: LayerNode?
        var parentSpace = OwnSpace.host
        for index in path {
            guard node.children.indices.contains(index) else { return nil }
            parent = node
            parentSpace = placed.space
            node = node.children[index]
            placed = parentSpace.placing(node)
        }
        guard node.id == id else { return nil }
        return Posed(node: node, frame: placed.frame, degrees: placed.degrees, parent: parent, parentSpace: parentSpace)
    }

    func ownPose(of id: UUID, in content: TreeContent) -> (frame: CGRect, degrees: Double)? {
        posed(id, in: content).map { ($0.frame, Rotation.kept($0.degrees) ?? 0) }
    }

    func placement(of id: UUID, in content: TreeContent) -> Placement? {
        guard let entry = self[id] else { return nil }
        switch entry.host {
        case .screen(let screenID):
            return content.screens.first { $0.id == screenID }?.placement
        case .canvas:
            guard let top = entry.path.first, content.canvas.indices.contains(top) else { return nil }
            let scale = content.canvas[top].scale.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1
            return Placement(origin: .zero, scale: scale)
        }
    }
}

extension TreeScreen {
    var placement: Placement { Placement(origin: origin, scale: scale) }

    func canvasFrame(on device: DeviceFrame) -> CGRect {
        placement.canvasRect(for: CGRect(origin: .zero, size: device.size))
    }

    func labelFrame(on device: DeviceFrame) -> CGRect {
        placement.canvasRect(for: CGRect(x: 0, y: -34, width: 150, height: 30))
    }
}
