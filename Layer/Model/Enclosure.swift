import CoreGraphics
import Foundation
import PencilKit

enum Enclosure {
    static let share: CGFloat = 0.5
    static let screenShare: CGFloat = 0.9

    static func contains(_ loop: [CGPoint], _ point: CGPoint) -> Bool {
        guard loop.count >= 3 else { return false }
        var isInside = false
        var previous = loop[loop.count - 1]
        for current in loop {
            if (current.y > point.y) != (previous.y > point.y) {
                let crossing = current.x + (point.y - current.y) / (previous.y - current.y) * (previous.x - current.x)
                if point.x < crossing { isInside.toggle() }
            }
            previous = current
        }
        return isInside
    }

    static func bounds(of loop: [CGPoint]) -> CGRect? {
        guard loop.count >= 3, let first = loop.first else { return nil }
        var (minX, maxX, minY, maxY) = (first.x, first.x, first.y, first.y)
        for point in loop.dropFirst() {
            minX = min(minX, point.x)
            maxX = max(maxX, point.x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
        let bounds = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        return bounds.width > 0 && bounds.height > 0 ? bounds : nil
    }

    static func coverage(of rect: CGRect, by loop: [CGPoint], across: Int = 8) -> CGFloat {
        guard let bounds = bounds(of: loop), bounds.intersects(rect) else { return 0 }
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
        ]
        var samples = corners
        for row in 0..<across {
            for column in 0..<across {
                samples.append(CGPoint(
                    x: rect.minX + rect.width * (CGFloat(column) + 0.5) / CGFloat(across),
                    y: rect.minY + rect.height * (CGFloat(row) + 0.5) / CGFloat(across)
                ))
            }
        }
        let inside = samples.map { contains(loop, $0) }
        if inside.allSatisfy(\.self) { return 1 }
        if !inside.contains(true) { return 0 }
        return CGFloat(inside.dropFirst(corners.count).filter(\.self).count) / CGFloat(across * across)
    }

    static func coverage(of shape: TurnedRect, by loop: [CGPoint], across: Int = 8) -> CGFloat {
        guard shape.degrees != 0 else { return coverage(of: shape.rect, by: loop, across: across) }
        guard let bounds = bounds(of: loop), bounds.intersects(shape.bounds) else { return 0 }
        let rect = shape.rect
        let corners = shape.corners
        var samples = corners
        for row in 0..<across {
            for column in 0..<across {
                let point = CGPoint(
                    x: rect.minX + rect.width * (CGFloat(column) + 0.5) / CGFloat(across),
                    y: rect.minY + rect.height * (CGFloat(row) + 0.5) / CGFloat(across)
                )
                samples.append(Rotation.rotate(point, about: shape.centre, by: shape.degrees))
            }
        }
        let inside = samples.map { contains(loop, $0) }
        if inside.allSatisfy(\.self) { return 1 }
        if !inside.contains(true) { return 0 }
        return CGFloat(inside.dropFirst(corners.count).filter(\.self).count) / CGFloat(across * across)
    }

    static func coverage(of points: [CGPoint], by loop: [CGPoint]) -> CGFloat {
        guard !points.isEmpty, bounds(of: loop) != nil else { return 0 }
        return CGFloat(points.filter { contains(loop, $0) }.count) / CGFloat(points.count)
    }
}

extension DesignStore {
    func things(enclosedBy loop: [CGPoint]) -> [CanvasSelection] {
        guard let bounds = Enclosure.bounds(of: loop) else { return [] }
        let tree = tree
        var found: [CanvasSelection] = []

        func isPicked(_ node: LayerNode, _ placed: TreeIndex.OwnSpace.Placed, _ placement: Placement) -> Bool {
            guard !node.isLocked, !node.isHidden else { return false }
            let shape = TurnedRect(rect: placement.canvasRect(for: placed.frame), degrees: Rotation.kept(placed.degrees) ?? 0)
            guard shape.bounds.intersects(bounds) else { return false }
            if node.kind == .drawing {
                let ink = Self.inkPoints(of: node).map(placement.canvasPoint(for:))
                if !ink.isEmpty { return Enclosure.coverage(of: ink, by: loop) >= Enclosure.share }
            }
            return Enclosure.coverage(of: shape, by: loop) >= Enclosure.share
        }

        var open: [TreeScreen] = []
        for screen in tree.screens {
            let frame = screen.canvasFrame(on: tree.device(of: screen))
            if screen.isLocked != true, Enclosure.coverage(of: frame, by: loop, across: 32) >= Enclosure.screenShare {
                found.append(.screen(screen.id))
            } else {
                open.append(screen)
            }
        }
        for screen in open {
            let placement = screen.placement, root = TreeIndex.OwnSpace.host.placing(screen.root).space
            for node in screen.root.children where isPicked(node, root.placing(node), placement) {
                found.append(.element(NodeRef(host: .screen(screen.id), node: node.id)))
            }
        }
        for node in tree.canvas {
            let placement = Placement(origin: .zero, scale: node.scale.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1)
            guard isPicked(node, TreeIndex.OwnSpace.host.placing(node), placement) else { continue }
            found.append(.element(NodeRef(host: .canvas, node: node.id)))
        }
        return found
    }

    private static func inkPoints(of node: LayerNode) -> [CGPoint] {
        node.canvasStrokes.flatMap { stroke in
            stroke.path.interpolatedPoints(by: .distance(3)).map { $0.location.applying(stroke.transform) }
        }
    }
}
