import CoreGraphics
import Foundation

enum SketchedNode {
    struct Made: Equatable, Sendable {
        var node: LayerNode
        var landing: SketchLanding
        var takes: [UUID]
        var behind: UUID? = nil
    }

    static func make(_ kind: ElementKind, sketch: CGRect, in content: TreeContent, index: TreeIndex,
                     confidence: Double, decidedBy: LayerNode.DecidedBy) -> Made? {
        guard let landing = SketchLanding.of(sketch, in: content, index: index, forCard: kind == .card),
              let screen = content.screens.first(where: { $0.id == landing.screen }),
              let parent = landing.parent == screen.root.id ? screen.root : index.node(landing.parent, in: content)
        else { return nil }
        let device = content.device(of: screen)
        let intent = LayerNode.SketchIntent(sketched: screen.placement.localRect(for: sketch), on: device.size,
                                            margin: device.margin, confidence: confidence, decidedBy: decidedBy)
        return build(kind, intent: intent, landing: landing, parent: parent, depth: index[parent.id]?.depth ?? 0, screen: screen,
                     content: content)
    }

    static func remade(_ node: LayerNode, as kind: ElementKind, fallback: CGRect?, in content: TreeContent,
                       index: TreeIndex) -> Made? {
        guard let entry = index[node.id], case .screen(let screenID) = entry.host, let parentID = entry.parent,
              let screen = content.screens.first(where: { $0.id == screenID }),
              let held = parentID == screen.root.id ? screen.root : index.node(parentID, in: content),
              let at = held.children.firstIndex(where: { $0.id == node.id }),
              let drawn = node.sketch?.originalBounds ?? fallback
        else { return nil }
        var parent = held
        release(node, from: &parent)
        let device = content.device(of: screen)
        let isLaidOut = parent.resolvedLayout != .free
        let slot = kind == .card && !isLaidOut ? nil : at
        guard let landing = SketchLanding.within(held, on: screen, drawn: drawn, slot: slot, in: content, index: index)
        else { return nil }
        var intent = node.sketch ?? LayerNode.SketchIntent(sketched: drawn, on: device.size, margin: device.margin,
                                                           confidence: 1, decidedBy: .asked)
        intent.confidence = 1
        intent.decidedBy = .asked

        var made = build(kind, intent: intent, landing: landing, parent: parent, depth: entry.depth - 1, screen: screen,
                         content: content, without: node.id)
        made.node.id = node.id
        made.node.name = node.name
        made.node.isLocked = node.isLocked
        if kind.hasText, node.kind.hasText, node.content.text != node.kind.placeholder {
            made.node.content.text = node.content.text
        }
        return made
    }

    static func replacing(_ id: UUID, with made: Made, in root: LayerNode) -> LayerNode {
        var root = root
        _ = swap(id, for: made, in: &root)
        return root
    }

    private static func build(_ kind: ElementKind, intent: LayerNode.SketchIntent, landing: SketchLanding,
                              parent: LayerNode, depth: Int, screen: TreeScreen, content: TreeContent,
                              without: UUID? = nil) -> Made {
        let device = content.device(of: screen)
        let standIn = parent.id == screen.root.id ? device
            : DeviceFrame.custom(name: parent.kind.rawValue, size: parent.frame.size, family: device.family)

        var node: LayerNode
        var landing = landing
        var takes: [UUID] = []
        var behind: UUID?
        if kind == .card {
            (node, takes, behind) = card(in: parent, at: depth, landing: landing, tokens: content.settings.tokens)
            if landing.isLaidOut, let first = takes.first {
                landing.index = parent.children.firstIndex { $0.id == first }
            } else if landing.isLaidOut, intent.placement == .proportional {
                node.width = LayerNode.Sizing(.fill(weight: 1))
            }
        } else {
            node = leaf(kind, in: parent, landing: landing, on: standIn, tokens: content.settings.tokens)
            if kind == .button, hasFilledButton(screen.root, except: without) {
                node.content.buttonLook = .bordered
                node.content.text = "Cancel"
            }
            if landing.isLaidOut { size(&node, likeTheNearestOf: parent, to: landing.local) }
        }
        node.sketch = intent
        return Made(node: node, landing: landing, takes: takes, behind: behind)
    }

    static func inserting(_ made: Made, into root: LayerNode) -> LayerNode {
        var root = root
        _ = put(made, in: &root)
        return root
    }

    private static func leaf(_ kind: ElementKind, in parent: LayerNode, landing: SketchLanding, on device: DeviceFrame,
                             tokens: DesignTokens) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.content.text = kind.placeholder
        let laid = landing.isLaidOut
            ? ElementLayout.sketched(kind, sketch: landing.local)
            : ElementLayout.sketched(kind, sketch: landing.local, on: device,
                                     among: parent.children.filter { !$0.isHidden }.map(\.frame))
        node.frame = laid.frame
        if !landing.isLaidOut { node.style.textAlignment = laid.alignment }
        if node.frame.size.width < 1 {
            let width = kind.spec.minimumSize.width
            node.frame = CGRect(x: (landing.local.midX - width / 2).rounded(), y: node.frame.minY, width: width,
                                height: node.frame.height)
        }
        if kind == .title { node.style.fontSize = ElementLayout.sketchedTitleSize(height: laid.frame.height, tokens: tokens) }
        return node
    }

    private static func card(in parent: LayerNode, at depth: Int, landing: SketchLanding,
                             tokens: DesignTokens) -> (LayerNode, takes: [UUID], behind: UUID?) {
        var node = LayerNode(kind: .card)
        node.padding = LayerNode.Padding(all: tokens.card.padding)
        let drawn = landing.local
        let minX = drawn.minX.rounded(), minY = drawn.minY.rounded()
        node.frame = CGRect(x: minX, y: minY, width: drawn.maxX.rounded() - minX, height: drawn.maxY.rounded() - minY)
        guard !landing.isLaidOut else {
            let (held, takes) = inPlace(node, drawn: drawn, in: parent, at: depth)
            return (held, takes, nil)
        }
        let enclosed = Set(SketchLanding.enclosed(by: drawn, in: parent))
        let taken = parent.children.filter { enclosed.contains($0.id) && fitsInACard($0, at: depth) }
        if let box = TreeEdit.shapesBox(of: taken) { node.frame = node.frame.union(box).integral }
        let takes = taken.map(\.id)
        return (node, takes, behind(node.frame, taking: Set(takes), among: parent.children))
    }

    private static func inPlace(_ card: LayerNode, drawn: CGRect, in parent: LayerNode,
                                at depth: Int) -> (LayerNode, takes: [UUID]) {
        guard let takes = SketchLanding.takenInPlace(by: drawn, in: parent), !takes.isEmpty else { return (card, []) }
        let taking = Set(takes)
        let taken = parent.children.filter { taking.contains($0.id) }
        guard taken.allSatisfy({ fitsInACard($0, at: depth) }) else { return (card, []) }

        var node = card
        var axis: LayerNode.Axis?
        switch parent.resolvedLayout {
        case .stack(let stack):
            node.layout = .stack(LayerNode.Stack(axis: stack.axis, spacing: stack.spacing, alignment: stack.alignment))
            axis = stack.axis
        case .overlay(let alignment):
            node.layout = .overlay(alignment)
        case .grid(let grid):
            node.layout = .overlay(grid.alignment)
        case .free:
            return (card, [])
        }
        func sizing(_ length: KeyPath<LayerNode, LayerNode.Sizing>, along: Bool,
                    otherwise: LayerNode.Sizing.Mode) -> LayerNode.Sizing {
            let weights = taken.compactMap { thing -> CGFloat? in
                if case .fill(let weight) = thing[keyPath: length].mode { weight } else { nil }
            }
            if weights.isEmpty { return LayerNode.Sizing(otherwise) }
            if taken.count == 1 { return taken[0][keyPath: length] }
            return LayerNode.Sizing(.fill(weight: along ? weights.reduce(0, +) : 1))
        }
        let held = taken.dropFirst().reduce(taken[0].frame) { $0.union($1.frame) }
        let extent = horizontalExtent(of: held, in: parent)
        node.width = sizing(\.width, along: axis == .horizontal, otherwise: .fixed)
        node.height = sizing(\.height, along: axis == .vertical, otherwise: .fit)
        let fitted = narrowed(taken, into: extent, sideBySide: axis == .horizontal, padding: &node.padding)
        node.frame = CGRect(x: held.minX, y: held.minY, width: extent,
                            height: held.height + node.padding.top + node.padding.bottom)
        node.children = fitted.map { thing in
            var inside = thing
            inside.frame.origin = CGPoint(x: thing.frame.minX - held.minX + node.padding.leading,
                                          y: thing.frame.minY - held.minY + node.padding.top)
            return inside
        }
        return (node, takes)
    }

    private static func horizontalExtent(of held: CGRect, in parent: LayerNode) -> CGFloat {
        guard case .grid(let grid) = parent.resolvedLayout else { return held.width }
        let column = LayoutEngine.columnWidth(grid, parent.frame.width - parent.padding.leading - parent.padding.trailing)
        return column.isFinite && column > 0 ? column : held.width
    }

    private static let narrowest = TreeValidator.smallestControlHeight

    private static func narrowed(_ taken: [LayerNode], into extent: CGFloat, sideBySide: Bool,
                                 padding: inout LayerNode.Padding) -> [LayerNode] {
        func fills(_ thing: LayerNode) -> Bool {
            if case .fill = thing.width.mode { true } else { false }
        }
        let wanted = padding.leading + padding.trailing
        var fitted = taken
        if sideBySide {
            let giving = taken.contains(where: fills) ? taken.indices.filter { fills(taken[$0]) } : Array(taken.indices)
            let spare = giving.map { max(0, (taken[$0].frame.width - narrowest).rounded(.down)) }
            let given = min(wanted, spare.reduce(0, +))
            cut(&padding, to: given)
            guard given > 0 else { return fitted }
            let total = spare.reduce(0, +)
            var shares = spare.map { ($0 * given / total).rounded(.down) }
            var left = given - shares.reduce(0, +)
            for place in shares.indices where left > 0 && shares[place] < spare[place] {
                shares[place] += 1
                left -= 1
            }
            for (place, index) in giving.enumerated() where shares[place] > 0 {
                if !fills(fitted[index]) { fitted[index].width.mode = .fixed }
                fitted[index].frame.size.width -= shares[place]
            }
            return fitted
        }
        let widest = taken.map(\.frame.width).max() ?? 0
        let room = max(extent - min(widest, narrowest), 0)
        cut(&padding, to: min(wanted, room.rounded(.down)))
        let inside = extent - padding.leading - padding.trailing
        for index in fitted.indices where fitted[index].frame.width > inside + 0.5 {
            if !fills(fitted[index]) { fitted[index].width.mode = .fill(weight: 1) }
            fitted[index].frame.size.width = inside
        }
        return fitted
    }

    private static func cut(_ padding: inout LayerNode.Padding, to across: CGFloat) {
        guard across < padding.leading + padding.trailing else { return }
        padding.leading = (across / 2).rounded(.down)
        padding.trailing = across - padding.leading
    }

    private static func fitsInACard(_ thing: LayerNode, at depth: Int) -> Bool {
        depth + 2 + TreeEdit.levels(below: thing) <= TreeRules.maximumDepth
    }

    private static func behind(_ box: CGRect, taking: Set<UUID>, among children: [LayerNode]) -> UUID? {
        let shapes = children.map { TreeEdit.shapesBox(of: [$0]) ?? $0.frame }
        let takenAt = children.indices.filter { taking.contains(children[$0].id) }
        let staying = children.indices.filter { !taking.contains(children[$0].id) }
        func isDrawn(_ at: Int) -> Bool { !children[at].isHidden }
        var wasSeen = TreeEdit.Seen(shapes: shapes, drawn: children.map { !$0.isHidden })

        let floor = staying.lastIndex { at in
            isDrawn(at) && (shapes[at].contains(box) || takenAt.contains { $0 > at && overlaps(shapes[at], shapes[$0]) })
        } ?? -1
        let ruled = staying.indices.first { $0 > floor && isDrawn(staying[$0]) && overlaps(shapes[staying[$0]], box) }
            ?? staying.count

        let lowest = 1 + (staying.lastIndex { at in
            isDrawn(at) && (shapes[at].contains(box)
                || takenAt.contains { $0 > at && shapes[at].contains(shapes[$0]) && wasSeen($0) })
        } ?? -1)
        let highest = staying.firstIndex { box.contains(shapes[$0]) && wasSeen($0) } ?? staying.count
        let slot = TreeEdit.slot(ruled, movedInto: lowest, highest)
        return slot < staying.count ? children[staying[slot]].id : nil
    }

    private static func size(_ node: inout LayerNode, likeTheNearestOf parent: LayerNode, to sketch: CGRect) {
        let centre = CGPoint(x: sketch.midX, y: sketch.midY)
        func distance(_ sibling: LayerNode) -> CGFloat {
            hypot(sibling.frame.midX - centre.x, sibling.frame.midY - centre.y)
        }
        let alike = parent.children.filter { $0.kind == node.kind && !$0.isHidden }
        if let nearest = alike.min(by: { distance($0) < distance($1) }) {
            node.width = nearest.width
            node.height = nearest.height
            node.frame.size = nearest.frame.size
        } else {
            (node.width, node.height) = NaturalSize.defaultSizing(for: node.kind)
        }
    }

    private static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        let shared = a.intersection(b)
        return !shared.isNull && shared.width > 0 && shared.height > 0
    }

    private static func hasFilledButton(_ node: LayerNode, except: UUID? = nil) -> Bool {
        guard !node.isHidden else { return false }
        if node.id != except, node.kind == .button, (node.content.buttonLook ?? .filled) == .filled { return true }
        return node.children.contains { hasFilledButton($0, except: except) }
    }

    private static func put(_ made: Made, in node: inout LayerNode) -> Bool {
        guard node.id == made.landing.parent else {
            for index in node.children.indices {
                if put(made, in: &node.children[index]) { return true }
            }
            return false
        }
        var added = made.node
        var children = node.children
        if !made.takes.isEmpty {
            let taking = Set(made.takes)
            if added.children.isEmpty {
                added.children = children.filter { taking.contains($0.id) }.map { child in
                    var held = child
                    held.frame.origin = CGPoint(x: child.frame.minX - added.frame.minX,
                                                y: child.frame.minY - added.frame.minY)
                    return held
                }
            }
            children.removeAll { taking.contains($0.id) }
        }
        let slot = made.behind.flatMap { behind in children.firstIndex { $0.id == behind } }
            ?? made.landing.index.map { min(max($0, 0), children.count) } ?? children.count
        children.insert(added, at: slot)
        TreeEdit.give(children, to: &node)
        return true
    }

    private static func release(_ old: LayerNode, from parent: inout LayerNode) {
        guard let at = parent.children.firstIndex(where: { $0.id == old.id }) else { return }
        let toParent = old.transformToParent
        let turn = old.rotation.flatMap { $0.isFinite ? $0 : nil } ?? 0
        let given = old.children.map { child -> LayerNode in
            var held = child
            let centre = CGPoint(x: child.frame.midX, y: child.frame.midY).applying(toParent)
            held.frame.origin = CGPoint(x: centre.x - child.frame.width / 2, y: centre.y - child.frame.height / 2)
            if turn != 0 { held.rotation = Rotation.kept((child.rotation ?? 0) + turn) }
            return held
        }
        var children = parent.children
        children.replaceSubrange(at...at, with: given)
        TreeEdit.give(children, to: &parent)
    }

    private static func swap(_ id: UUID, for made: Made, in node: inout LayerNode) -> Bool {
        guard node.id == made.landing.parent else {
            for index in node.children.indices {
                if swap(id, for: made, in: &node.children[index]) { return true }
            }
            return false
        }
        guard let old = node.children.first(where: { $0.id == id }) else { return false }
        release(old, from: &node)
        return put(made, in: &node)
    }
}
