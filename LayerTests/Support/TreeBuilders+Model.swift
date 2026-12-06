import CoreGraphics
import Foundation
import Testing
@testable import Layer

extension LayerNode {
    mutating func setRotation(_ degrees: Double) {
        rotation = Rotation.kept(degrees)
    }

    var strokeCount: Int {
        guard kind == .drawing, let ink = content.ink else { return 0 }
        return DecodedInk.drawing(id, ink: ink)?.strokes.count ?? 0
    }
}

extension TreeContent {
    func node(_ id: UUID) -> LayerNode? {
        TreeIndex(self).node(id, in: self)
    }

    mutating func update(_ id: UUID, _ body: (inout LayerNode) -> Void) {
        guard let entry = TreeIndex(self)[id] else { return }
        changeNode(on: entry.host, at: entry.path, body)
    }

    func ownFrame(_ id: UUID) -> CGRect? {
        TreeIndex(self).ownPose(of: id, in: self)?.frame
    }

    var listedEverywhere: [LayerNode] {
        screens.flatMap { listed(on: $0.id) } + listed(on: nil)
    }

    func containers(above id: UUID) -> [UUID] {
        let index = TreeIndex(self)
        return index.ancestors(of: id).filter { index[$0].map { !$0.path.isEmpty } ?? false }
    }

    func listed(on screenID: TreeScreen.ID?) -> [LayerNode] {
        let top: [LayerNode] = if let screenID { screens.first { $0.id == screenID }?.root.children ?? [] } else { canvas }
        return top.flatMap(Self.listed)
    }

    private static func listed(_ node: LayerNode) -> [LayerNode] {
        node.isContainer ? node.children.flatMap(listed) + [node] : [node]
    }

    @discardableResult
    mutating func group(_ members: [UUID], named name: String = "G", scale: CGFloat? = nil,
                        adjust: (inout LayerNode) -> Void = { _ in }) -> UUID? {
        let index = TreeIndex(self)
        let entries = members.compactMap { index[$0] }
        guard let host = entries.first?.host, entries.count == members.count,
              entries.allSatisfy({ $0.host == host && $0.path.count == 1 }) else { return nil }
        let wanted = Set(members)

        var group = LayerNode(kind: .group)
        group.name = name
        group.width = LayerNode.Sizing(.fit)
        group.height = LayerNode.Sizing(.fit)
        adjust(&group)
        group.frame = .zero
        let groupPlacement: Placement
        let groupSpace: TreeIndex.OwnSpace
        if host == .canvas {
            group.scale = scale ?? 1
            groupPlacement = Placement(origin: .zero, scale: group.scale ?? 1)
            groupSpace = TreeIndex.OwnSpace.host.placing(group).space
        } else {
            guard case .screen(let screenID) = host, let screen = screens.first(where: { $0.id == screenID }) else { return nil }
            groupPlacement = screen.placement
            groupSpace = TreeIndex.OwnSpace.host.placing(screen.root).space.placing(group).space
        }

        let tops = children(on: host, at: []) ?? []
        group.children = tops.filter { wanted.contains($0.id) }.map { top in
            var member = top
            guard let pose = index.ownPose(of: member.id, in: self), let placement = index.placement(of: member.id, in: self)
            else { return member }
            let inHost = placement == groupPlacement ? pose.frame : groupPlacement.localRect(for: placement.canvasRect(for: pose.frame))
            member.frame = groupSpace.local(of: inHost)
            member.rotation = Rotation.kept(pose.degrees - groupSpace.degrees)
            member.scale = nil
            return member
        }

        var placed = tops.filter { $0.kind != .drawing }
        let slots = placed.indices.filter { wanted.contains(placed[$0].id) }
        guard let front = slots.last else { return nil }
        for slot in slots.reversed() { placed.remove(at: slot) }
        placed.insert(group, at: front - (slots.count - 1))
        let list = tops.flatMap(Self.listed)
        var relisted = placed.flatMap(Self.listed)
        for (slot, node) in list.enumerated() where node.kind == .drawing {
            relisted.insert(node, at: min(slot, relisted.count))
        }
        let topIDs = Set(placed.map(\.id) + tops.filter { $0.kind == .drawing }.map(\.id))
        let ordered = relisted.filter { topIDs.contains($0.id) }
        changeChildren(on: host, at: []) { $0 = ordered }
        return group.id
    }
}

@MainActor
extension DesignStore {
    func listed(on host: NodeRef.Host) -> [LayerNode] {
        let screenID: TreeScreen.ID? = if case .screen(let id) = host { id } else { nil }
        return tree.listed(on: screenID)
    }

    func container(of id: UUID) -> UUID? {
        if case .node(let container)? = parent(of: id) { container } else { nil }
    }

    func shownLeaves(on screenID: TreeScreen.ID) -> [LayerNode] {
        let tree = tree, index = index
        return tree.leaves(on: screenID).map { leaf in
            var shown = leaf
            if let pose = index.ownPose(of: leaf.id, in: tree) {
                shown.frame = pose.frame
                shown.rotation = Rotation.kept(pose.degrees)
            }
            shown.isHidden = index[leaf.id]?.isHiddenWithAncestors ?? leaf.isHidden
            shown.isLocked = index[leaf.id]?.isLockedWithAncestors ?? leaf.isLocked
            return shown
        }
    }

    @discardableResult
    func add(_ nodes: [LayerNode], onScreen screenID: TreeScreen.ID) -> [NodeRef] {
        guard let screen = treeScreen(screenID) else { return [] }
        let scale = screen.scale.isFinite && screen.scale > 0 ? screen.scale : 1
        asOneStep {
            for node in nodes {
                guard !node.kind.belongsOnScreens else {
                    add(node, to: .screen(screenID))
                    continue
                }
                var loose = node
                loose.frame.origin.x += screen.origin.x / scale
                loose.frame.origin.y += screen.origin.y / scale
                loose.scale = scale
                add(loose, to: .canvas)
            }
        }
        return nodes.map { NodeRef(host: $0.kind.belongsOnScreens ? .screen(screenID) : .canvas, node: $0.id) }
    }

    @discardableResult
    func addOnCanvas(_ node: LayerNode, scale: CGFloat = 1) -> NodeRef {
        NodeRef(host: .canvas, node: addCanvasNode(node, scale: scale))
    }

    func canvasFrame(ofScreen id: TreeScreen.ID) -> CGRect? {
        let tree = tree
        return treeScreen(id).map { $0.canvasFrame(on: tree.device(of: $0)) }
    }

    func labelFrame(ofScreen id: TreeScreen.ID) -> CGRect? {
        let tree = tree
        return treeScreen(id).map { $0.labelFrame(on: tree.device(of: $0)) }
    }

    func rotation(of id: UUID) -> Double? {
        index.ownPose(of: id, in: tree).flatMap { Rotation.kept($0.degrees) }
    }

    func hostScreen(of id: UUID) -> TreeScreen.ID? {
        if case .screen(let screenID)? = index[id]?.host { screenID } else { nil }
    }

    func members(of id: UUID) -> [LayerNode] {
        node(id)?.children ?? []
    }

    func containers(above id: UUID) -> [UUID] {
        tree.containers(above: id)
    }

    func shownLeaves(onScreenAt index: Int) -> [LayerNode]? {
        let screens = tree.screens
        return screens.indices.contains(index) ? shownLeaves(on: screens[index].id) : nil
    }

    func canvasRect(of id: UUID) -> CGRect? {
        placed(id).map { $0.placement.canvasRect(for: $0.frame) }
    }

    func isHiddenWithItsContainers(_ id: UUID) -> Bool {
        index[id]?.isHiddenWithAncestors ?? false
    }

    func isLockedWithItsContainers(_ id: UUID) -> Bool {
        index[id]?.isLockedWithAncestors ?? false
    }

    var thingCount: Int {
        index.count - tree.screens.count
    }
}

extension SwiftUICodeGenerator {
    static func code(forFreeScreenHolding nodes: [LayerNode], named name: String = "Screen 1", device: DeviceFrame = .iPhone,
                     typeName: String? = nil, settings: CodeSettings = CodeSettings()) -> String {
        let content = design(holding: nodes, named: name, device: device)
        var context = Context(content)
        context.typeNames[content.screens[0].id] = typeName ?? TreeScreen.typeName(forScreenNamed: name)
        return code(for: content.screens[0], in: context, settings: settings)
    }

    static func design(holding nodes: [LayerNode], named name: String = "Screen 1", device: DeviceFrame = .iPhone) -> TreeContent {
        var root = LayerNode(kind: .group)
        root.layout = .free
        root.children = nodes.map { node in
            var held = node
            held.scale = nil
            return held
        }
        var content = TreeContent()
        if device.isCustom { content.settings.customDevices.append(device) }
        var screen = TreeScreen(name: name, origin: .zero, scale: 1, deviceID: device == .iPhone ? nil : device.id, root: root)
        if device.isCustom { screen.keepRootToDevice(device) }
        content.screens = [screen]
        return content
    }
}
