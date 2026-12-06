import CoreGraphics
import Foundation

struct TreeReconciler: Sendable {
    struct Record: Equatable, Sendable {
        private var fields: LayerNode
        fileprivate var parent: UUID?
        fileprivate var place: Int

        init(_ node: LayerNode, parent: UUID?, parentIsFree: Bool, place: Int) {
            var fields = node
            fields.children = []
            fields.unreadChildren = []
            if !parentIsFree {
                fields.frame = .zero
            } else if node.isContainer && (node.width.mode == .fit || node.height.mode == .fit) {
                fields.frame.size = .zero
            }
            self.fields = fields
            self.parent = parent
            self.place = place
        }

        fileprivate func holdsTheSameNode(as other: Record) -> Bool {
            fields == other.fields && parent == other.parent
        }
    }

    enum Written: Equatable, Sendable {
        case node(id: UUID, record: Record)
        case removedByRules(id: UUID)
        case deletedByUser
    }

    struct Merge: Sendable {
        var root: LayerNode
        var deletedByUser: Set<String>
        var dropped: Set<String>
        fileprivate var wrote: [String: UUID] = [:]
        var generatedIDs: Set<UUID> { Set(wrote.values) }
        fileprivate var unmoved: Set<String> = []
        fileprivate var moved: Set<String> = []
    }

    static let rootKey = ""

    private(set) var written: [String: Written] = [:]

    private(set) var moved: Set<String> = []

    init() {}

    init(adopting root: LayerNode) {
        var written: [String: Written] = [:]
        Self.walk(below: root) { node, parent, place in
            guard let key = Self.key(of: node), written[key] == nil else { return }
            written[key] = .node(id: node.id, record: Record(node, parent: parent.id,
                                                             parentIsFree: parent.resolvedLayout == .free, place: place))
        }
        self.written = written
    }

    func merged(_ generated: LayerNode, over current: LayerNode) -> Merge {
        var merging = Merging(written: written, moved: moved, generated: generated, current: current)
        return merging.merge()
    }

    mutating func record(_ merge: Merge, committed: LayerNode) {
        var placed: [UUID: Placed] = [:]
        Self.index(committed, into: &placed)
        var recorded: Set<String> = []
        let missing = Set(merge.wrote.filter { placed[$0.value] == nil }.keys)
        var renewed: [String: Placed] = [:]
        if !missing.isEmpty {
            var merged: Set<UUID> = []
            Self.walk(below: merge.root) { node, _, _ in merged.insert(node.id) }
            Self.walk(below: committed) { node, _, _ in
                guard !merged.contains(node.id), let key = Self.key(of: node), missing.contains(key),
                      renewed[key] == nil else { return }
                renewed[key] = placed[node.id]
            }
        }
        for (key, id) in merge.wrote {
            if let entry = placed[id] ?? renewed[key] {
                written[key] = .node(id: entry.node.id, record: entry.record)
                recorded.insert(key)
            } else {
                written[key] = .removedByRules(id: id)
            }
        }
        recordDeleted(merge.deletedByUser, committed: placed)
        moved.formUnion(merge.moved)
        for key in merge.dropped {
            written[key] = nil
            moved.remove(key)
        }
        for key in merge.unmoved.subtracting(recorded) {
            guard case .node(let id, var record)? = written[key], let entry = placed[id] else { continue }
            record.place = entry.place
            written[key] = .node(id: id, record: record)
        }
    }

    private mutating func recordDeleted(_ keys: Set<String>, committed: [UUID: Placed]) {
        guard !keys.isEmpty else { return }
        var inside: [UUID: [String]] = [:]
        for (key, entry) in written {
            guard case .node(let id, let record) = entry, committed[id] == nil, let parent = record.parent else { continue }
            inside[parent, default: []].append(key)
        }
        var going = Array(keys)
        while let key = going.popLast() {
            if case .node(let id, _)? = written[key] { going += inside[id] ?? [] }
            written[key] = .deletedByUser
        }
    }

    fileprivate struct Placed {
        var node: LayerNode
        var parent: UUID?
        var place: Int
        var parentIsFree: Bool

        var record: Record { Record(node, parent: parent, parentIsFree: parentIsFree, place: place) }
    }

    fileprivate static func key(of node: LayerNode) -> String? {
        guard let key = node.source?.key, key != rootKey else { return nil }
        return key
    }

    fileprivate static func walk(below root: LayerNode, _ body: (LayerNode, LayerNode, Int) -> Void) {
        for (place, child) in root.children.enumerated() {
            body(child, root, place)
            walk(below: child, body)
        }
    }

    fileprivate static func index(_ root: LayerNode, into placed: inout [UUID: Placed]) {
        if placed[root.id] == nil { placed[root.id] = Placed(node: root, parent: nil, place: 0, parentIsFree: false) }
        walk(below: root) { node, parent, place in
            if placed[node.id] == nil {
                placed[node.id] = Placed(node: node, parent: parent.id, place: place,
                                         parentIsFree: parent.resolvedLayout == .free)
            }
        }
    }

    fileprivate static func moves(in current: LayerNode, written: [String: Written], moved: Set<String>) -> Set<String> {
        var found = moved
        func visit(_ parent: LayerNode) {
            var staying: [(key: String, place: Int)] = []
            for child in parent.children {
                guard let key = TreeReconciler.key(of: child), case .node(let id, let record)? = written[key], id == child.id,
                      !found.contains(key) else { continue }
                if record.parent == parent.id { staying.append((key, record.place)) } else { found.insert(key) }
            }
            let kept = onEveryLongestRun(staying.map(\.place))
            for (index, entry) in staying.enumerated() where !kept.contains(index) { found.insert(entry.key) }
            parent.children.forEach(visit)
        }
        visit(current)
        return found
    }

    fileprivate static func onEveryLongestRun(_ places: [Int]) -> Set<Int> {
        let count = places.count
        guard count > 1 else { return Set(places.indices) }
        var ending = Array(repeating: 1, count: count), starting = Array(repeating: 1, count: count)
        for last in 1..<count {
            for earlier in 0..<last where places[earlier] < places[last] {
                ending[last] = max(ending[last], ending[earlier] + 1)
            }
        }
        for first in stride(from: count - 2, through: 0, by: -1) {
            for later in (first + 1)..<count where places[later] > places[first] {
                starting[first] = max(starting[first], starting[later] + 1)
            }
        }
        let longest = ending.max() ?? 0
        var atLevel: [Int: [Int]] = [:]
        for index in 0..<count where ending[index] + starting[index] - 1 == longest {
            atLevel[ending[index], default: []].append(index)
        }
        return Set(atLevel.values.compactMap { $0.count == 1 ? $0[0] : nil })
    }
}

private struct Merging {
    enum State {
        case new(UUID?)
        case gone(found: Bool)
        case ours(UUID)
        case theirs(UUID)
    }

    let written: [String: TreeReconciler.Written]
    let generatedRoot: LayerNode
    let currentRoot: LayerNode
    var current: [UUID: TreeReconciler.Placed] = [:]
    let moved: Set<String>
    var generated: [String: LayerNode] = [:]
    var writable: Set<String> = []
    var placedKeys: Set<String> = [TreeReconciler.rootKey]
    var usedIDs: Set<UUID> = []
    var deletedByUser: Set<String> = []
    var dropped: Set<String> = []
    var wrote: [String: UUID] = [:]

    init(written: [String: TreeReconciler.Written], moved: Set<String>, generated: LayerNode, current: LayerNode) {
        self.written = written
        self.generatedRoot = generated
        self.currentRoot = current
        TreeReconciler.index(current, into: &self.current)
        self.moved = TreeReconciler.moves(in: current, written: written, moved: moved)
        var byKey: [String: LayerNode] = [:], repeated: Set<String> = []
        TreeReconciler.walk(below: generated) { node, _, _ in
            guard let key = TreeReconciler.key(of: node) else { return }
            if byKey[key] == nil { byKey[key] = node } else { repeated.insert(key) }
        }
        self.generated = byKey
        var writable: Set<String> = []
        gatherWritable(below: generated, repeated: repeated, into: &writable)
        self.writable = writable
    }

    private func gatherWritable(below node: LayerNode, repeated: Set<String>, into writable: inout Set<String>) {
        for child in node.children {
            guard let key = TreeReconciler.key(of: child), !writable.contains(key) else { continue }
            if case .gone = state(of: key) { continue }
            writable.insert(key)
            if !repeated.contains(key) { gatherWritable(below: child, repeated: repeated, into: &writable) }
        }
    }

    mutating func merge() -> TreeReconciler.Merge {
        var root = currentRoot
        root.layout = generatedRoot.layout
        root.source = generatedRoot.source
        usedIDs.insert(root.id)
        root.children = children(of: root, generated: generatedRoot.children, current: currentRoot.children)
        return TreeReconciler.Merge(root: root, deletedByUser: deletedByUser, dropped: dropped, wrote: wrote,
                                    unmoved: unmoved(), moved: moved)
    }

    func unmoved() -> Set<String> {
        Set(written.keys.filter { isOnTheScreen($0) && !moved.contains($0) })
    }

    func isOnTheScreen(_ key: String) -> Bool {
        guard case .node(let id, _)? = written[key] else { return false }
        return current[id] != nil
    }

    func state(of key: String) -> State {
        switch written[key] {
        case nil: return .new(nil)
        case .removedByRules(let id)?: return .new(id)
        case .deletedByUser?: return .gone(found: false)
        case .node(let id, let record)?:
            guard let placed = current[id] else { return .gone(found: true) }
            return isUnchanged(key, placed, since: record) ? .ours(id) : .theirs(id)
        }
    }

    func isUnchanged(_ key: String, _ placed: TreeReconciler.Placed, since record: TreeReconciler.Record) -> Bool {
        placed.record.holdsTheSameNode(as: record) && !moved.contains(key)
    }

    mutating func build(_ generated: LayerNode, under parentID: UUID) -> LayerNode? {
        guard let key = TreeReconciler.key(of: generated), !placedKeys.contains(key) else { return nil }
        var node: LayerNode
        switch state(of: key) {
        case .gone(let found):
            if found { deletedByUser.insert(key) }
            return nil
        case .theirs(let id):
            guard let placed = current[id], placed.parent == parentID, !usedIDs.contains(id), !moved.contains(key)
            else { return nil }
            node = placed.node
        case .ours(let id):
            guard !usedIDs.contains(id) else { return nil }
            node = generated
            node.id = id
            if let kept = current[id]?.node {
                node.unknownKeys = kept.unknownKeys
                node.unknownPartKeys = kept.unknownPartKeys
                node.unreadChildren = kept.unreadChildren
            }
            wrote[key] = id
        case .new(let remembered):
            node = generated
            if let remembered { node.id = remembered }
            if usedIDs.contains(node.id) || current[node.id] != nil { node.id = UUID() }
            wrote[key] = node.id
        }
        placedKeys.insert(key)
        usedIDs.insert(node.id)
        node.children = children(of: node, generated: generated.children, current: current[node.id]?.node.children ?? [])
        return node
    }

    mutating func children(of parent: LayerNode, generated: [LayerNode], current: [LayerNode]) -> [LayerNode] {
        let sequence = generated.compactMap { build($0, under: parent.id) }
        let built = Set(sequence.map(\.id))
        var leading: [LayerNode] = [], following: [UUID: [LayerNode]] = [:]
        var anchor: UUID?
        for child in current {
            if built.contains(child.id) {
                anchor = child.id
                continue
            }
            guard !usedIDs.contains(child.id) else { continue }
            if let key = oursKey(child) {
                if writable.contains(key) { continue }
                if self.generated[key] == nil, !holdsOthers(child) {
                    drop(child)
                    continue
                }
            }
            let kept = keep(child)
            if let anchor {
                following[anchor, default: []].append(kept)
            } else {
                leading.append(kept)
            }
        }
        return leading + sequence.flatMap { [$0] + (following[$0.id] ?? []) }
    }

    mutating func keep(_ node: LayerNode) -> LayerNode {
        usedIDs.insert(node.id)
        var kept = node
        var inside: [LayerNode] = []
        if let key = TreeReconciler.key(of: node), case .node(let id, _)? = written[key], id == node.id,
           !placedKeys.contains(key) {
            inside = generated[key]?.children ?? []
            placedKeys.insert(key)
        }
        kept.children = children(of: kept, generated: inside, current: node.children)
        return kept
    }

    func oursKey(_ node: LayerNode) -> String? {
        guard let key = TreeReconciler.key(of: node), case .node(let id, let record)? = written[key], id == node.id,
              let placed = current[id], isUnchanged(key, placed, since: record) else { return nil }
        return key
    }

    func holdsOthers(_ node: LayerNode) -> Bool {
        !node.unreadChildren.isEmpty || node.children.contains { child in
            guard let key = oursKey(child) else { return true }
            if writable.contains(key) { return false }
            return generated[key] != nil || holdsOthers(child)
        }
    }

    mutating func drop(_ node: LayerNode) {
        guard let key = oursKey(node), !writable.contains(key) else { return }
        dropped.insert(key)
        for child in node.children { drop(child) }
    }
}
