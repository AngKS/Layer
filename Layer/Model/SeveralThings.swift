import CoreGraphics
import Foundation

extension DesignStore {
    func canvasShape(of selection: CanvasSelection) -> TurnedRect? {
        switch selection {
        case .element(let ref):
            return placed(ref)?.canvasShape
        case .screen(let id):
            return treeScreen(id).map { TurnedRect(rect: $0.canvasFrame(on: tree.device(of: $0)), degrees: 0) }
        case .several:
            return nil
        }
    }

    func canvasFrame(of selection: CanvasSelection) -> CGRect? {
        switch selection {
        case .element, .screen:
            return canvasShape(of: selection)?.bounds
        case .several(let things):
            let frames = things.compactMap(canvasFrame(of:))
            return frames.dropFirst().reduce(frames.first) { $0?.union($1) }
        }
    }

    func isLocked(_ selection: CanvasSelection) -> Bool {
        switch selection {
        case .element(let ref): placed(ref)?.isLocked == true
        case .screen(let id): treeScreen(id)?.isLocked == true
        case .several(let things): things.allSatisfy(isLocked)
        }
    }

    func things(in selection: CanvasSelection?) -> [CanvasSelection] {
        #if DEBUG
        CanvasWork.thingsListed += 1
        #endif
        guard let selection else { return [] }
        let picked = selection.things
        guard picked.count > 1 else { return Array(picked.filter { canvasFrame(of: $0) != nil }) }
        let memo = index, screens = tree.screens
        let screenRank = Dictionary(screens.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        var ordered: [CanvasSelection] = screens.map { .screen($0.id) }.filter(picked.contains)
        var elements: [(rank: Int, path: [Int], ref: NodeRef)] = []
        for case .element(let ref) in picked {
            guard let entry = memo[ref.node], !entry.path.isEmpty, entry.host == ref.host else { continue }
            let rank = switch entry.host {
            case .screen(let id): screenRank[id] ?? screens.count
            case .canvas: screens.count
            }
            elements.append((rank, entry.path, ref))
        }
        elements.sort { $0.rank != $1.rank ? $0.rank < $1.rank : $0.path.lexicographicallyPrecedes($1.path) }
        let selected = Set(elements.map(\.ref.node))
        for element in elements where memo.ancestors(of: element.ref.node).allSatisfy({ !selected.contains($0) }) {
            ordered.append(.element(element.ref))
        }
        return ordered
    }

    func canvasFrames(besides things: Set<CanvasSelection>) -> [CGRect] {
        let tree = tree
        var moving: Set<UUID> = []
        for case .element(let ref) in things { moving.insert(ref.node) }
        var frames: [CGRect] = []
        func visit(_ node: LayerNode, in space: TreeIndex.OwnSpace, on host: NodeRef.Host, at placement: Placement) {
            guard !node.isHidden else { return }
            let placed = space.placing(node)
            guard node.isContainer else {
                guard !things.contains(.element(NodeRef(host: host, node: node.id))) else { return }
                let shape = TurnedRect(rect: placed.frame, degrees: Rotation.kept(placed.degrees) ?? 0)
                frames.append(placement.canvasRect(for: shape.bounds))
                return
            }
            guard !moving.contains(node.id) else { return }
            for child in node.children { visit(child, in: placed.space, on: host, at: placement) }
        }
        for screen in tree.screens where !things.contains(.screen(screen.id)) {
            let placement = screen.placement
            frames.append(screen.canvasFrame(on: tree.device(of: screen)))
            let root = TreeIndex.OwnSpace.host.placing(screen.root).space
            for node in screen.root.children { visit(node, in: root, on: .screen(screen.id), at: placement) }
        }
        for node in tree.canvas {
            let scale = node.scale.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1
            visit(node, in: .host, on: .canvas, at: Placement(origin: .zero, scale: scale))
        }
        return frames
    }

    func position(_ origins: [CanvasSelection: CGPoint]) {
        var containers: [(host: TreeIndex.Host, path: [Int], origin: CGPoint)] = []
        var placings: [Placing] = []
        var screens: [TreeScreen.ID: CGPoint] = [:]
        let alone = Set(things(in: CanvasSelection(origins.keys)))
        for (thing, origin) in origins where alone.contains(thing) {
            switch thing {
            case .element(let ref):
                guard let placed = placed(ref), !placed.isLocked else { continue }
                let box = placed.canvasShape.bounds
                let target = placed.placement.localPoint(for: origin), current = placed.placement.localPoint(for: box.origin)
                let distance = CGSize(width: target.x - current.x, height: target.y - current.y)
                guard placed.node.isContainer, !placed.isLaidOut else {
                    if let placing = placing(ref.node, at: placed.frame.offsetBy(dx: distance.width, dy: distance.height)) {
                        placings.append(placing)
                    }
                    continue
                }
                guard let entry = index[ref.node], let moved = self.origin(of: ref.node, movedBy: distance) else { continue }
                let landed = CGPoint(x: moved.x.rounded(), y: moved.y.rounded())
                if landed != placed.node.frame.origin { containers.append((entry.host, entry.path, landed)) }
            case .screen(let id):
                guard let screen = treeScreen(id), screen.isLocked != true else { continue }
                let landed = CGPoint(x: origin.x.rounded(), y: origin.y.rounded())
                if landed != screen.origin { screens[id] = landed }
            case .several:
                continue
            }
        }
        guard !containers.isEmpty || !placings.isEmpty || !screens.isEmpty else { return }
        #if DEBUG
        let version = contentVersion
        #endif
        apply { content in
            for container in containers {
                content.changeNode(on: container.host, at: container.path) { $0.frame.origin = container.origin }
            }
            for (id, origin) in screens {
                guard let index = content.screens.firstIndex(where: { $0.id == id }) else { continue }
                content.screens[index].origin = origin
            }
            Self.write(placings, to: &content)
        }
        #if DEBUG
        if contentVersion != version { ListWork.wrote(containers.count + placings.count) }
        #endif
    }

    func align(_ selection: CanvasSelection, _ alignment: ElementLayout.Alignment) {
        lineUp(selection) { ElementLayout.aligned($0, alignment) }
    }

    func distribute(_ selection: CanvasSelection, _ distribution: ElementLayout.Distribution) {
        lineUp(selection) { ElementLayout.distributed($0, distribution) }
    }

    func lineUp(_ selection: CanvasSelection, moving moves: (CanvasSelection) -> Bool = { _ in true }, _ rule: ([CGRect]) -> [CGRect]) {
        let placed = things(in: selection).compactMap { thing in canvasFrame(of: thing).map { (thing, $0) } }
        guard placed.count > 1 else { return }
        let arranged = rule(placed.map(\.1))
        var origins: [CanvasSelection: CGPoint] = [:]
        for (index, (thing, frame)) in placed.enumerated() where moves(thing) && !isClose(arranged[index].origin, frame.origin) {
            origins[thing] = arranged[index].origin
        }
        position(origins)
    }

    private func isClose(_ a: CGPoint, _ b: CGPoint) -> Bool {
        abs(a.x - b.x) < 0.01 && abs(a.y - b.y) < 0.01
    }

    func setLocked(_ isLocked: Bool, _ selection: CanvasSelection) {
        var nodes: [UUID] = []
        var screens: [TreeScreen.ID] = []
        for thing in things(in: selection) {
            switch thing {
            case .element(let ref): nodes.append(ref.node)
            case .screen(let id): screens.append(id)
            case .several: continue
            }
        }
        setOwnLocks(isLocked, nodes: nodes, screens: screens)
    }

    func setOwnLocks(_ isLocked: Bool, nodes: [UUID], screens: [TreeScreen.ID]) {
        let memo = index
        var seen: Set<UUID> = []
        let places = nodes.compactMap { id -> (host: TreeIndex.Host, path: [Int])? in
            guard seen.insert(id).inserted, let entry = memo[id], !entry.path.isEmpty else { return nil }
            return (entry.host, entry.path)
        }
        guard !places.isEmpty || !screens.isEmpty else { return }
        changeTree(writing: places.count) { tree in
            for place in places { tree.changeNode(on: place.host, at: place.path) { $0.isLocked = isLocked } }
            for id in screens {
                guard let index = tree.screens.firstIndex(where: { $0.id == id }) else { continue }
                tree.screens[index].isLocked = isLocked ? true : nil
            }
        }
    }

    @discardableResult
    func duplicate(_ selection: CanvasSelection) -> CanvasSelection? {
        let originals = things(in: selection)
        let screenFrames = originals.compactMap { thing -> CGRect? in
            if case .screen(let id) = thing { treeScreen(id).map { $0.canvasFrame(on: tree.device(of: $0)) } } else { nil }
        }
        let shift = screenFrames.dropFirst().reduce(screenFrames.first) { $0?.union($1) }.map { $0.width + 60 } ?? 0
        var copies: [CanvasSelection] = []
        asOneStep {
            for thing in originals {
                switch thing {
                case .element(let ref):
                    if let copy = duplicate(node: ref.node) { copies.append(.element(NodeRef(host: ref.host, node: copy))) }
                case .screen(let id):
                    guard let original = treeScreen(id), let copy = duplicateTreeScreen(id) else { continue }
                    updateTreeScreen(copy) { $0.origin.x = original.origin.x + shift }
                    copies.append(.screen(copy))
                case .several:
                    continue
                }
            }
        }
        return CanvasSelection(copies)
    }

    func delete(_ selection: CanvasSelection) {
        let things = things(in: selection).filter { !isLocked($0) }
        asOneStep {
            delete(nodes: Set(things.compactMap { thing -> UUID? in
                if case .element(let ref) = thing { ref.node } else { nil }
            }))
            for case .screen(let id) in things { deleteScreen(id) }
        }
    }

    func rehost(_ selection: CanvasSelection) -> CanvasSelection? {
        var rehomed: [CanvasSelection] = []
        asOneStep {
            for thing in things(in: selection) {
                if case .element(let ref) = thing {
                    rehomed.append(.element(rehost(ref)))
                } else {
                    rehomed.append(thing)
                }
            }
        }
        return CanvasSelection(rehomed)
    }
}
