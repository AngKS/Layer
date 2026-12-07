import CoreGraphics
import Foundation

extension Rotation {
    static func rotate(_ point: CGPoint, about centre: CGPoint, by degrees: Double) -> CGPoint {
        let radians = degrees * .pi / 180
        let cosine = cos(radians), sine = sin(radians)
        let dx = point.x - centre.x, dy = point.y - centre.y
        return CGPoint(x: centre.x + dx * cosine - dy * sine, y: centre.y + dx * sine + dy * cosine)
    }
}

struct TurnedRect: Equatable, Sendable {
    var rect: CGRect
    var degrees: Double

    var centre: CGPoint { CGPoint(x: rect.midX, y: rect.midY) }

    var corners: [CGPoint] {
        [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
         CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
            .map { Rotation.rotate($0, about: centre, by: degrees) }
    }

    var bounds: CGRect {
        let points = corners
        let xs = points.map(\.x), ys = points.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    func contains(_ point: CGPoint) -> Bool {
        let back = Rotation.rotate(point, about: centre, by: -degrees)
        return rect.insetBy(dx: -0.001, dy: -0.001).contains(back)
    }

    var down: CGVector {
        let radians = degrees * .pi / 180
        return CGVector(dx: -sin(radians), dy: cos(radians))
    }

    func clipped(to frame: TurnedRect) -> TurnedRect? {
        if corners.allSatisfy(frame.contains) { return self }
        guard let turned = TurnedRect.enclosing([self], at: frame.degrees) else { return nil }
        func straight(_ shape: TurnedRect) -> CGRect {
            let centre = Rotation.rotate(shape.centre, about: .zero, by: -frame.degrees)
            return CGRect(x: centre.x - shape.rect.width / 2, y: centre.y - shape.rect.height / 2,
                          width: shape.rect.width, height: shape.rect.height)
        }
        let common = straight(turned).intersection(straight(frame))
        guard !common.isNull, common.width > 0, common.height > 0 else { return nil }
        let centre = Rotation.rotate(CGPoint(x: common.midX, y: common.midY), about: .zero, by: frame.degrees)
        return TurnedRect(rect: CGRect(x: centre.x - common.width / 2, y: centre.y - common.height / 2,
                                       width: common.width, height: common.height), degrees: frame.degrees)
    }

    static func enclosing(_ shapes: [TurnedRect], at degrees: Double) -> TurnedRect? {
        let points = shapes.flatMap(\.corners)
        guard !points.isEmpty else { return nil }
        let radians = degrees * .pi / 180
        let across = CGVector(dx: cos(radians), dy: sin(radians))
        let downward = CGVector(dx: -sin(radians), dy: cos(radians))
        let acrossValues = points.map { $0.x * across.dx + $0.y * across.dy }
        let downValues = points.map { $0.x * downward.dx + $0.y * downward.dy }
        let minAcross = acrossValues.min()!, maxAcross = acrossValues.max()!
        let minDown = downValues.min()!, maxDown = downValues.max()!
        let midAcross = (minAcross + maxAcross) / 2, midDown = (minDown + maxDown) / 2
        let centre = CGPoint(x: across.dx * midAcross + downward.dx * midDown,
                             y: across.dy * midAcross + downward.dy * midDown)
        let size = CGSize(width: maxAcross - minAcross, height: maxDown - minDown)
        let rect = CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
        return TurnedRect(rect: rect, degrees: degrees)
    }
}
