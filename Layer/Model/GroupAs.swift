import CoreGraphics
import Foundation

extension DesignStore {
    func canGroup(_ selection: CanvasSelection, as shape: GroupShape) -> Bool {
        wrappable(selection, as: shape) != nil
    }

    @discardableResult
    func group(_ selection: CanvasSelection, as shape: GroupShape) -> NodeRef? {
        guard let members = wrappable(selection, as: shape) else { return nil }
        var nodes = members.compactMap { node($0) }
        if let front = nodes.last, parent(of: front.id) == .canvas { nodes = Self.held(nodes, drawnAt: front.scale) }
        let layout = TreeEdit.groupedLayout(of: nodes, as: shape, rhythm: tree.settings.tokens.rhythm)
        var corners: [UUID: CGPoint] = [:]
        for id in members where layout != .free {
            guard let placed = placed(id) else { continue }
            corners[id] = placed.placement.canvasRect(for: placed.frame).origin
        }
        var made: NodeRef?
        asOneStep {
            guard let id = wrap(members, in: shape.kind, layout: layout), let ref = ref(of: id) else { return }
            made = ref
            if layout != .free { keepFirstInPlace(in: id, from: corners) }
        }
        return made
    }

    private func wrappable(_ selection: CanvasSelection, as shape: GroupShape) -> [UUID]? {
        guard let members = groupable(selection, minimum: shape == .card ? 1 : 2, refusingAllOfAFreeGroup: shape == .group)
        else { return nil }
        let memo = index, tree = tree
        guard memo.count < TreeRules.maximumNodes else { return nil }
        for id in members {
            guard let entry = memo[id], let node = memo.node(id, in: tree),
                  entry.depth + 1 + TreeEdit.levels(below: node) <= TreeRules.maximumDepth else { return nil }
        }
        return members
    }

    private func keepFirstInPlace(in id: UUID, from corners: [UUID: CGPoint]) {
        guard let container = placed(id), !container.isLaidOut, container.placement.scale > 0,
              let first = container.node.children.first(where: { !$0.isHidden }), let corner = corners[first.id],
              let now = placed(first.id) else { return }
        let at = now.placement.canvasRect(for: now.frame).origin
        let scale = container.placement.scale
        place(id, at: container.frame.offsetBy(dx: (corner.x - at.x) / scale, dy: (corner.y - at.y) / scale))
    }

    enum Aligning: Equatable {
        case setsLayout(parent: UUID, layout: LayerNode.Layout)
        case withItsScreen(NodeRef)
        case withEachOther
        case nothing(AlignRefusal)
    }

    enum AlignRefusal: Equatable {
        case gone
        case locked
        case screen
        case offScreen
        case notTaken(parent: UUID, takes: [ElementLayout.Alignment])
        case allPlaced
    }

    func aligning(_ selection: CanvasSelection, _ alignment: ElementLayout.Alignment) -> Aligning {
        guard !things(in: selection).isEmpty else { return .nothing(.gone) }
        guard !isLocked(selection) else { return .nothing(.locked) }
        if case .screen = selection { return .nothing(.screen) }
        if let parent = laidOutParent(of: selection), let layout = node(parent)?.resolvedLayout {
            guard let aligned = Self.layout(layout, aligned: alignment) else {
                let takes = ElementLayout.Alignment.allCases.filter { Self.layout(layout, aligned: $0) != nil }
                return .nothing(.notTaken(parent: parent, takes: takes))
            }
            return .setsLayout(parent: parent, layout: aligned)
        }
        guard holdsSomethingInAFreeParent(selection) else { return .nothing(.allPlaced) }
        switch selection {
        case .element(let ref):
            guard case .screen = ref.host else { return .nothing(.offScreen) }
            return .withItsScreen(ref)
        case .several, .screen:
            return .withEachOther
        }
    }

    @discardableResult
    func lineUp(_ selection: CanvasSelection, _ alignment: ElementLayout.Alignment) -> Aligning {
        let decided = aligning(selection, alignment)
        switch decided {
        case .setsLayout(let parent, let layout): update(parent) { $0.layout = layout }
        case .withItsScreen(let ref): align(ref, alignment)
        case .withEachOther: alignInFreeParents(selection, alignment)
        case .nothing: break
        }
        return decided
    }

    func alignInFreeParents(_ selection: CanvasSelection, _ alignment: ElementLayout.Alignment) {
        lineUp(selection, moving: isInAFreeParent) { ElementLayout.aligned($0, alignment) }
    }

    func distributeInFreeParents(_ selection: CanvasSelection, _ distribution: ElementLayout.Distribution) {
        lineUp(selection, moving: isInAFreeParent) { ElementLayout.distributed($0, distribution) }
    }

    func holdsSomethingInAFreeParent(_ selection: CanvasSelection) -> Bool {
        things(in: selection).contains(where: isInAFreeParent)
    }

    private func isInAFreeParent(_ thing: CanvasSelection) -> Bool {
        guard case .element(let ref) = thing else { return true }
        return placed(ref).map { !$0.isLaidOut } ?? false
    }

    func laidOutParent(of selection: CanvasSelection) -> UUID? {
        var shared: NodeParent?
        for thing in things(in: selection) {
            guard case .element(let ref) = thing, let parent = parent(of: ref.node), shared == nil || shared == parent
            else { return nil }
            shared = parent
        }
        let id: UUID? = switch shared {
        case .node(let id): id
        case .screen(let screenID): treeScreen(screenID)?.root.id
        case .canvas, nil: nil
        }
        guard let id, let holder = node(id), holder.isContainer, holder.resolvedLayout != .free else { return nil }
        return id
    }

    private static func layout(_ layout: LayerNode.Layout, aligned alignment: ElementLayout.Alignment) -> LayerNode.Layout? {
        let (across, down): (LayerNode.Edge3?, LayerNode.Edge3?) = switch alignment {
        case .left: (.start, nil)
        case .centerX: (.center, nil)
        case .right: (.end, nil)
        case .top: (nil, .start)
        case .centerY: (nil, .center)
        case .bottom: (nil, .end)
        }
        func aligned(_ alignment: LayerNode.Alignment) -> LayerNode.Alignment {
            LayerNode.Alignment(horizontal: across ?? alignment.horizontal, vertical: down ?? alignment.vertical)
        }
        switch layout {
        case .free:
            return nil
        case .stack(var stack):
            guard let edge = stack.axis == .vertical ? across : down else { return nil }
            stack.alignment = LayerNode.CrossAlignment(edge)
            return .stack(stack)
        case .grid(var grid):
            grid.alignment = aligned(grid.alignment)
            return .grid(grid)
        case .overlay(let alignment):
            return .overlay(aligned(alignment))
        }
    }
}
