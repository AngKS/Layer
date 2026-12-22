import CoreGraphics
import Foundation

extension DesignStore {
    func node(_ id: UUID) -> LayerNode? { index.node(id, in: tree) }

    func parent(of id: UUID) -> NodeParent? {
        guard let entry = index[id] else { return nil }
        switch entry.host {
        case .canvas:
            return entry.path.count == 1 ? .canvas : entry.parent.map(NodeParent.node)
        case .screen(let screen):
            guard !entry.path.isEmpty else { return nil }
            return entry.path.count == 1 ? .screen(screen) : entry.parent.map(NodeParent.node)
        }
    }

    func isOnScreenItself(_ id: UUID) -> Bool {
        if case .screen? = parent(of: id) { return true }
        return false
    }

    func device(of screenID: TreeScreen.ID) -> DeviceFrame? {
        let tree = tree
        return tree.screens.first { $0.id == screenID }.map(tree.device(of:))
    }

    func isLaidOut(_ id: UUID) -> Bool {
        guard let node = node(id) else { return false }
        return node.isContainer && node.resolvedLayout != .free
    }

    func children(of parent: NodeParent) -> [LayerNode]? {
        locate(parent).flatMap { tree.children(on: $0.host, at: $0.path) }
    }

    func host(of parent: NodeParent) -> TreeIndex.Host? {
        locate(parent)?.host
    }

    func origin(of id: UUID, movedBy distance: CGSize) -> CGPoint? {
        let memo = index
        guard let entry = memo[id], let node = memo.node(id, in: tree) else { return nil }
        let turn = entry.parent.flatMap { memo[$0]?.hostShape.degrees } ?? 0
        var along = CGPoint(x: distance.width, y: distance.height)
        if Rotation.normalized(turn) != 0 { along = along.applying(CGAffineTransform(rotationAngle: -turn * .pi / 180)) }
        return CGPoint(x: node.frame.minX + along.x, y: node.frame.minY + along.y)
    }

    @discardableResult
    func add(_ node: LayerNode, to parent: NodeParent, at index: Int? = nil) -> Bool {
        guard let holder = locate(parent), accepts([node], in: holder) else { return false }
        var added = node
        if holder.node != nil { added.scale = nil }
        changeTree(writing: 1) { tree in
            tree.changeChildren(on: holder.host, at: holder.path) { $0.insert(added, at: Self.slot(index, in: $0)) }
        }
        return true
    }

    @discardableResult
    func addScreen(_ screen: TreeScreen) -> TreeScreen.ID? {
        guard tree.device(of: screen).problems.isEmpty else { return nil }
        return addScreen(keepingItsDevice: screen)
    }

    @discardableResult
    func addScreen(keepingItsDevice screen: TreeScreen) -> TreeScreen.ID? {
        var taken = takenByScreens
        guard accepts(newScreen: screen, besides: &taken) else { return nil }
        changeTree(writing: 0) { $0.screens.append(screen) }
        return screen.id
    }

    @discardableResult
    func replaceChildren(of parent: NodeParent, with children: [LayerNode]) -> Bool {
        guard let holder = locate(parent), let current = tree.children(on: holder.host, at: holder.path),
              accepts(children, in: holder, replacing: current) else { return false }
        var given = children
        if holder.node != nil {
            for index in given.indices { given[index].scale = nil }
        }
        changeTree(writing: 0) { tree in
            tree.changeChildren(on: holder.host, at: holder.path) { $0 = given }
        }
        return true
    }

    @discardableResult
    func move(_ id: UUID, to parent: NodeParent, at index: Int? = nil) -> Bool {
        let memo = self.index, tree = tree
        guard let entry = memo[id], let slot = entry.path.last, let node = memo.node(id, in: tree),
              let holder = locate(parent),
              !(holder.host == entry.host && holder.path.starts(with: entry.path)),
              holder.depth + TreeEdit.levels(below: node) <= TreeRules.maximumDepth, Self.fits(node, in: holder)
        else { return false }
        let from = Array(entry.path.dropLast())
        var moved = node
        if holder.host != entry.host || holder.path != from {
            let scale = drawnScale(of: entry)
            if holder.isFree { moved = keepingItsPlace(node, from: entry, into: holder, drawnAt: scale) }
            moved.scale = holder.node == nil ? scale : nil
        }
        let landing = moved
        changeTree(writing: 1) { tree in
            tree.changeChildren(on: entry.host, at: from) { $0.remove(at: slot) }
            let to = holder.host == entry.host ? TreeEdit.path(holder.path, afterRemoving: entry.path) : holder.path
            tree.changeChildren(on: holder.host, at: to) { $0.insert(landing, at: Self.slot(index, in: $0)) }
        }
        return true
    }

    func reorder(_ orders: [NodeParent: [UUID]]) {
        var lists: [(holder: Holder, order: [UUID])] = []
        var written = 0
        for (parent, order) in orders {
            guard let holder = locate(parent), let children = tree.children(on: holder.host, at: holder.path) else { continue }
            let moved = zip(children, TreeEdit.reordered(children, to: order)).filter { $0.id != $1.id }.count
            guard moved > 0 else { continue }
            written += moved
            lists.append((holder, order))
        }
        guard !lists.isEmpty else { return }
        let deepestFirst = lists.sorted { $0.holder.path.count > $1.holder.path.count }
        changeTree(writing: written) { tree in
            for list in deepestFirst {
                tree.changeChildren(on: list.holder.host, at: list.holder.path) { $0 = TreeEdit.reordered($0, to: list.order) }
            }
        }
    }

    func update(_ id: UUID, _ body: (inout LayerNode) -> Void) {
        guard let entry = index[id] else { return }
        changeTree(writing: 1) { tree in
            tree.changeNode(on: entry.host, at: entry.path) { node in
                let kept = (id: node.id, kind: node.kind, isContainer: node.isContainer, children: node.children,
                            unread: node.unreadChildren)
                body(&node)
                (node.id, node.children, node.unreadChildren) = (kept.id, kept.children, kept.unread)
                if node.isContainer != kept.isContainer { node.kind = kept.kind }
            }
        }
    }

    @discardableResult
    func wrap(_ ids: [UUID], in kind: ElementKind, layout: LayerNode.Layout) -> UUID? {
        let memo = index, tree = tree
        var wrapper = LayerNode(kind: kind)
        let entries = ids.compactMap { memo[$0] }
        guard wrapper.isContainer, let first = entries.first, entries.count == ids.count,
              entries.allSatisfy({ !$0.path.isEmpty && $0.host == first.host && $0.path.dropLast() == first.path.dropLast() })
        else { return nil }
        let parentPath = Array(first.path.dropLast())
        let slots = Set(entries.compactMap(\.path.last)).sorted()
        guard let siblings = tree.children(on: first.host, at: parentPath), let front = slots.last,
              slots.allSatisfy({ siblings.indices.contains($0) }) else { return nil }
        var members = slots.map { siblings[$0] }
        guard !members.contains(where: { $0.kind == .drawing }),
              first.depth + 1 + (members.map(TreeEdit.levels(below:)).max() ?? 0) <= TreeRules.maximumDepth,
              memo.count < TreeRules.maximumNodes else { return nil }

        if first.host == .canvas, parentPath.isEmpty {
            wrapper.scale = siblings[front].scale
            members = Self.held(members, drawnAt: siblings[front].scale)
        }
        if layout != .free {
            members = TreeEdit.readingOrder(members, for: layout)
            for index in members.indices {
                members[index].width = LayerNode.Sizing(.fixed)
                members[index].height = LayerNode.Sizing(.fixed)
            }
        }
        wrapper.layout = layout == .free ? nil : layout
        wrapper.width = LayerNode.Sizing(.fit)
        wrapper.height = LayerNode.Sizing(.fit)
        if kind == .card { wrapper.padding = LayerNode.Padding(all: tree.settings.tokens.card.padding) }
        let box = TreeEdit.shapesBox(of: members) ?? .zero, padding = wrapper.padding
        wrapper.frame = CGRect(x: box.minX - padding.leading, y: box.minY - padding.top,
                               width: box.width + padding.leading + padding.trailing,
                               height: box.height + padding.top + padding.bottom)
        for index in members.indices {
            members[index].frame.origin.x -= wrapper.frame.minX
            members[index].frame.origin.y -= wrapper.frame.minY
        }
        wrapper.children = members
        let made = wrapper
        changeTree(writing: members.count + 1) { tree in
            tree.changeChildren(on: first.host, at: parentPath) { children in
                for slot in slots.reversed() { children.remove(at: slot) }
                children.insert(made, at: front - (slots.count - 1))
            }
        }
        return index[made.id] != nil ? made.id : nil
    }

    @discardableResult
    func unwrap(_ id: UUID) -> [UUID] {
        let index = index
        guard let entry = index[id], let slot = entry.path.last, let container = index.node(id, in: tree),
              container.isContainer, container.unreadChildren.isEmpty else { return [] }
        let released = container.children.map { TreeRules.released($0, from: container) }
        changeTree(writing: released.count + 1) { tree in
            tree.changeChildren(on: entry.host, at: Array(entry.path.dropLast())) { children in
                children.replaceSubrange(slot...slot, with: released)
            }
        }
        return released.map(\.id)
    }

    func loosen(around ids: [UUID]) {
        let index = index
        loosen(ids.flatMap(index.ancestors(of:)))
    }

    func loosen(_ containers: [UUID]) {
        let index = index, tree = tree
        let held = Set(containers).filter { id in
            guard let node = index.node(id, in: tree), node.instance == nil else { return false }
            return node.resolvedLayout != .free && !node.scrolls
        }
        guard !held.isEmpty else { return }
        changeTree(writing: held.count) { tree in
            for id in held {
                guard let entry = index[id] else { continue }
                tree.changeNode(on: entry.host, at: entry.path) { node in
                    node.layout = nil
                    if node.kind == .card {
                        node.width = LayerNode.Sizing(.fixed)
                        node.height = LayerNode.Sizing(.fixed)
                    }
                    for child in node.children.indices where node.children[child].isContainer {
                        node.children[child].width = LayerNode.Sizing(.fixed)
                    }
                }
            }
        }
    }

    func setLayout(_ id: UUID, _ layout: LayerNode.Layout) {
        let memo = index
        guard let entry = memo[id], let node = memo.node(id, in: tree), node.isContainer,
              node.resolvedLayout != layout else { return }
        let fromFree = node.resolvedLayout == .free
        changeTree(writing: 1 + (fromFree ? node.children.count : 0)) { tree in
            tree.changeNode(on: entry.host, at: entry.path) { node in
                if fromFree {
                    node.children = TreeEdit.readingOrder(node.children, for: layout)
                    for index in node.children.indices {
                        node.children[index].width = LayerNode.Sizing(.fixed)
                        node.children[index].height = LayerNode.Sizing(.fixed)
                    }
                }
                node.layout = layout == .free ? nil : layout
            }
        }
    }

    @discardableResult
    func reconcile(_ screenID: TreeScreen.ID, _ body: (inout LayerNode) -> Void) -> Bool {
        let index = index
        guard let old = tree.screens.first(where: { $0.id == screenID })?.root else { return false }
        var root = old
        body(&root)
        root.id = old.id
        TreeEdit.renewIDs(below: &root) { id in index[id].map { $0.host != .screen(screenID) } ?? false }
        guard TreeEdit.levels(below: root) <= TreeRules.maximumDepth,
              index.count - Set(TreeEdit.ids(in: old)).count + TreeEdit.count(of: root) <= TreeRules.maximumNodes
        else { return false }
        let made = root
        changeTree(writing: 0) { tree in
            guard let screen = tree.screens.firstIndex(where: { $0.id == screenID }) else { return }
            tree.screens[screen].root = made
        }
        return true
    }

    func delete(nodes ids: Set<UUID>) {
        let index = index, tree = tree
        func isDeletable(_ id: UUID) -> Bool { index[id].map { !$0.path.isEmpty } ?? false }
        var going: [TreeIndex.Entry] = []
        var removed: Set<UUID> = []
        for id in ids where isDeletable(id) {
            guard let entry = index[id], !index.ancestors(of: id).contains(where: { ids.contains($0) && isDeletable($0) }),
                  let node = index.node(id, in: tree) else { continue }
            going.append(entry)
            removed.formUnion(TreeEdit.ids(in: node))
        }
        guard !going.isEmpty else { return }
        let order = going.sorted { $1.path.lexicographicallyPrecedes($0.path) }
        changeTree(writing: removed.count) { tree in
            for entry in order {
                tree.changeChildren(on: entry.host, at: Array(entry.path.dropLast())) { $0.remove(at: entry.path[entry.path.count - 1]) }
            }
        }
        tellTheReadingLogOfDeleted(removed)
    }

    @discardableResult
    func duplicate(node id: UUID) -> UUID? {
        let index = index
        guard let entry = index[id], let slot = entry.path.last, let original = index.node(id, in: tree),
              index.count + TreeEdit.count(of: original) <= TreeRules.maximumNodes else { return nil }
        var copy = Self.withStrokesOfTheirOwn(TreeEdit.copyWithNewIDs(original))
        copy.isLocked = false
        let turn = entry.parent.flatMap { index[$0]?.hostShape.degrees } ?? 0
        let shift = Rotation.normalized(turn) == 0 ? CGPoint(x: 16, y: 16)
            : CGPoint(x: 16, y: 16).applying(CGAffineTransform(rotationAngle: -turn * .pi / 180))
        copy.frame.origin.x += shift.x
        copy.frame.origin.y += shift.y
        let made = copy, isOnTop = entry.path.count == 1
        changeTree(writing: 1) { tree in
            tree.changeChildren(on: entry.host, at: Array(entry.path.dropLast())) { children in
                children.insert(made, at: isOnTop ? children.count : slot + 1)
            }
        }
        return made.id
    }

    private struct Holder {
        var host: TreeIndex.Host
        var path: [Int]
        var node: LayerNode?
        var depth: Int
        var toHost: CGAffineTransform?
        var degrees: Double

        var isFree: Bool { (node?.resolvedLayout ?? .free) == .free }
    }

    private func locate(_ parent: NodeParent) -> Holder? {
        switch parent {
        case .canvas:
            return Holder(host: .canvas, path: [], node: nil, depth: 0, toHost: nil, degrees: 0)
        case .screen(let id):
            guard let screen = tree.screens.first(where: { $0.id == id }) else { return nil }
            return Holder(host: .screen(id), path: [], node: screen.root, depth: 1, toHost: .identity, degrees: 0)
        case .node(let id):
            let index = index
            guard let entry = index[id], let node = index.node(id, in: tree), node.isContainer else { return nil }
            return Holder(host: entry.host, path: entry.path, node: node, depth: entry.depth + 1, toHost: entry.toHost,
                          degrees: entry.hostShape.degrees)
        }
    }

    private func accepts(_ nodes: [LayerNode], in holder: Holder, replacing: [LayerNode] = []) -> Bool {
        let index = index
        let going = Set(replacing.flatMap(TreeEdit.ids(in:)))
        var seen: Set<UUID> = []
        for node in nodes {
            guard holder.depth + TreeEdit.levels(below: node) <= TreeRules.maximumDepth, Self.fits(node, in: holder) else { return false }
            for id in TreeEdit.ids(in: node) {
                guard seen.insert(id).inserted, index[id] == nil || going.contains(id) else { return false }
            }
        }
        return index.count - going.count + seen.count <= TreeRules.maximumNodes
    }

    private static func fits(_ node: LayerNode, in holder: Holder) -> Bool {
        if case .screen = holder.host, TreeEdit.holds(node, where: { !$0.kind.belongsOnScreens }) { return false }
        let inside = holder.node == nil ? node.children : [node]
        return !inside.contains { TreeEdit.holds($0, where: { $0.kind == .drawing }) }
    }

    private func keepingItsPlace(_ node: LayerNode, from entry: TreeIndex.Entry, into holder: Holder, drawnAt scale: CGFloat) -> LayerNode {
        let size = node.frame.size
        var centre = CGPoint(x: size.width / 2, y: size.height / 2).applying(entry.toHost)
        var into = holder.toHost ?? CGAffineTransform(scaleX: scale, y: scale)
        let isAcross = holder.host != entry.host
        if isAcross {
            centre = centre.applying(hostToCanvas(entry.host))
            into = into.concatenating(hostToCanvas(holder.host))
        }
        let local = centre.applying(into.inverted())
        var origin = CGPoint(x: local.x - size.width / 2, y: local.y - size.height / 2)
        if isAcross { origin = CGPoint(x: origin.x.rounded(), y: origin.y.rounded()) }
        var placed = node
        placed.frame.origin = origin
        placed.rotation = Rotation.kept(entry.hostShape.degrees - holder.degrees)
        return placed
    }

    private func hostToCanvas(_ host: TreeIndex.Host) -> CGAffineTransform {
        guard case .screen(let id) = host, let screen = tree.screens.first(where: { $0.id == id }) else { return .identity }
        let scale = Self.drawn(screen.scale)
        return CGAffineTransform(scaleX: scale, y: scale).concatenating(CGAffineTransform(translationX: screen.origin.x, y: screen.origin.y))
    }

    private func drawnScale(of entry: TreeIndex.Entry) -> CGFloat {
        let tree = tree
        switch entry.host {
        case .screen(let id):
            return Self.drawn(tree.screens.first { $0.id == id }?.scale)
        case .canvas:
            guard let top = entry.path.first, tree.canvas.indices.contains(top) else { return 1 }
            return Self.drawn(tree.canvas[top].scale)
        }
    }

    static func held(_ nodes: [LayerNode], drawnAt scale: CGFloat?) -> [LayerNode] {
        let scale = drawn(scale)
        return nodes.map { node in
            var held = node
            let own = drawn(node.scale)
            if own != scale {
                let onCanvas = Placement(origin: .zero, scale: own).canvasRect(for: node.frame)
                held.frame = Placement(origin: .zero, scale: scale).localRect(for: onCanvas)
            }
            held.scale = nil
            return held
        }
    }

    private static func drawn(_ scale: CGFloat?) -> CGFloat {
        scale.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1
    }

    private static func slot(_ index: Int?, in children: [LayerNode]) -> Int {
        min(max(index ?? children.count, 0), children.count)
    }

    private static func withStrokesOfTheirOwn(_ node: LayerNode) -> LayerNode {
        var copy = node.withStrokesOfItsOwn()
        copy.children = copy.children.map(withStrokesOfTheirOwn)
        return copy
    }

    func changeTree(writing written: Int, _ body: (inout TreeContent) -> Void) {
        #if DEBUG
        let version = contentVersion
        #endif
        apply { body(&$0) }
        #if DEBUG
        if contentVersion != version { ListWork.wrote(written) }
        #endif
    }
}
