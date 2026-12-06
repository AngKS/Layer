import CoreGraphics
import Foundation

struct TurnSession: Equatable {
    struct Pose: Equatable, Sendable {
        var centre: CGPoint
        var degrees: Double
    }

    struct Part: Equatable, Sendable {
        var id: UUID
        var base: Pose
        var turnsInPlace: Bool
    }

    struct Start: Equatable, Sendable {
        var frame: CGRect
        var rotation: Double?
        var parentSpace: TreeIndex.OwnSpace
    }

    let selection: CanvasSelection
    var pivot: CGPoint
    var outline: TurnedRect
    var turned: Double = 0
    var parts: [Part]
    private(set) var held: Set<UUID>
    private(set) var starts: [UUID: Start]
    private(set) var expected: [UUID: Pose]

    @MainActor
    static func form(for selection: CanvasSelection, in store: DesignStore) -> TurnSession? {
        #if DEBUG
        CanvasWork.turnSessionsFormed += 1
        #endif
        var parts: [Part] = []
        var held: Set<UUID> = []
        var starts: [UUID: Start] = [:]
        var shapes: [TurnedRect] = []
        for thing in store.things(in: selection) {
            guard case .element(let ref) = thing else { return nil }
            guard let placed = store.placed(ref) else { continue }
            let shape = placed.canvasShape
            shapes.append(shape)
            guard !placed.isLocked else {
                held.insert(ref.node)
                continue
            }
            parts.append(Part(id: ref.node, base: Pose(centre: shape.centre, degrees: placed.degrees), turnsInPlace: placed.isLaidOut))
            if let parentSpace = store.index.posed(ref.node, in: store.tree)?.parentSpace {
                starts[ref.node] = Start(frame: placed.node.frame, rotation: placed.node.rotation, parentSpace: parentSpace)
            }
        }
        let angles = Set(shapes.map(\.degrees))
        let shared = angles.count == 1 ? angles.first! : 0
        let enclosing = shapes.count == 1 && shapes[0].degrees == shared ? shapes.first : TurnedRect.enclosing(shapes, at: shared)
        guard let outline = enclosing else { return nil }
        var session = TurnSession(selection: selection, pivot: outline.centre, outline: outline, parts: parts, held: held,
                                  starts: starts, expected: [:])
        session.expect(store)
        return session
    }

    func placed(turnedBy degrees: Double) -> [UUID: Pose] {
        let isBack = Rotation.normalized(degrees) == 0
        var placed: [UUID: Pose] = [:]
        for part in parts {
            if isBack {
                placed[part.id] = part.base
                continue
            }
            let centre = part.turnsInPlace ? part.base.centre : Rotation.rotate(part.base.centre, about: pivot, by: degrees)
            placed[part.id] = Pose(centre: centre, degrees: part.base.degrees + degrees)
        }
        return placed
    }

    func startsPutBack(turnedBy degrees: Double) -> [UUID: Start] {
        Rotation.normalized(degrees) == 0 ? starts : [:]
    }

    @MainActor
    func matches(_ store: DesignStore) -> Bool {
        for part in parts {
            guard let placed = store.placed(part.id), !placed.isLocked, Self.pose(of: placed) == expected[part.id] else { return false }
        }
        return held.allSatisfy { store.placed($0)?.isLocked == true }
    }

    @MainActor
    mutating func expect(_ store: DesignStore) {
        expected = [:]
        for index in parts.indices {
            guard let placed = store.placed(parts[index].id) else { continue }
            expected[parts[index].id] = Self.pose(of: placed)
            parts[index].turnsInPlace = placed.isLaidOut
        }
    }

    mutating func translate(by canvasDelta: CGSize) {
        pivot = CGPoint(x: pivot.x + canvasDelta.width, y: pivot.y + canvasDelta.height)
        outline.rect = outline.rect.offsetBy(dx: canvasDelta.width, dy: canvasDelta.height)
        for index in parts.indices {
            let centre = parts[index].base.centre
            parts[index].base.centre = CGPoint(x: centre.x + canvasDelta.width, y: centre.y + canvasDelta.height)
        }
        starts = [:]
    }

    @MainActor
    func rehosted(as selection: CanvasSelection, in store: DesignStore) -> TurnSession? {
        var ids: Set<UUID> = []
        for thing in selection.things {
            guard case .element(let ref) = thing else { return nil }
            ids.insert(ref.node)
        }
        guard ids == Set(parts.map(\.id)).union(held) else { return nil }
        var session = TurnSession(selection: selection, pivot: pivot, outline: outline, turned: turned, parts: parts, held: held,
                                  starts: starts, expected: expected)
        let isTurned = Rotation.normalized(turned) != 0
        for index in session.parts.indices {
            let id = session.parts[index].id
            guard let placed = store.placed(id) else { return nil }
            let now = Self.pose(of: placed)
            guard now != expected[id] else { continue }
            var base = now
            if isTurned {
                if !placed.isLaidOut { base.centre = Rotation.rotate(now.centre, about: pivot, by: -turned) }
                base.degrees = now.degrees - turned
            }
            session.parts[index].base = base
            session.starts[id] = nil
        }
        session.expect(store)
        return session
    }

    var shape: TurnedRect {
        TurnedRect(rect: outline.rect, degrees: Rotation.normalized(outline.degrees + turned))
    }

    private static func pose(of placed: PlacedNode) -> Pose {
        Pose(centre: placed.canvasShape.centre, degrees: placed.degrees)
    }
}
