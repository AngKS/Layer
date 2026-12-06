import CoreGraphics
import Foundation

extension DesignStore {
    @discardableResult
    func build(_ structure: StructureInference.Structure) -> UUID? {
        build([structure]).first
    }

    @discardableResult
    func build(_ structures: [StructureInference.Structure], carryingRiders: Bool = false) -> [UUID] {
        guard let parentID = structures.first?.parent else { return [] }
        let index = index, tree = tree
        guard let entry = index[parentID], case .screen(let screenID) = entry.host,
              let screen = tree.screens.first(where: { $0.id == screenID }),
              var parent = index.node(parentID, in: tree) else { return [] }
        let device = tree.device(of: screen)
        var ids: [UUID] = []
        for structure in structures where structure.parent == parentID {
            guard var built = StructureInference.applying(structure, to: parent, carryingRiders: carryingRiders) else { continue }
            let id = structure.container.id
            if structure.kind != .cardColumn {
                guard index[id] == nil, let slot = built.children.firstIndex(where: { $0.id == id }) else { continue }
                built.children[slot].sketch = LayerNode.SketchIntent(
                    sketched: structure.container.frame.applying(entry.toHost), on: device.size, margin: device.margin,
                    confidence: structure.confidence, decidedBy: .structure)
            }
            parent = built
            ids.append(id)
        }
        let made = parent
        guard !ids.isEmpty, reconcile(screenID, { $0.replaceNode(at: entry.path[...], with: made) }) else { return [] }
        return ids.filter { self.index[$0] != nil }
    }

    func declineStructure(_ ids: [UUID]) {
        guard markDeclinedOutsideTheHistory(ids) else { return }
        markNeedsSaving()
    }

    static func declining(_ ids: Set<UUID>, in tree: TreeContent) -> TreeContent {
        guard !ids.isEmpty else { return tree }
        let index = TreeIndex(tree)
        var marked = tree
        for id in ids {
            guard let entry = index[id], !entry.path.isEmpty, let node = index.node(id, in: tree),
                  node.sketch?.structureDeclined != true, !(node.isContainer && node.sketch == nil) else { continue }
            var intent: LayerNode.SketchIntent
            if let sketch = node.sketch {
                intent = sketch
            } else {
                let screen: CGSize?, margin: CGFloat
                switch entry.host {
                case .screen(let screenID):
                    let device = tree.screens.first { $0.id == screenID }.map(tree.device(of:))
                    (screen, margin) = (device?.size, device?.margin ?? 0)
                case .canvas:
                    (screen, margin) = (nil, 0)
                }
                intent = LayerNode.SketchIntent(sketched: entry.hostShape.rect, on: screen, margin: margin, confidence: 1,
                                                decidedBy: .structure)
            }
            intent.structureDeclined = true
            let declined = intent
            marked.changeNode(on: entry.host, at: entry.path) { $0.sketch = declined }
        }
        return marked
    }

    static func takenOutOfStructures(from before: TreeContent, to after: TreeContent,
                                     structures: Set<TreeIndex.Host>? = nil) -> [UUID] {
        if structures?.isEmpty == true { return [] }
        var was: [LayerNode] = [], now: [LayerNode] = []
        let screensAfter = Dictionary(after.screens.map { ($0.id, $0.root) }, uniquingKeysWith: { first, _ in first })
        let screensBefore = Set(before.screens.map(\.id))
        for screen in before.screens {
            let root = screensAfter[screen.id]
            guard root != screen.root else { continue }
            if structures?.contains(.screen(screen.id)) != false { was.append(screen.root) }
            if let root { now.append(root) }
        }
        now += after.screens.filter { !screensBefore.contains($0.id) }.map(\.root)
        if before.canvas != after.canvas {
            if structures?.contains(.canvas) != false { was += before.canvas }
            now += after.canvas
        }

        var held: [UUID: UUID] = [:]
        func holdings(_ node: LayerNode) {
            if node.isAStructureThePassMade {
                for child in node.children where held[child.id] == nil { held[child.id] = node.id }
            }
            node.children.forEach(holdings)
        }
        was.forEach(holdings)
        guard !held.isEmpty else { return [] }

        let containers = Set(held.values)
        var standing: Set<UUID> = [], present: Set<UUID> = [], parents: [UUID: UUID] = [:]
        func visit(_ node: LayerNode, in parent: UUID?) {
            if containers.contains(node.id) { standing.insert(node.id) }
            if held[node.id] != nil, present.insert(node.id).inserted, let parent { parents[node.id] = parent }
            for child in node.children { visit(child, in: node.id) }
        }
        now.forEach { visit($0, in: nil) }
        return held.compactMap { member, container in
            standing.contains(container) && present.contains(member) && parents[member] != container ? member : nil
        }
    }
}

private extension LayerNode {
    mutating func replaceNode(at path: ArraySlice<Int>, with node: LayerNode) {
        guard let first = path.first else {
            self = node
            return
        }
        guard children.indices.contains(first) else { return }
        children[first].replaceNode(at: path.dropFirst(), with: node)
    }
}
