import CoreGraphics
import Foundation
import PencilKit

struct DrawingSync {
    struct Changes: Equatable {
        var drawings: [LayerNode] = []
        var removed: Set<LayerNode.ID> = []

        var isEmpty: Bool { drawings.isEmpty && removed.isEmpty }

        func apply(to content: inout TreeContent) {
            let gone = removed
            if !gone.isEmpty { content.canvas.removeAll { gone.contains($0.id) } }
            for drawing in drawings {
                if let index = content.canvas.firstIndex(where: { $0.id == drawing.id }) {
                    content.canvas[index].frame = drawing.frame
                    content.canvas[index].content.ink = drawing.content.ink
                } else {
                    var added = drawing
                    added.scale = 1
                    content.canvas.append(added)
                }
            }
        }
    }

    private struct Shown: Equatable {
        var frame: CGRect
        var ink: Data?
        var rotation: Double
    }

    private struct Mark: Equatable {
        var key: Double
        var transform: CGAffineTransform
        var points: Int
    }

    private var owner: [Double: LayerNode.ID] = [:]
    private var shown: [LayerNode.ID: Shown] = [:]
    private var marks: [LayerNode.ID: [Mark]] = [:]

    static func onCanvas(_ content: TreeContent) -> [LayerNode] {
        content.canvas.filter { $0.kind == .drawing && !$0.isLocked && !$0.isHidden }
    }

    private static func mark(_ stroke: PKStroke) -> Mark {
        Mark(key: stroke.key, transform: stroke.transform, points: stroke.path.count)
    }

    func drawing(owning key: Double) -> LayerNode.ID? {
        owner[key]
    }

    mutating func strokes(showing content: TreeContent, on current: [PKStroke]) -> [PKStroke]? {
        strokes(showing: content, reading: { current })
    }

    mutating func strokes(showing content: TreeContent, reading current: () -> [PKStroke]) -> [PKStroke]? {
        let drawings = Self.onCanvas(content)
        let wanted = Dictionary(uniqueKeysWithValues: drawings.map { ($0.id, Shown(frame: $0.frame, ink: $0.content.ink, rotation: $0.resolvedRotation)) })
        guard wanted != shown else { return nil }
        let current = current()

        let held = Dictionary(current.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        var placed: [Double: PKStroke] = [:]
        var order: [Double] = []
        let wasShown = shown
        let hadMarks = marks
        owner = [:]
        marks = [:]
        for drawing in drawings {
            if wasShown[drawing.id] == wanted[drawing.id], let kept = hadMarks[drawing.id],
               let strokes = Self.strokes(kept, in: held) {
                for stroke in strokes {
                    placed[stroke.key] = stroke
                    order.append(stroke.key)
                    owner[stroke.key] = drawing.id
                }
                marks[drawing.id] = kept
                continue
            }
            var drawingMarks: [Mark] = []
            for stroke in drawing.canvasStrokes {
                let kept = held[stroke.key].flatMap { $0.transform.isClose(to: stroke.transform) ? $0 : nil }
                    ?? PKStroke(ink: stroke.ink, path: stroke.path, transform: stroke.transform, mask: stroke.mask)
                placed[kept.key] = kept
                order.append(kept.key)
                owner[kept.key] = drawing.id
                drawingMarks.append(Self.mark(kept))
            }
            marks[drawing.id] = drawingMarks
        }
        shown = wanted
        let staying = current.compactMap { placed[$0.key] }
        let stayingKeys = Set(staying.map(\.key))
        return staying + order.filter { !stayingKeys.contains($0) }.compactMap { placed[$0] }
    }

    private static func strokes(_ marks: [Mark], in held: [Double: PKStroke]) -> [PKStroke]? {
        var strokes: [PKStroke] = []
        strokes.reserveCapacity(marks.count)
        for mark in marks {
            guard let stroke = held[mark.key], Self.mark(stroke) == mark else { return nil }
            strokes.append(stroke)
        }
        return strokes
    }

    mutating func changes(for strokes: [PKStroke], in content: TreeContent, reach: CGFloat = InkGeometry.reach) -> Changes {
        let existing = Dictionary(uniqueKeysWithValues: Self.onCanvas(content).map { ($0.id, $0) })
        var members: [LayerNode.ID: [PKStroke]] = [:]
        var order: [LayerNode.ID] = []
        var strays: [PKStroke] = []

        for stroke in strokes {
            if let id = owner[stroke.key], existing[id] != nil {
                if members[id] == nil { order.append(id) }
                members[id, default: []].append(stroke)
            } else {
                strays.append(stroke)
            }
        }
        for stroke in strays {
            let near = stroke.renderBounds.insetBy(dx: -reach, dy: -reach)
            let touched = order.last { id in members[id]?.contains { $0.renderBounds.intersects(near) } == true }
            let id = touched ?? UUID()
            if members[id] == nil { order.append(id) }
            members[id, default: []].append(stroke)
        }

        var changes = Changes()
        owner = [:]
        var nowShown: [LayerNode.ID: Shown] = [:]
        var nowMarks: [LayerNode.ID: [Mark]] = [:]
        for id in order {
            guard let strokes = members[id] else { continue }
            for stroke in strokes { owner[stroke.key] = id }
            let strokeMarks = strokes.map(Self.mark)
            nowMarks[id] = strokeMarks
            if let known = existing[id], marks[id] == strokeMarks,
                shown[id] == Shown(frame: known.frame, ink: known.content.ink, rotation: known.resolvedRotation) {
                nowShown[id] = shown[id]
                continue
            }
            let drawn: LayerNode?
            let lies = existing[id].map { known in shown[id] ?? Shown(frame: known.frame, ink: known.content.ink, rotation: known.resolvedRotation) }
            if let lies, lies.rotation != 0 {
                drawn = LayerNode.drawing(strokes, id: id, keepingTurn: lies.rotation, about: CGPoint(x: lies.frame.midX, y: lies.frame.midY))
            } else {
                drawn = LayerNode.drawing(strokes, id: id)
            }
            guard let drawn else { continue }
            nowShown[id] = Shown(frame: drawn.frame, ink: drawn.content.ink, rotation: drawn.resolvedRotation)
            if let known = existing[id], known.frame == drawn.frame, known.content.ink == drawn.content.ink { continue }
            changes.drawings.append(drawn)
        }
        changes.removed = Set(existing.keys).subtracting(order)
        shown = nowShown
        marks = nowMarks
        return changes
    }
}

private extension CGAffineTransform {
    func isClose(to other: CGAffineTransform) -> Bool {
        abs(a - other.a) < 1e-6 && abs(b - other.b) < 1e-6 && abs(c - other.c) < 1e-6 && abs(d - other.d) < 1e-6
            && abs(tx - other.tx) < 1e-3 && abs(ty - other.ty) < 1e-3
    }
}
