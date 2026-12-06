import CoreGraphics
import Foundation

struct TreeIndex: Equatable, Sendable {
    enum Host: Hashable, Sendable { case screen(TreeScreen.ID), canvas }

    struct Entry: Equatable, Sendable {
        var host: Host
        var parent: UUID?
        var siblingIndex: Int
        var depth: Int
        var path: [Int]
        var toHost: CGAffineTransform
        var hostShape: TurnedRect
        var isLockedWithAncestors: Bool
        var isHiddenWithAncestors: Bool
    }

    private var entries: [UUID: Entry] = [:]
    private(set) var isClean = true
    private var structures: [Host: Int] = [:]

    var hostsWithStructures: Set<Host> { Set(structures.keys) }

    init(_ content: TreeContent) {
        var count = content.canvas.count + content.screens.count
        for screen in content.screens { count += screen.root.children.count }
        entries.reserveCapacity(count)
        for screen in content.screens {
            walk(screen.root, host: .screen(screen.id), parent: nil, siblingIndex: 0, path: [], in: .top)
        }
        for (index, node) in content.canvas.enumerated() {
            walk(node, host: .canvas, parent: nil, siblingIndex: index, path: [index], in: .top)
        }
    }

    private struct Space {
        var toHost: CGAffineTransform?
        var scale: CGFloat
        var degrees: Double
        var isLocked: Bool
        var isHidden: Bool

        static let top = Space(toHost: nil, scale: 1, degrees: 0, isLocked: false, isHidden: false)
    }

    private static func pose(of node: LayerNode, in space: Space, host: Host) -> (toHost: CGAffineTransform, shape: TurnedRect, own: Space) {
        var toHost = node.transformToParent
        var scale = space.scale
        if let parentToHost = space.toHost {
            toHost = toHost.concatenating(parentToHost)
        } else if host == .canvas {
            let s = node.scale.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1
            toHost = toHost.concatenating(CGAffineTransform(scaleX: s, y: s))
            scale = s
        }
        let degrees = space.degrees + (node.rotation.flatMap { $0.isFinite ? $0 : nil } ?? 0)
        let centre = CGPoint(x: node.frame.width / 2, y: node.frame.height / 2).applying(toHost)
        let size = CGSize(width: node.frame.width * scale, height: node.frame.height * scale)
        let rect = CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2,
                          width: size.width, height: size.height)
        let own = Space(toHost: toHost, scale: scale, degrees: degrees, isLocked: space.isLocked || node.isLocked,
                        isHidden: space.isHidden || node.isHidden)
        return (toHost, TurnedRect(rect: rect, degrees: degrees), own)
    }

    private mutating func walk(_ node: LayerNode, host: Host, parent: UUID?, siblingIndex: Int, path: [Int], in space: Space) {
        let pose = Self.pose(of: node, in: space, host: host)
        if entries[node.id] == nil {
            entries[node.id] = Entry(host: host, parent: parent, siblingIndex: siblingIndex, depth: path.count - (host == .canvas ? 1 : 0),
                                     path: path, toHost: pose.toHost, hostShape: pose.shape,
                                     isLockedWithAncestors: pose.own.isLocked, isHiddenWithAncestors: pose.own.isHidden)
        } else {
            isClean = false
        }
        if node.isAStructureThePassMade { count(on: host, by: 1) }
        for (index, child) in node.children.enumerated() {
            walk(child, host: host, parent: node.id, siblingIndex: index, path: path + [index], in: pose.own)
        }
    }

    subscript(_ id: UUID) -> Entry? { entries[id] }

    var count: Int { entries.count }

    func ancestors(of id: UUID) -> [UUID] {
        var result: [UUID] = []
        var next = entries[id]?.parent
        while let current = next {
            result.append(current)
            next = entries[current]?.parent
        }
        return result
    }

    func node(_ id: UUID, in content: TreeContent) -> LayerNode? {
        guard let entry = entries[id] else { return nil }
        return content.node(on: entry.host, at: entry.path).flatMap { $0.id == id ? $0 : nil }
    }

    func canvasShape(of id: UUID, in content: TreeContent) -> TurnedRect? {
        guard let entry = entries[id] else { return nil }
        switch entry.host {
        case .canvas:
            return entry.hostShape
        case .screen(let screenID):
            guard let screen = content.screens.first(where: { $0.id == screenID }) else { return nil }
            let placement = Placement(origin: screen.origin, scale: screen.scale)
            return TurnedRect(rect: placement.canvasRect(for: entry.hostShape.rect), degrees: entry.hostShape.degrees)
        }
    }

    mutating func refresh(from old: TreeContent, to new: TreeContent) -> Bool {
        guard isClean else { return false }
        var changes = Changes()
        if !old.screens.isShared(with: new.screens) {
            let roots = Dictionary(old.screens.map { ($0.id, $0.root) }, uniquingKeysWith: { first, _ in first })
            let now = Set(new.screens.map(\.id))
            guard roots.count == old.screens.count, now.count == new.screens.count else { return false }
            for screen in old.screens where !now.contains(screen.id) { changes.taken.append((screen.root, .screen(screen.id))) }
            for screen in new.screens {
                let host = Host.screen(screen.id)
                if let root = roots[screen.id], root.id == screen.root.id {
                    follow(root, to: screen.root, host: host, path: [], in: .top, moved: false, changes: &changes)
                } else {
                    if let root = roots[screen.id] { changes.taken.append((root, host)) }
                    changes.put.append(Put(node: screen.root, host: host, parent: nil, siblingIndex: 0, path: [], space: .top))
                }
            }
        }
        follow(old.canvas, to: new.canvas, of: nil, host: .canvas, path: [], in: .top, moved: false, changes: &changes)
        for (node, host) in changes.taken { forget(node, on: host) }
        for put in changes.put {
            walk(put.node, host: put.host, parent: put.parent, siblingIndex: put.siblingIndex, path: put.path, in: put.space)
        }
        return isClean
    }

    private struct Changes {
        var taken: [(node: LayerNode, host: Host)] = []
        var put: [Put] = []
    }

    private struct Put {
        var node: LayerNode
        var host: Host
        var parent: UUID?
        var siblingIndex: Int
        var path: [Int]
        var space: Space
    }

    private static func isPosedAlike(_ a: LayerNode, _ b: LayerNode, onCanvasTop: Bool) -> Bool {
        a.frame == b.frame && a.rotation == b.rotation && a.isLocked == b.isLocked && a.isHidden == b.isHidden
            && (!onCanvasTop || a.scale == b.scale) && a.isAStructureThePassMade == b.isAStructureThePassMade
    }

    private mutating func follow(_ was: LayerNode, to now: LayerNode, host: Host, path: [Int], in space: Space, moved: Bool,
                                 changes: inout Changes) {
        let isPosedAlike = Self.isPosedAlike(was, now, onCanvasTop: host == .canvas && path.count == 1)
        if !moved, isPosedAlike, was.children.isShared(with: now.children) { return }
        if was.isAStructureThePassMade != now.isAStructureThePassMade { count(on: host, by: now.isAStructureThePassMade ? 1 : -1) }
        let posed = moved || !isPosedAlike
        let pose = Self.pose(of: now, in: space, host: host)
        if posed {
            entries[now.id]?.toHost = pose.toHost
            entries[now.id]?.hostShape = pose.shape
            entries[now.id]?.isLockedWithAncestors = pose.own.isLocked
            entries[now.id]?.isHiddenWithAncestors = pose.own.isHidden
        }
        follow(was.children, to: now.children, of: now.id, host: host, path: path, in: pose.own, moved: posed, changes: &changes)
    }

    private mutating func follow(_ before: [LayerNode], to after: [LayerNode], of parent: UUID?, host: Host, path: [Int],
                                 in space: Space, moved: Bool, changes: inout Changes) {
        if !moved, before.isShared(with: after) { return }
        let onCanvasTop = host == .canvas && path.isEmpty
        for index in before.indices where !(after.indices.contains(index) && after[index].id == before[index].id) {
            changes.taken.append((before[index], host))
        }
        for index in after.indices {
            guard before.indices.contains(index), before[index].id == after[index].id else {
                changes.put.append(Put(node: after[index], host: host, parent: parent, siblingIndex: index, path: path + [index],
                                       space: space))
                continue
            }
            if !moved, Self.isPosedAlike(before[index], after[index], onCanvasTop: onCanvasTop),
               before[index].children.isShared(with: after[index].children) { continue }
            follow(before[index], to: after[index], host: host, path: path + [index], in: space, moved: moved, changes: &changes)
        }
    }

    private mutating func forget(_ node: LayerNode, on host: Host) {
        entries[node.id] = nil
        if node.isAStructureThePassMade { count(on: host, by: -1) }
        for child in node.children { forget(child, on: host) }
    }

    private mutating func count(on host: Host, by change: Int) {
        let total = structures[host, default: 0] + change
        structures[host] = total > 0 ? total : nil
    }
}

extension LayerNode {
    var isAStructureThePassMade: Bool { kind == .group && sketch?.decidedBy == .structure }

    func isUnchanged(from other: LayerNode) -> Bool {
        children.isShared(with: other.children) && self == other
    }
}

extension Array {
    func isShared(with other: [Element]) -> Bool {
        count == other.count
            && withUnsafeBufferPointer { mine in other.withUnsafeBufferPointer { theirs in mine.baseAddress == theirs.baseAddress } }
    }
}
