import CoreGraphics
import Foundation

struct TreeRecords {
    enum Parent: Hashable, Sendable {
        case node(UUID)
        case canvas
    }

    struct Space: Equatable {
        var toHost: CGAffineTransform
        var scale: CGFloat
        var degrees: Double

        static let screen = Space(toHost: .identity, scale: 1, degrees: 0)

        static func canvas(scale: CGFloat?) -> Space {
            let scale = scale.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1
            return Space(toHost: CGAffineTransform(scaleX: scale, y: scale), scale: scale, degrees: 0)
        }

        func inside(_ node: LayerNode) -> Space {
            Space(toHost: node.transformToParent.concatenating(toHost), scale: scale, degrees: degrees + Self.degrees(of: node))
        }

        func pose(of node: LayerNode) -> TurnedRect {
            let centre = CGPoint(x: node.frame.width / 2, y: node.frame.height / 2)
                .applying(node.transformToParent.concatenating(toHost))
            let size = CGSize(width: node.frame.width * scale, height: node.frame.height * scale)
            let rect = CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
            return TurnedRect(rect: rect, degrees: degrees + Self.degrees(of: node))
        }

        func place(_ node: inout LayerNode, at pose: TurnedRect) {
            let centre = pose.centre.applying(toHost.inverted())
            let size = CGSize(width: pose.rect.width / scale, height: pose.rect.height / scale)
            node.frame = CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
            node.rotation = Rotation.kept(pose.degrees - degrees)
        }

        private static func degrees(of node: LayerNode) -> Double {
            node.rotation.flatMap { $0.isFinite ? $0 : nil } ?? 0
        }
    }

    struct Placing: Equatable {
        var origin: CGPoint
        var scale: CGFloat

        static let canvas = Placing(origin: .zero, scale: 1)

        init(origin: CGPoint, scale: CGFloat) {
            self.origin = origin
            self.scale = scale
        }

        init(_ screen: TreeScreen) {
            self.init(origin: screen.origin, scale: screen.scale.isFinite && screen.scale > 0 ? screen.scale : 1)
        }

        func toCanvas(_ point: CGPoint) -> CGPoint {
            CGPoint(x: origin.x + point.x * scale, y: origin.y + point.y * scale)
        }

        func fromCanvas(_ point: CGPoint) -> CGPoint {
            CGPoint(x: (point.x - origin.x) / scale, y: (point.y - origin.y) / scale)
        }
    }

    struct Record {
        var node: LayerNode
        var parent: Parent
        let takenFrom: Parent
        let host: TreeIndex.Host
        let pose: TurnedRect
        let canvasCentre: CGPoint
        let space: Space

        init(node: LayerNode, parent: Parent, host: TreeIndex.Host, space: Space, placing: Placing) {
            self.node = node.withoutChildren
            self.parent = parent
            takenFrom = parent
            self.host = host
            pose = space.pose(of: node)
            canvasCentre = placing.toCanvas(pose.centre)
            self.space = space
        }

        var ownSize: CGSize {
            CGSize(width: pose.rect.width / space.scale, height: pose.rect.height / space.scale)
        }

        func isSame(as other: Record) -> Bool {
            parent == other.parent && host == other.host && Posed.isNear(pose, other.pose)
                && node.withoutPlace == other.node.withoutPlace
        }
    }

    struct Passenger {
        var node: LayerNode
        var parent: Parent
        var after: [UUID]
        var isLast = false
        let host: TreeIndex.Host
        let pose: TurnedRect
        let space: Space

        func isSame(as other: Passenger) -> Bool {
            node == other.node && parent == other.parent && host == other.host && pose == other.pose
        }
    }

    struct Posed {
        var pose: TurnedRect
        var host: TreeIndex.Host
        var canvasCentre: CGPoint
        var ownSize: CGSize
        var sources: [Record]

        init(now c: Record, after a: Record, before b: Record) {
            let box = a.host == b.host && Self.isNear(a.pose.rect, b.pose.rect) ? c : b
            let degrees = Self.isNear(a.pose.degrees, b.pose.degrees) ? c.pose.degrees : b.pose.degrees
            self.init(box, degrees: degrees, sources: [c, b])
        }

        init(at record: Record) {
            self.init(record, degrees: record.pose.degrees, sources: [record])
        }

        private init(_ box: Record, degrees: Double, sources: [Record]) {
            pose = TurnedRect(rect: box.pose.rect, degrees: degrees)
            host = box.host
            canvasCentre = box.canvasCentre
            ownSize = box.ownSize
            let pose = pose
            self.sources = sources.filter { $0.host == box.host && Self.isNear($0.pose, pose) }
        }

        func place(_ node: inout LayerNode, in space: Space, on landing: TreeIndex.Host, placedBy placing: Placing?) {
            guard landing != host, let placing else {
                space.place(&node, at: pose)
                return
            }
            let centre = placing.fromCanvas(canvasCentre)
            let size = CGSize(width: ownSize.width * space.scale, height: ownSize.height * space.scale)
            let rect = CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
            space.place(&node, at: TurnedRect(rect: rect, degrees: pose.degrees))
        }

        private static let tolerance = 1e-6

        static func isNear(_ a: TurnedRect, _ b: TurnedRect) -> Bool {
            isNear(a.rect, b.rect) && isNear(a.degrees, b.degrees)
        }

        private static func isNear(_ a: CGRect, _ b: CGRect) -> Bool {
            abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
                && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
        }

        private static func isNear(_ a: Double, _ b: Double) -> Bool {
            let apart = abs((a - b).truncatingRemainder(dividingBy: 360))
            return min(apart, 360 - apart) <= tolerance
        }
    }

    var screens: [TreeScreen] = []
    var records: [UUID: Record] = [:]
    private(set) var order: [UUID] = []
    private var ordered: Set<UUID> = []
    var lists: [Parent: [UUID]] = [:]
    private(set) var passengers: [Passenger] = []
    private(set) var shared: Set<UUID> = []
    private var whole: [TreeScreen.ID: TreeScreen] = [:]
    private var wholeCanvas: [LayerNode]?
    private var rootIDs: Set<UUID> = []
    private var seen: Set<UUID> = []
    private var landings: [UUID: UUID?] = [:]

    init(_ content: TreeContent, leavingWhole untouched: Set<TreeIndex.Host> = []) {
        rootIDs = Set(content.screens.map(\.root.id))
        for screen in content.screens where !seen.insert(screen.root.id).inserted { shared.insert(screen.root.id) }
        for screen in content.screens {
            screens.append(screen.withoutRootChildren)
            if untouched.contains(.screen(screen.id)) {
                whole[screen.id] = screen
                continue
            }
            add(screen.root.children, to: .node(screen.root.id), on: .screen(screen.id), in: Space.screen.inside(screen.root),
                placedBy: Placing(screen))
        }
        if untouched.contains(.canvas) {
            wholeCanvas = content.canvas
        } else {
            add(content.canvas, to: .canvas, on: .canvas, in: nil, placedBy: .canvas)
        }
    }

    private mutating func add(_ nodes: [LayerNode], to parent: Parent, on host: TreeIndex.Host, in space: Space?, placedBy placing: Placing) {
        var list: [UUID] = []
        for node in nodes {
            let space = space ?? .canvas(scale: node.scale)
            if !seen.insert(node.id).inserted { shared.insert(node.id) }
            guard records[node.id] == nil, !rootIDs.contains(node.id) else {
                passengers.append(Passenger(node: node, parent: parent, after: list.reversed(), host: host,
                                            pose: space.pose(of: node), space: space))
                meet(node.children)
                continue
            }
            records[node.id] = Record(node: node, parent: parent, host: host, space: space, placing: placing)
            order.append(node.id)
            ordered.insert(node.id)
            list.append(node.id)
            add(node.children, to: .node(node.id), on: host, in: space.inside(node), placedBy: placing)
        }
        if !list.isEmpty { lists[parent, default: []] += list }
    }

    private mutating func meet(_ nodes: [LayerNode]) {
        for node in nodes {
            if !seen.insert(node.id).inserted { shared.insert(node.id) }
            meet(node.children)
        }
    }

    static func hosts(alikeIn contents: [TreeContent]) -> Set<TreeIndex.Host> {
        guard let first = contents.first else { return [] }
        let byID = contents.map { Dictionary($0.screens.map { ($0.id, [$0]) }, uniquingKeysWith: +) }
        var hosts = Set(first.screens.filter { screen in byID.allSatisfy { $0[screen.id] == [screen] } }.map { TreeIndex.Host.screen($0.id) })
        if contents.allSatisfy({ $0.canvas == first.canvas }) { hosts.insert(.canvas) }
        return hosts
    }

    static func moved<ID: Hashable>(from before: [ID], to after: [ID]) -> Set<ID> {
        let inBefore = Set(before), inAfter = Set(after)
        let stayedBefore = before.filter(inAfter.contains)
        let stayedAfter = after.filter(inBefore.contains)
        guard stayedBefore != stayedAfter else { return [] }
        func predecessors(_ order: [ID]) -> [ID: ID] {
            Dictionary(zip(order.dropFirst(), order), uniquingKeysWith: { first, _ in first })
        }
        let was = predecessors(stayedBefore), now = predecessors(stayedAfter)
        return Set(stayedBefore.filter { was[$0] != now[$0] })
    }

    func holds(_ parent: Parent) -> Bool {
        switch parent {
        case .canvas: true
        case .node(let id): records[id] != nil || screens.contains { $0.root.id == id }
        }
    }

    func isEmpty(_ parent: Parent) -> Bool {
        (lists[parent]?.isEmpty ?? true) && !passengers.contains { $0.parent == parent }
    }

    func isWithin(_ parent: Parent, of id: UUID) -> Bool {
        var next = parent, seen: Set<UUID> = []
        while case .node(let current) = next, seen.insert(current).inserted {
            if current == id { return true }
            guard let record = records[current] else { return false }
            next = record.parent
        }
        return false
    }

    func index(of id: UUID) -> Int {
        guard let parent = records[id]?.parent else { return 0 }
        return lists[parent]?.firstIndex(of: id) ?? 0
    }

    mutating func restore(_ record: Record, id: UUID) {
        if ordered.insert(id).inserted { order.append(id) }
        records[id] = record
    }

    mutating func take(_ id: UUID) {
        guard let parent = records[id]?.parent else { return }
        lists[parent]?.removeAll { $0 == id }
        records[id] = nil
    }

    mutating func put(_ record: Record, id: UUID, at index: Int) {
        restore(record, id: id)
        var list = lists[record.parent] ?? []
        list.insert(id, at: min(index, list.count))
        lists[record.parent] = list
    }

    mutating func takeOutOrphans(placedFrom now: TreeRecords, else was: TreeRecords, posed: inout [UUID: Posed],
                                 in content: TreeContent, else previous: TreeContent) -> [UUID] {
        var orphans: [UUID] = [], taken: Set<UUID> = []
        func takeOut(_ id: UUID) {
            guard var record = records[id], taken.insert(id).inserted else { return }
            let isNow = now.records[id] != nil
            if let source = now.records[id] ?? was.records[id] {
                Self.land(&record.node, from: source.host, at: source.pose, in: source.space, placedBy: isNow ? content : previous)
            }
            record.parent = .canvas
            records[id] = record
            posed[id] = nil
            landings[id] = nil
            orphans.append(id)
        }

        for id in order {
            guard let record = records[id], !holds(record.parent) else { continue }
            if let found = nearestAncestorHere(of: id, as: now.records[id] != nil ? now : was), found.parent != .canvas {
                posed[id] = posed[id] ?? Posed(at: record)
                records[id]?.parent = found.parent
                landings[id] = found.outOf
            } else {
                takeOut(id)
            }
        }
        var settled: Set<UUID> = []
        var beforeOrder: [UUID: Int]?
        for id in order where records[id] != nil && !settled.contains(id) {
            var path: [UUID] = [], onPath: Set<UUID> = []
            var next: UUID? = id
            while let current = next, !settled.contains(current) {
                if onPath.contains(current) {
                    if beforeOrder == nil {
                        beforeOrder = Dictionary(was.order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
                    }
                    let loop = path.drop { $0 != current }
                    if let latest = loop.max(by: { (beforeOrder?[$0] ?? -1) < (beforeOrder?[$1] ?? -1) }) { takeOut(latest) }
                    break
                }
                onPath.insert(current)
                path.append(current)
                guard case .node(let parent)? = records[current]?.parent, records[parent] != nil else { break }
                next = parent
            }
            settled.formUnion(path)
        }

        for index in passengers.indices where !holds(passengers[index].parent) {
            let passenger = passengers[index]
            Self.land(&passengers[index].node, from: passenger.host, at: passenger.pose, in: passenger.space, placedBy: content)
            passengers[index].parent = .canvas
            passengers[index].after = []
            passengers[index].isLast = true
        }
        return orphans
    }

    private func nearestAncestorHere(of id: UUID, as side: TreeRecords) -> (parent: Parent, outOf: UUID?)? {
        var next = side.records[id]?.parent, outOf: UUID?
        var seen: Set<UUID> = [id]
        while let parent = next {
            if holds(parent), !isWithin(parent, of: id) { return (parent, outOf) }
            guard case .node(let ancestor) = parent, seen.insert(ancestor).inserted, let record = side.records[ancestor] else { return nil }
            outOf = ancestor
            next = record.parent
        }
        return nil
    }

    private static func land(_ node: inout LayerNode, from host: TreeIndex.Host, at pose: TurnedRect, in space: Space,
                             placedBy content: TreeContent) {
        switch host {
        case .screen(let screenID):
            let screen = content.screens.first { $0.id == screenID }
            let scale = screen.flatMap { $0.scale.isFinite && $0.scale > 0 ? $0.scale : nil } ?? 1
            let origin = screen?.origin ?? .zero
            node.frame = pose.rect.offsetBy(dx: origin.x / scale, dy: origin.y / scale)
            node.scale = scale
        case .canvas:
            let scale = space.scale, rect = pose.rect
            node.frame = CGRect(x: rect.minX / scale, y: rect.minY / scale, width: rect.width / scale, height: rect.height / scale)
            node.scale = scale
        }
        node.rotation = Rotation.kept(pose.degrees)
    }

    mutating func putInOrder(after left: TreeRecords, before was: TreeRecords, orphans: [UUID], leaving shared: Set<UUID>) {
        let away = Set(orphans)
        var result: [Parent: [UUID]] = [:]
        for (parent, ids) in lists {
            let kept = ids.filter { records[$0]?.parent == parent && !away.contains($0) }
            if !kept.isEmpty { result[parent] = kept }
        }
        for (parent, beforeList) in was.lists {
            let moved = Self.moved(from: beforeList, to: left.lists[parent] ?? [])
            var list = result[parent] ?? []
            var inList = Set(list)
            for (index, id) in beforeList.enumerated()
            where records[id]?.parent == parent && !away.contains(id) && !shared.contains(id) {
                let isThere = inList.contains(id)
                guard !isThere || moved.contains(id) else { continue }
                if isThere, let at = list.firstIndex(of: id) { list.remove(at: at) }
                var place = 0
                for earlier in beforeList[..<index].reversed() where inList.contains(earlier) {
                    if let found = list.firstIndex(of: earlier) {
                        place = found + 1
                        break
                    }
                }
                list.insert(id, at: place)
                inList.insert(id)
            }
            if !list.isEmpty { result[parent] = list }
        }
        var lastIn: [UUID: UUID] = [:]
        for id in order {
            guard let outOf = landings[id], let parent = records[id]?.parent, !away.contains(id) else { continue }
            var list = result[parent] ?? []
            guard !list.contains(id) else { continue }
            var place = list.count
            if let outOf, let earlier = lastIn[outOf], let at = list.firstIndex(of: earlier) {
                place = at + 1
            } else if let outOf, let held = lists[parent], let at = held.firstIndex(of: outOf) {
                place = 0
                for earlier in held[..<at].reversed() {
                    if let found = list.firstIndex(of: earlier) {
                        place = found + 1
                        break
                    }
                }
            }
            list.insert(id, at: place)
            result[parent] = list
            if let outOf { lastIn[outOf] = id }
        }
        if !orphans.isEmpty { result[.canvas, default: []] += orphans }
        lists = result
    }

    func rebuild(into content: inout TreeContent, posed: [UUID: Posed]) {
        enum Entry: Equatable {
            case record(UUID), passenger(after: UUID?), last

            var record: UUID? {
                guard case .record(let id) = self else { return nil }
                return id
            }
        }
        let riders = Dictionary(grouping: passengers, by: \.parent)
        let placings = Dictionary(screens.map { (TreeIndex.Host.screen($0.id), Placing($0)) }, uniquingKeysWith: { first, _ in first })
        var built: Set<UUID> = []

        func children(of parent: Parent, in space: Space?, on host: TreeIndex.Host) -> [LayerNode] {
            var nodes: [LayerNode] = [], entries: [Entry] = []
            for id in lists[parent] ?? [] {
                guard let node = build(id, under: parent, in: space ?? .canvas(scale: records[id]?.node.scale), on: host) else { continue }
                nodes.append(node)
                entries.append(.record(id))
            }
            let present = Set(entries.compactMap(\.record))
            for passenger in riders[parent] ?? [] {
                if passenger.isLast {
                    nodes.append(passenger.node)
                    entries.append(.last)
                    continue
                }
                let anchor = passenger.after.first(where: present.contains)
                var at = anchor.flatMap { entries.firstIndex(of: .record($0)) }.map { $0 + 1 } ?? 0
                while at < entries.count, entries[at] == .passenger(after: anchor) { at += 1 }
                nodes.insert(passenger.node, at: at)
                entries.insert(.passenger(after: anchor), at: at)
            }
            return nodes
        }

        func build(_ id: UUID, under parent: Parent, in space: Space, on host: TreeIndex.Host) -> LayerNode? {
            guard let record = records[id], built.insert(id).inserted else { return nil }
            var node = record.node
            let placing = host == .canvas ? Placing.canvas : placings[host]
            if let posed = posed[id] {
                if let source = posed.sources.first(where: { $0.parent == parent && $0.space == space }) {
                    node.frame = source.node.frame
                    node.rotation = source.node.rotation
                } else {
                    posed.place(&node, in: space, on: host, placedBy: placing)
                }
            } else if record.parent == record.takenFrom, record.space != space || record.host != host {
                Posed(at: record).place(&node, in: space, on: host, placedBy: placing)
            }
            if record.takenFrom == .canvas, parent != .canvas { node.scale = nil }
            node.children = children(of: .node(id), in: space.inside(node), on: host)
            return node
        }

        content.screens = screens.map { screen in
            var screen = screen
            if let whole = whole[screen.id] {
                screen.root.children = whole.root.children
            } else {
                screen.root.children = children(of: .node(screen.root.id), in: Space.screen.inside(screen.root), on: .screen(screen.id))
            }
            return screen
        }
        content.canvas = (wholeCanvas ?? []) + children(of: .canvas, in: nil, on: .canvas)
    }
}

private extension LayerNode {
    var withoutPlace: LayerNode {
        var node = self
        node.frame = .zero
        node.rotation = nil
        return node
    }
}
