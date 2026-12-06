import CoreGraphics
import Foundation
import os
import PencilKit

extension PKStroke {
    var key: Double {
        path.creationDate.timeIntervalSinceReferenceDate
    }
}

enum DrawingInk {
    static func canvasStrokes(id: UUID, ink: Data?, frame: CGRect, rotation: Double) -> [PKStroke] {
        guard let ink, let drawing = DecodedInk.drawing(id, ink: ink), !drawing.strokes.isEmpty else { return [] }
        let natural = drawing.bounds
        func stretch(_ now: CGFloat, _ then: CGFloat) -> CGFloat {
            then > 0.5 && abs(now - then) > 0.01 ? now / then : 1
        }
        let place = CGAffineTransform(translationX: -natural.minX, y: -natural.minY)
            .concatenating(CGAffineTransform(scaleX: stretch(frame.width, natural.width), y: stretch(frame.height, natural.height)))
            .concatenating(CGAffineTransform(translationX: frame.minX, y: frame.minY))
            .concatenating(turn(rotation, about: CGPoint(x: frame.midX, y: frame.midY)))
        return drawing.strokes.map { stroke in
            var placed = stroke
            placed.transform = stroke.transform.concatenating(place)
            return placed
        }
    }

    static func parts(of strokes: [PKStroke]) -> (frame: CGRect, ink: Data)? {
        guard let area = InkGeometry.bounds(of: strokes) else { return nil }
        return (area, InkGeometry.data(for: strokes, measuredFrom: area.origin))
    }

    static func parts(of strokes: [PKStroke], keepingTurn degrees: Double, about centre: CGPoint) -> (frame: CGRect, ink: Data)? {
        let back = turn(-degrees, about: centre)
        let unturned = strokes.map { stroke -> PKStroke in
            var upright = stroke
            upright.transform = stroke.transform.concatenating(back)
            return upright
        }
        guard let area = InkGeometry.bounds(of: unturned) else { return nil }
        let middle = CGPoint(x: area.midX, y: area.midY)
        let turned = Rotation.rotate(middle, about: centre, by: degrees)
        let shift = CGPoint(x: turned.x - middle.x, y: turned.y - middle.y)
        return (area.offsetBy(dx: shift.x, dy: shift.y), InkGeometry.data(for: unturned, measuredFrom: area.origin))
    }
}

extension LayerNode {
    static func drawing(_ strokes: [PKStroke], id: UUID = UUID()) -> LayerNode? {
        guard let parts = DrawingInk.parts(of: strokes) else { return nil }
        var node = LayerNode(kind: .drawing)
        node.id = id
        node.frame = parts.frame
        node.content.ink = parts.ink
        return node
    }

    static func drawing(_ strokes: [PKStroke], id: UUID, keepingTurn degrees: Double, about centre: CGPoint) -> LayerNode? {
        guard let parts = DrawingInk.parts(of: strokes, keepingTurn: degrees, about: centre) else { return nil }
        var node = LayerNode(kind: .drawing)
        node.id = id
        node.frame = parts.frame
        node.content.ink = parts.ink
        node.rotation = Rotation.kept(degrees)
        return node
    }

    var resolvedRotation: Double { rotation ?? 0 }

    var canvasStrokes: [PKStroke] {
        guard kind == .drawing else { return [] }
        return DrawingInk.canvasStrokes(id: id, ink: content.ink, frame: frame, rotation: resolvedRotation)
    }

    var sketchStrokes: [SketchStroke] {
        canvasStrokes.map { stroke in
            SketchStroke(
                key: stroke.key,
                points: stroke.path.interpolatedPoints(by: .distance(3)).map { $0.location.applying(stroke.transform) }
            )
        }
    }

    func withStrokesOfItsOwn() -> LayerNode {
        guard kind == .drawing, let ink = content.ink, let own = InkGeometry.strokesOfTheirOwn(ink) else { return self }
        var copy = self
        copy.content.ink = own
        return copy
    }
}

private func turn(_ degrees: Double, about centre: CGPoint) -> CGAffineTransform {
    let radians = degrees * .pi / 180
    return CGAffineTransform(translationX: -centre.x, y: -centre.y)
        .concatenating(CGAffineTransform(rotationAngle: radians))
        .concatenating(CGAffineTransform(translationX: centre.x, y: centre.y))
}

enum DecodedInk {
    struct Drawing {
        var strokes: [PKStroke]
        var bounds: CGRect
    }

    private struct Entry {
        var ink: Data
        var drawing: Drawing
    }

    private static let capacity = 256
    private static let cache = OSAllocatedUnfairLock<[UUID: Entry]>(uncheckedState: [:])

    static func drawing(_ id: UUID, ink: Data) -> Drawing? {
        if let kept = cache.withLockUnchecked({ $0[id] }), kept.ink == ink { return kept.drawing }
        guard let decoded = try? PKDrawing(data: ink) else { return nil }
        let drawing = Drawing(strokes: decoded.strokes, bounds: decoded.bounds)
        cache.withLockUnchecked { cache in
            if cache.count >= capacity { cache.removeAll(keepingCapacity: true) }
            cache[id] = Entry(ink: ink, drawing: drawing)
        }
        return drawing
    }
}

enum InkGeometry {
    static let reach: CGFloat = 14

    private static let lastStrokeDate = OSAllocatedUnfairLock(initialState: Date.distantPast)

    static func newStrokeDate() -> Date {
        lastStrokeDate.withLock { last in
            let date = max(Date(), last.addingTimeInterval(0.001))
            last = date
            return date
        }
    }

    static func strokesOfTheirOwn(_ ink: Data) -> Data? {
        guard let drawing = try? PKDrawing(data: ink) else { return nil }
        let strokes = drawing.strokes.map { stroke in
            PKStroke(
                ink: stroke.ink,
                path: PKStrokePath(controlPoints: Array(stroke.path), creationDate: newStrokeDate()),
                transform: stroke.transform, mask: stroke.mask
            )
        }
        return PKDrawing(strokes: strokes).dataRepresentation()
    }

    static func bounds(of strokes: [PKStroke]) -> CGRect? {
        let rects = strokes.map(\.renderBounds)
        return rects.dropFirst().reduce(rects.first) { $0?.union($1) }
    }

    static func data(for strokes: [PKStroke], measuredFrom origin: CGPoint) -> Data {
        let move = CGAffineTransform(translationX: -origin.x, y: -origin.y)
        let local = strokes.map { stroke in
            var moved = stroke
            moved.transform = stroke.transform.concatenating(move)
            return moved
        }
        return PKDrawing(strokes: local).dataRepresentation()
    }

    static func groups(_ strokes: [PKStroke], reach: CGFloat = InkGeometry.reach) -> [[PKStroke]] {
        let outlines = strokes.enumerated().map { index, stroke in
            let bounds = stroke.renderBounds
            return SketchStroke(key: Double(index), points: [bounds.origin, CGPoint(x: bounds.maxX, y: bounds.maxY)])
        }
        return SketchAnalyzer.cluster(outlines, reach: reach).map { group in
            group.map { Int($0.key) }.sorted().map { strokes[$0] }
        }
    }
}

extension TreeContent {
    var visibleInk: PKDrawing {
        PKDrawing(strokes: canvas.filter { $0.kind == .drawing && !$0.isHidden }.flatMap(\.canvasStrokes))
    }
}

extension TreeContent {
    mutating func adopt(_ ink: PKDrawing) {
        for strokes in InkGeometry.groups(ink.strokes) {
            guard var drawing = LayerNode.drawing(strokes) else { continue }
            drawing.scale = 1
            canvas.append(drawing)
        }
    }
}
