import CoreGraphics
import Foundation

enum TreeDrop {
    enum Target: Equatable, Sendable {
        case insert(into: NodeParent, at: Int, line: TurnedRect)
        case free(on: TreeIndex.Host)
    }

    static let noLine = TurnedRect(rect: .zero, degrees: 0)

    static let lineWidth: CGFloat = 2

    static func target(for id: UUID, at point: CGPoint, centre: CGPoint, in content: TreeContent, index: TreeIndex,
                       startBoxes: [UUID: TurnedRect] = [:]) -> Target {
        guard let entry = index[id], let node = index.node(id, in: content) else { return .free(on: .canvas) }
        let parentIsFree = entry.parent.flatMap { index.node($0, in: content) }.map { $0.resolvedLayout == .free } ?? true
        let held = Held(node)
        let mover = Mover(id: id, parent: entry.parent, siblingIndex: entry.siblingIndex, levels: held.levels,
                          goesOnScreens: held.goesOnScreens, holdsDrawing: held.holdsDrawing,
                          freeHolders: parentIsFree ? Set(index.ancestors(of: id)) : [])
        let search = Search(mover: mover, point: point, content: content, index: index, startBoxes: startBoxes)

        for top in content.canvas.reversed() where top.isContainer && top.id != id && !top.isHidden {
            guard let entry = index[top.id], search.holds(top, entry: entry, placement: nil) else { continue }
            let scale = Self.drawn(top.scale)
            if let found = search.deepest(in: top, parent: .node(top.id), host: .canvas, placement: nil, scale: scale) {
                return found
            }
            if search.keeps(top) { return .free(on: .canvas) }
            break
        }
        for screen in content.screens.reversed() {
            let device = content.device(of: screen)
            guard screen.canvasFrame(on: device).contains(point) else { continue }
            if let found = search.deepest(in: screen.root, parent: .screen(screen.id), host: .screen(screen.id),
                                          placement: screen.placement, scale: Self.drawn(screen.scale)) {
                return found
            }
            break
        }
        guard mover.goesOnScreens else { return .free(on: .canvas) }
        guard let under = content.screens.last(where: { $0.canvasFrame(on: content.device(of: $0)).contains(centre) })
        else { return .free(on: .canvas) }
        let atCentre = Search(mover: mover, point: centre, content: content, index: index, startBoxes: startBoxes)
        return atCentre.taking(under.root, as: .screen(under.id), host: .screen(under.id), placement: under.placement,
                               scale: Self.drawn(under.scale)) ?? .free(on: .screen(under.id))
    }

    static func slot(for point: CGPoint, among children: [LayerNode], skipping: UUID, layout: LayerNode.Layout) -> Int {
        let staying = children.filter { $0.id != skipping }
        let isAfter = order(of: staying.filter { !$0.isHidden }, layout: layout, point: point)
        return staying.firstIndex { !$0.isHidden && isAfter($0) } ?? staying.count
    }

    private struct Held {
        var levels = 0
        var goesOnScreens: Bool
        var holdsDrawing: Bool

        init(_ node: LayerNode) {
            goesOnScreens = node.kind.belongsOnScreens
            holdsDrawing = node.kind == .drawing
            for child in node.children {
                let inside = Held(child)
                levels = max(levels, 1 + inside.levels)
                goesOnScreens = goesOnScreens && inside.goesOnScreens
                holdsDrawing = holdsDrawing || inside.holdsDrawing
            }
        }
    }

    private struct Mover {
        var id: UUID
        var parent: UUID?
        var siblingIndex: Int
        var levels: Int
        var goesOnScreens: Bool
        var holdsDrawing: Bool
        var freeHolders: Set<UUID>
    }

    private struct Search {
        let mover: Mover
        let point: CGPoint
        let content: TreeContent
        let index: TreeIndex
        let startBoxes: [UUID: TurnedRect]

        func deepest(in container: LayerNode, parent: NodeParent, host: TreeIndex.Host, placement: Placement?,
                     scale: CGFloat) -> Target? {
            for child in container.children.reversed() where child.isContainer && !child.isHidden && child.id != mover.id {
                guard let entry = index[child.id], holds(child, entry: entry, placement: placement) else { continue }
                if let found = deepest(in: child, parent: .node(child.id), host: host, placement: placement, scale: scale) {
                    return found
                }
                if keeps(child) { return .free(on: host) }
                break
            }
            return taking(container, as: parent, host: host, placement: placement, scale: scale)
        }

        func keeps(_ container: LayerNode) -> Bool {
            container.resolvedLayout == .free && mover.freeHolders.contains(container.id)
        }

        func holds(_ container: LayerNode, entry: TreeIndex.Entry, placement: Placement?) -> Bool {
            let shape = keeps(container) ? startBoxes[container.id] ?? canvasShape(of: entry, placement: placement)
                : canvasShape(of: entry, placement: placement)
            return shape.contains(point)
        }

        func taking(_ container: LayerNode, as parent: NodeParent, host: TreeIndex.Host, placement: Placement?,
                            scale: CGFloat) -> Target? {
            guard let entry = index[container.id], !entry.isLockedWithAncestors, !entry.isHiddenWithAncestors,
                  entry.depth + 1 + mover.levels <= TreeRules.maximumDepth, !mover.holdsDrawing else { return nil }
            if case .screen = host, !mover.goesOnScreens { return nil }
            let layout = container.resolvedLayout
            switch layout {
            case .free:
                return nil
            case .overlay:
                guard container.id == mover.parent else { return nil }
                return .insert(into: parent, at: mover.siblingIndex, line: TreeDrop.noLine)
            case .stack, .grid:
                var own = placement.map { $0.localPoint(for: point) } ?? point
                own = own.applying(entry.toHost.inverted())
                let at = TreeDrop.slot(for: own, among: container.children, skipping: mover.id, layout: layout)
                let line = TreeDrop.line(at: own, in: container, skipping: mover.id)
                return .insert(into: parent, at: at, line: turned(line, entry: entry, placement: placement, scale: scale))
            }
        }

        private func turned(_ line: CGRect, entry: TreeIndex.Entry, placement: Placement?, scale: CGFloat) -> TurnedRect {
            var centre = CGPoint(x: line.midX, y: line.midY).applying(entry.toHost)
            if let placement { centre = placement.canvasPoint(for: centre) }
            let isAcross = line.width <= line.height
            let size = isAcross ? CGSize(width: TreeDrop.lineWidth, height: line.height * scale)
                : CGSize(width: line.width * scale, height: TreeDrop.lineWidth)
            return TurnedRect(rect: CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2,
                                           width: size.width, height: size.height),
                              degrees: entry.hostShape.degrees)
        }

        private func canvasShape(of entry: TreeIndex.Entry, placement: Placement?) -> TurnedRect {
            guard let placement else { return entry.hostShape }
            return TurnedRect(rect: placement.canvasRect(for: entry.hostShape.rect), degrees: entry.hostShape.degrees)
        }
    }

    private static func order(of shown: [LayerNode], layout: LayerNode.Layout, point: CGPoint) -> (LayerNode) -> Bool {
        switch layout {
        case .free, .overlay:
            return { _ in false }
        case .stack(let stack):
            return stack.axis == .horizontal ? { point.x < $0.frame.midX } : { point.y < $0.frame.midY }
        case .grid:
            let rows = TreeEdit.readingRows(shown)
            var rowOf: [UUID: Int] = [:]
            for (number, row) in rows.enumerated() { for node in row { rowOf[node.id] = number } }
            let band = band(of: point, in: rows)
            return { node in
                let row = rowOf[node.id] ?? 0
                return row > band || (row == band && point.x < node.frame.midX)
            }
        }
    }

    private static func band(of point: CGPoint, in rows: [[LayerNode]]) -> Int {
        rows.lastIndex { row in (row.map(\.frame.minY).min() ?? 0) <= point.y } ?? 0
    }

    private static func line(at point: CGPoint, in container: LayerNode, skipping: UUID) -> CGRect {
        let shown = container.children.filter { $0.id != skipping && !$0.isHidden }
        let padding = container.padding
        let inside = CGRect(x: padding.leading, y: padding.top,
                            width: max(container.frame.width - padding.leading - padding.trailing, 0),
                            height: max(container.frame.height - padding.top - padding.bottom, 0))
        switch container.resolvedLayout {
        case .stack(let stack) where stack.axis == .horizontal:
            let isAfter = order(of: shown, layout: container.resolvedLayout, point: point)
            return across(shown, splitBy: isAfter, spacing: stack.spacing, inside: inside, isRow: true)
        case .stack(let stack):
            let isAfter = order(of: shown, layout: container.resolvedLayout, point: point)
            return across(shown, splitBy: isAfter, spacing: stack.spacing, inside: inside, isRow: false)
        case .grid(let grid):
            let rows = TreeEdit.readingRows(shown)
            guard !rows.isEmpty else { return across([], splitBy: { _ in false }, spacing: 0, inside: inside, isRow: true) }
            let row = rows[band(of: point, in: rows)]
            return across(row, splitBy: { point.x < $0.frame.midX }, spacing: grid.columnSpacing, inside: inside, isRow: true)
        case .free, .overlay:
            return .zero
        }
    }

    private static func across(_ nodes: [LayerNode], splitBy isAfter: (LayerNode) -> Bool, spacing: CGFloat,
                               inside: CGRect, isRow: Bool) -> CGRect {
        let split = nodes.firstIndex(where: isAfter) ?? nodes.count
        let before = split > 0 ? nodes[split - 1].frame : nil
        let after = split < nodes.count ? nodes[split].frame : nil
        let along: CGFloat = switch (before, after) {
        case let (before?, after?): isRow ? (before.maxX + after.minX) / 2 : (before.maxY + after.minY) / 2
        case let (before?, nil): isRow ? before.maxX + spacing / 2 : before.maxY + spacing / 2
        case let (nil, after?): isRow ? after.minX - spacing / 2 : after.minY - spacing / 2
        case (nil, nil): isRow ? inside.minX : inside.minY
        }
        let reach = nodes.map(\.frame).reduce(nil as CGRect?) { $0?.union($1) ?? $1 } ?? inside
        return isRow ? CGRect(x: along, y: reach.minY, width: 0, height: reach.height)
            : CGRect(x: reach.minX, y: along, width: reach.width, height: 0)
    }

    private static func drawn(_ scale: CGFloat?) -> CGFloat {
        scale.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1
    }
}
