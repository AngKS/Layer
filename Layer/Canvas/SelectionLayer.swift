import SwiftUI

struct SelectionLayer: View {
    static let space = "SelectionLayer"
    static let handleMark: CGFloat = 11
    static let handleTarget: CGFloat = 44
    static let handleOffset: CGFloat = 6
    static let smallestDragArea: CGFloat = 30
    @Environment(AppModel.self) private var model
    @State private var drags = CanvasDrags()

    var body: some View {
        let store = model.store
        let viewport = model.viewport
        let tree = store.tree
        let selectedTreeScreen = model.selectedScreenID.flatMap(store.treeScreen)
        let selected = model.selectedNode
        ZStack(alignment: .topLeading) {
            SelectionSummary()
            if let screen = selectedTreeScreen, model.tool != .hand {
                dragArea(viewport.viewRect(for: screen.canvasFrame(on: tree.device(of: screen))))
                    .onTapGesture(coordinateSpace: .named(Self.space)) { model.selectionAreaTapped(at: $0) }
                    .canvasDrag(drags, model: model, isEnabled: screen.isLocked != true) { drags.moveScreen(screen.id, model: model, owner: $0) }
            }
            if model.tool == .select {
                InViewport {
                    ElementTargets(drags: drags)
                }
            }

            if let selected, model.tool != .hand, model.tool == .draw || !selected.isPickedByItsFrame {
                let area = dragArea(viewport.viewRect(for: selected.placement.canvasRect(for: selected.frame)), degrees: selected.degrees)
                    .onTapGesture(coordinateSpace: .named(Self.space)) { model.selectionAreaTapped(at: $0) }
                if selected.node.isContainer {
                    area.canvasDrag(drags, model: model, isEnabled: !selected.isLocked) { drags.moveSelection(model: model, owner: $0) }
                } else {
                    area.canvasDrag(drags, model: model, isEnabled: !selected.isLocked) { owner in
                        drags.adjust(selected.ref, findsNewHome: true, model: model, owner: owner) { [drags] placed in
                            drags.moveRule(for: placed, model: model)
                        }
                    }
                }
            }

            if case .several = model.selection, model.tool != .hand {
                let things = model.selectedThings
                let isLocked = model.isSelectionLocked
                ForEach(things, id: \.self) { thing in
                    if let shape = store.canvasShape(of: thing).map(viewport.viewShape(for:)) {
                        dragArea(shape.rect, degrees: shape.degrees)
                            .onTapGesture(coordinateSpace: .named(Self.space)) { point in
                                if case .screen = thing { model.selectionAreaTapped(at: point) } else { model.targetTapped(thing, at: point) }
                            }
                            .canvasDrag(drags, model: model, isEnabled: !isLocked) { drags.moveSelection(model: model, owner: $0) }
                    }
                }
                if model.isAdjusting {
                    SnapGuidesOverlay(guides: drags.guides, placement: drags.guidePlacement, viewport: viewport)
                    if store.canvas.showsMeasurements, let area = store.canvasFrame(of: .several(Set(things))) {
                        let others = store.canvasFrames(besides: Set(things))
                        SpacingOverlay(guides: .measure(area, among: others, in: nil),
                                       placement: Placement(origin: .zero, scale: 1), screenFrame: area, viewport: viewport)
                    }
                }
                ForEach(things, id: \.self) { thing in
                    if let shape = store.canvasShape(of: thing).map(viewport.viewShape(for:)) {
                        outline(shape.rect, degrees: shape.degrees, radius: cornerRadius(of: thing) * viewport.scale)
                    }
                }
                if let shape = model.selectionShape {
                    groupOutline(viewport.viewShape(for: shape))
                }
            }

            if let screen = selectedTreeScreen {
                let device = tree.device(of: screen)
                if model.isAdjusting {
                    SnapGuidesOverlay(guides: drags.guides, placement: drags.guidePlacement, viewport: viewport)
                }
                outline(viewport.viewRect(for: screen.canvasFrame(on: device)), radius: device.cornerRadius * screen.scale * viewport.scale)
            }
            RotateKnob(drags: drags)
            if let selected {
                let shape = viewport.viewShape(for: selected.canvasShape)
                if model.isAdjusting, !model.isTurning, !drags.isLifting, store.canvas.showsMeasurements {
                    if case .screen(let id) = selected.ref.host, let screen = store.treeScreen(id) {
                        let device = tree.device(of: screen)
                        let others = store.leafBounds(on: selected.ref.host, besides: selected.ref.node, in: selected.placement)
                        SpacingOverlay(guides: .measure(TurnedRect(rect: selected.frame, degrees: selected.degrees).bounds, among: others,
                                                        in: CGRect(origin: .zero, size: device.size)),
                                       placement: screen.placement, screenFrame: screen.canvasFrame(on: device), viewport: viewport)
                    } else if case .canvas = selected.ref.host {
                        let others = store.leafBounds(on: .canvas, besides: selected.ref.node, in: selected.placement)
                        SpacingOverlay(guides: .measure(TurnedRect(rect: selected.frame, degrees: selected.degrees).bounds, among: others, in: nil),
                                       placement: selected.placement, screenFrame: selected.placement.canvasRect(for: selected.frame),
                                       viewport: viewport)
                    }
                }
                if model.isAdjusting {
                    SnapGuidesOverlay(guides: drags.guides, placement: drags.guidePlacement, viewport: viewport)
                }
                outline(
                    shape.rect, degrees: shape.degrees,
                    radius: selected.node.resolvedCornerRadius(tokens: tree.settings.tokens) * selected.placement.scale * viewport.scale
                )
                if selected.isLocked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Theme.accent.color, in: .circle)
                        .position(TurnedRect(rect: shape.rect.insetBy(dx: -4, dy: -4), degrees: shape.degrees).corner(.topRight))
                        .accessibilityLabel("Locked")
                } else {
                    ForEach(ElementLayout.Corner.allCases, id: \.self) { corner in
                        handle(corner, on: shape, for: selected, hovered: model.hoveredHandle == corner)
                    }
                }
            }
            LayoutDrag(drags: drags)
        }
        .coordinateSpace(.named(Self.space))
        .sensoryFeedback(.alignment, trigger: model.snappedTurn) { _, snapped in snapped != nil }
        .sensoryFeedback(.selection, trigger: model.tapSelectionChanges)
        .onAppear { model.drags = drags }
    }

    private func cornerRadius(of thing: CanvasSelection) -> CGFloat {
        let store = model.store
        switch thing {
        case .element(let ref):
            return store.placed(ref).map { $0.node.resolvedCornerRadius(tokens: store.tree.settings.tokens) * $0.placement.scale } ?? 0
        case .screen(let id):
            return store.treeScreen(id).map { store.tree.device(of: $0).cornerRadius * $0.scale } ?? 0
        case .several:
            return 0
        }
    }

    private func groupOutline(_ shape: TurnedRect) -> some View {
        let outer = shape.rect.insetBy(dx: -9, dy: -9)
        return RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(Theme.accent.color.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            .frame(width: outer.width, height: outer.height)
            .rotationEffect(.degrees(shape.degrees))
            .position(x: outer.midX, y: outer.midY)
            .allowsHitTesting(false)
    }

    private func dragArea(_ rect: CGRect, degrees: Double = 0) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .frame(width: max(rect.width, Self.smallestDragArea), height: max(rect.height, Self.smallestDragArea))
            .rotationEffect(.degrees(degrees))
            .position(x: rect.midX, y: rect.midY)
    }

    private func handle(_ corner: ElementLayout.Corner, on shape: TurnedRect, for selected: PlacedNode, hovered: Bool) -> some View {
        let point = TurnedRect(rect: shape.rect.insetBy(dx: -Self.handleOffset, dy: -Self.handleOffset), degrees: shape.degrees).corner(corner)
        let touch = Self.handleTouchArea(corner, on: shape)
        return ZStack {
            Circle()
                .fill(hovered ? Theme.accent.color : Theme.chrome)
                .overlay { Circle().strokeBorder(Theme.accent.color, lineWidth: hovered ? 2 : 1.5) }
                .frame(width: hovered ? Self.handleMark + 3 : Self.handleMark, height: hovered ? Self.handleMark + 3 : Self.handleMark)
                .position(point)
                .allowsHitTesting(false)
            Color.clear
                .contentShape(Rectangle())
                .frame(width: touch.rect.width, height: touch.rect.height)
                .rotationEffect(.degrees(touch.degrees))
                .position(touch.centre)
            .onContinuousHover(coordinateSpace: .named(Self.space)) { phase in
                switch phase {
                case .active: if model.hoveredHandle != corner { model.hoveredHandle = corner }
                case .ended: if model.hoveredHandle == corner { model.hoveredHandle = nil }
                }
            }
            .canvasDrag(drags, model: model) { drags.resize(selected.ref, from: corner, touching: touch, model: model, owner: $0) }
            .onStillTouch(in: Self.space) { model.handleTapped(at: $0, on: touch) }
        }
    }

    static func handleTouchArea(_ corner: ElementLayout.Corner, on shape: TurnedRect) -> TurnedRect {
        let outward = handleOffset + handleTarget / 2, inward = handleTarget / 2 - handleOffset
        let size = shape.rect.size
        let spared = max(min(inward, (max(size.width, size.height) - smallestDragArea) / 2), 0)
        let reach = size.width >= size.height ? CGSize(width: spared, height: inward) : CGSize(width: inward, height: spared)
        let centre = TurnedRect(
            rect: shape.rect.insetBy(dx: (reach.width - outward) / 2, dy: (reach.height - outward) / 2), degrees: shape.degrees
        ).corner(corner)
        let area = CGSize(width: outward + reach.width, height: outward + reach.height)
        return TurnedRect(
            rect: CGRect(x: centre.x - area.width / 2, y: centre.y - area.height / 2, width: area.width, height: area.height),
            degrees: shape.degrees
        )
    }

    private func outline(_ rect: CGRect, degrees: Double = 0, radius: CGFloat) -> some View {
        let outer = rect.insetBy(dx: -3, dy: -3)
        return RoundedRectangle(cornerRadius: radius + 3, style: .continuous)
            .strokeBorder(Theme.accent.color, lineWidth: 1.5)
            .frame(width: outer.width, height: outer.height)
            .rotationEffect(.degrees(degrees))
            .position(x: outer.midX, y: outer.midY)
            .allowsHitTesting(false)
    }
}

struct SelectionSummary: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let summary = Self.value(for: model) {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityLabel("Selection")
                .accessibilityValue(summary)
                .accessibilityIdentifier("Selection")
                .accessibilityActions {
                    if model.canTurnSelection {
                        Button("Rotate 15° clockwise") { model.rotateSelection(by: 15) }
                        Button("Rotate 15° counterclockwise") { model.rotateSelection(by: -15) }
                        Button("Reset rotation") { model.resetSelectionRotation() }
                    }
                }
        }
    }
}

extension SelectionSummary {
    @MainActor static func value(for model: AppModel) -> String? {
        if case .several(let things) = model.selection, let area = model.store.canvasFrame(of: .several(things)) {
            return "\(things.count) items · \(area.width.rounded().wholePoints) × \(area.height.rounded().wholePoints)"
        }
        if let selected = model.selectedNode {
            let node = selected.node
            let size = "\(selected.frame.width.wholePoints) × \(selected.frame.height.wholePoints)"
            if node.kind == .drawing {
                let strokes = node.content.ink.flatMap { DecodedInk.drawing(node.id, ink: $0) }?.strokes.count ?? 0
                return strokes == 1 ? "Drawing · 1 stroke" : "Drawing · \(strokes) strokes"
            }
            return node.isContainer ? "\(node.kindName) · \(size)" : size
        }
        if let id = model.selectedScreenID, let screen = model.store.treeScreen(id) {
            let size = model.store.tree.device(of: screen).size
            return "\(screen.name) · \(size.width.wholePoints) × \(size.height.wholePoints)"
        }
        return nil
    }
}

@MainActor @Observable
final class CanvasDrags {
    typealias Rule = (_ origin: CGRect, _ translation: CGSize) -> (CGRect, [SnapGuide])

    @MainActor final class Owner {
        init() {
            #if DEBUG
            CanvasWork.ownersMade += 1
            #endif
        }

        fileprivate var ink: (start: CGPoint, drawing: NodeRef?)?
        fileprivate var under: (start: CGPoint, element: NodeRef?)?
    }

    struct Lift: Equatable {
        var ref: NodeRef
        var start: CGRect
        var translation: CGSize
        var target: TreeDrop.Target
    }

    var guides: [SnapGuide] = []
    var guidePlacement = Placement(origin: .zero, scale: 1)
    private(set) var lift: Lift?
    private(set) var dropTarget: TreeDrop.Target?
    private(set) var isLifting = false
    @ObservationIgnored private(set) var lifted: NodeRef?
    @ObservationIgnored private var session: (owner: Owner, start: CGPoint)?
    @ObservationIgnored private(set) var elementOrigin: CGRect?
    @ObservationIgnored private(set) var screenOrigin: CGPoint?
    @ObservationIgnored private(set) var groupOrigins: [CanvasSelection: CGRect]?
    @ObservationIgnored private var rule: Rule?
    @ObservationIgnored private var groupPose: DesignStore.GroupPose?
    @ObservationIgnored private var laidOutStart: LayerNode?
    @ObservationIgnored private var oneThing: (ref: NodeRef, placement: Placement)?
    @ObservationIgnored private var startBoxes: [UUID: TurnedRect] = [:]
    @ObservationIgnored private var isInItsGroupsBox = false
    @ObservationIgnored private var isLoosened = false
    @ObservationIgnored private var pinnedDrag: (height: CGFloat, staysPinned: Bool)?

    var isDragging: Bool { session != nil }

    func isMakingChange(in store: DesignStore) -> Bool {
        guard let acting = store.actingEdit else { return false }
        return acting === edit || acting === handedOver
    }

    @ObservationIgnored private var edit: DesignStore.Edit?

    func handOverEdit() -> DesignStore.Edit? {
        defer { edit = nil }
        handedOver = edit
        return edit
    }

    @ObservationIgnored private var handedOver: DesignStore.Edit?

    private func beginEdit(model: AppModel, named name: String = String(localized: "Move")) {
        if let edit { model.store.endEdit(edit) }
        edit = model.store.beginEdit()
        model.store.name(edit, name)
    }

    private func endEdit(model: AppModel) {
        guard let edit else { return }
        self.edit = nil
        model.store.endEdit(edit)
    }

    @ObservationIgnored private var dragged: [CanvasSelection] = []
    @ObservationIgnored private var findsNewHome = false

    func endAny(model: AppModel) {
        guard let session else { return }
        leaveAlone(session.owner, startingAt: session.start)
        endAbandoned(model: model)
    }

    private struct LeftAlone {
        weak var owner: Owner?
        var start: CGPoint
    }

    @ObservationIgnored private var leftAlone: [LeftAlone] = []

    private func leaveAlone(_ owner: Owner, startingAt start: CGPoint) {
        leftAlone.removeAll { $0.owner == nil || $0.owner === owner }
        leftAlone.append(LeftAlone(owner: owner, start: start))
    }

    func endIfDraggedIsGone(model: AppModel) {
        guard let session else { return }
        let store = model.store
        if dragged.contains(where: { store.canvasFrame(of: $0) == nil || store.isLocked($0) }) {
            leaveAlone(session.owner, startingAt: session.start)
            endAbandoned(model: model)
        }
    }

    private enum Turn { case new, continuing, ignored }

    private func begins(_ owner: Owner, at start: CGPoint, moving: @autoclosure () -> Set<CanvasSelection>, model: AppModel) -> Turn {
        if let index = leftAlone.firstIndex(where: { $0.owner === owner }) {
            if leftAlone[index].start == start { return .ignored }
            leftAlone.remove(at: index)
        }
        if model.isTwisting {
            leaveAlone(owner, startingAt: start)
            return .ignored
        }
        if let session {
            guard session.owner === owner else { return .ignored }
            if session.start == start { return .continuing }
            endAbandoned(model: model, keeping: moving())
        }
        session = (owner, start)
        return .new
    }

    func cancel(_ owner: Owner, model: AppModel) {
        guard let session, session.owner === owner else { return }
        leaveAlone(owner, startingAt: session.start)
        endAbandoned(model: model)
    }

    private func endAbandoned(model: AppModel, keeping: Set<CanvasSelection> = []) {
        let landing = findsNewHome ? dragged.filter { !keeping.contains($0) } : []
        let drop = oneThing.map { _ in self.drop(in: model) }
        let step = edit ?? handedOver
        finish(model: model)
        if !landing.isEmpty {
            model.store.act(for: step) {
                if let drop {
                    model.rehost(landing) {
                        Self.land($0, drop, in: model.store)
                    }
                } else {
                    model.rehost(landing)
                }
            }
        }
        endEdit(model: model)
    }

    private func ends(_ owner: Owner) -> Bool {
        if let index = leftAlone.firstIndex(where: { $0.owner === owner }) {
            leftAlone.remove(at: index)
            return false
        }
        return session?.owner === owner
    }

    private func finish(model: AppModel) {
        session = nil
        handedOver = nil
        findsNewHome = false
        dragged = []
        elementOrigin = nil
        screenOrigin = nil
        groupOrigins = nil
        groupPose = nil
        laidOutStart = nil
        rule = nil
        oneThing = nil
        startBoxes = [:]
        isInItsGroupsBox = false
        isLoosened = false
        pinnedDrag = nil
        lifted = nil
        if lift != nil { lift = nil }
        if dropTarget != nil { dropTarget = nil }
        if isLifting { isLifting = false }
        if !guides.isEmpty { guides = [] }
        if !model.isTurning { model.isAdjusting = false }
    }

    private func beginLift(of placed: PlacedNode) {
        lift = Lift(ref: placed.ref, start: placed.frame, translation: .zero, target: .free(on: placed.ref.host))
        lifted = placed.ref
        isLifting = true
    }

    private func follow(by translation: CGSize, finger: CGPoint, model: AppModel) {
        guard var moved = lift, let placement = oneThing?.placement else { return }
        moved.translation = translation
        let centre = placement.canvasPoint(for: CGPoint(x: moved.start.midX + translation.width, y: moved.start.midY + translation.height))
        moved.target = TreeDrop.target(for: moved.ref.node, at: finger, centre: centre, in: model.store.tree, index: model.store.index)
        if !Self.keepsLayout(model), case .insert(let parent, _, _) = moved.target, parent != model.store.parent(of: moved.ref.node) {
            moved.target = .free(on: Self.host(at: centre, for: moved.ref, in: model.store))
        }
        if lift != moved { lift = moved }
        if dropTarget != moved.target { dropTarget = moved.target }
    }

    private func aim(_ ref: NodeRef, centre: CGPoint, finger: CGPoint, model: AppModel) -> Bool {
        var target = TreeDrop.target(for: ref.node, at: finger, centre: centre, in: model.store.tree, index: model.store.index,
                                     startBoxes: startBoxes)
        if !Self.keepsLayout(model), case .insert = target { target = .free(on: ref.host) }
        if dropTarget != target { dropTarget = target }
        isInItsGroupsBox = startBoxes.values.contains { $0.contains(finger) }
        if case .insert = target { return true }
        return false
    }

    private struct Drop {
        var lift: Lift?
        var target: TreeDrop.Target?
        var staysInItsGroup: Bool
        var isLoosened: Bool
        var keepsLayout: Bool
    }

    private static func keepsLayout(_ model: AppModel) -> Bool {
        model.store.canvas.keepsLayout || model.generation != nil
    }

    private func drop(in model: AppModel) -> Drop {
        Drop(lift: lift, target: dropTarget, staysInItsGroup: isInItsGroupsBox, isLoosened: isLoosened,
             keepsLayout: Self.keepsLayout(model))
    }

    private static func host(at centre: CGPoint, for ref: NodeRef, in store: DesignStore) -> TreeIndex.Host {
        guard let node = store.node(ref.node), node.isContainer || node.kind.belongsOnScreens,
              let screen = store.treeScreen(at: centre) else { return .canvas }
        return .screen(screen.id)
    }

    private func loosen(_ refs: [NodeRef], model: AppModel) {
        let store = model.store
        guard !Self.keepsLayout(model) else { return }
        let held = refs.filter { ref in
            guard store.placed(ref)?.isLaidOut == true else { return false }
            let holder = store.index[ref.node]?.parent.flatMap { store.index.node($0, in: store.tree) }
            return holder?.scrolls != true
        }
        guard !held.isEmpty else { return }
        store.act(for: edit) { store.loosen(around: held.map(\.node)) }
        isLoosened = true
    }

    private static func land(_ ref: NodeRef, _ drop: Drop, in store: DesignStore) {
        let lift = drop.lift
        if let lift, let node = store.node(ref.node), node.pin != nil,
           Pinning.comesLoose(by: lift.translation, height: lift.start.height, staysPinned: node.kind.spec.staysPinned) {
            store.update(ref.node) { $0.pin = nil }
        }
        switch drop.target {
        case .insert(let parent, let index, _):
            let isWhereItIs = store.parent(of: ref.node) == parent && store.index[ref.node]?.siblingIndex == index
            if !isWhereItIs { store.move(ref.node, to: parent, at: index) }
        case .free(let host) where lift != nil:
            guard let lift, let placement = store.placed(ref.node)?.placement else { return }
            if case .screen(let id) = host, !drop.keepsLayout, let screen = store.treeScreen(id) { store.loosen([screen.root.id]) }
            let letGo = CGPoint(x: lift.start.midX + lift.translation.width, y: lift.start.midY + lift.translation.height)
            store.takeOut(ref.node, to: host, centredAt: placement.canvasPoint(for: letGo))
        case .free, nil:
            guard !drop.staysInItsGroup, let centre = store.placed(ref)?.canvasShape.centre else { return }
            let now = store.rehost(ref)
            if drop.isLoosened, now.host == ref.host, (store.index[ref.node]?.path.count ?? 0) > 1 {
                store.takeOut(ref.node, to: host(at: centre, for: ref, in: store), centredAt: centre)
            }
        }
    }

    private static func freeBoxes(round id: UUID, in store: DesignStore) -> [UUID: TurnedRect] {
        let index = store.index, tree = store.tree
        var boxes: [UUID: TurnedRect] = [:]
        for holder in index.ancestors(of: id) {
            guard index[holder]?.path.isEmpty == false, let node = index.node(holder, in: tree), node.resolvedLayout == .free,
                  let shape = index.canvasShape(of: holder, in: tree) else { continue }
            boxes[holder] = shape
        }
        return boxes
    }

    private func fingerOnCanvas(from start: CGPoint, by translation: CGSize, model: AppModel) -> CGPoint {
        model.viewport.canvasPoint(for: CGPoint(x: start.x + translation.width, y: start.y + translation.height))
    }

    static func snapResized(_ frame: CGRect, from origin: CGRect, placed: PlacedNode, model: AppModel) -> (frame: CGRect, guides: [SnapGuide]) {
        let store = model.store
        let others = store.leafBounds(on: placed.ref.host, besides: placed.ref.node, in: placed.placement)
        let container: CGRect? = if case .screen(let id) = placed.ref.host, let screen = store.treeScreen(id) {
            CGRect(origin: .zero, size: store.tree.device(of: screen).size)
        } else {
            nil
        }
        let threshold = ElementLayout.snapThreshold(zoom: model.zoomScale, placementScale: placed.placement.scale)
        let minimum = placed.node.isContainer ? CGSize(width: 8, height: 8) : placed.node.kind.spec.minimumSize
        return ElementLayout.snappedResize(
            frame,
            movingMinX: abs(frame.minX - origin.minX) > 0.01,
            movingMaxX: abs(frame.maxX - origin.maxX) > 0.01,
            movingMinY: abs(frame.minY - origin.minY) > 0.01,
            movingMaxY: abs(frame.maxY - origin.maxY) > 0.01,
            to: others, in: container, threshold: threshold, minimum: minimum
        )
    }

    static func resizeRule(for kind: ElementKind, degrees: Double, corner: ElementLayout.Corner) -> Rule {
        { origin, translation in
            let frame = kind == .group
                ? ElementLayout.resizedProportionally(origin, degrees: degrees, from: corner, by: translation)
                : ElementLayout.resizedTurned(origin, degrees: degrees, from: corner, by: translation, kind: kind)
            return (frame, [])
        }
    }

    static func handleRule(for placed: PlacedNode, corner: ElementLayout.Corner) -> Rule {
        let kind = placed.node.kind, degrees = placed.degrees
        guard placed.node.isContainer, placed.isLaidOut else {
            return resizeRule(for: placed.node.isContainer ? .group : kind, degrees: degrees, corner: corner)
        }
        return { origin, translation in
            (ElementLayout.resizedTurned(origin, degrees: degrees, from: corner, by: translation, kind: kind), [])
        }
    }

    func moveRule(for placed: PlacedNode, model: AppModel) -> Rule {
        let store = model.store
        let canvas = store.canvas
        let zoom = model.zoomScale
        let placement = placed.placement
        let others = store.leafBounds(on: placed.ref.host, besides: placed.ref.node, in: placement)
        let container: CGRect? = if case .screen(let id) = placed.ref.host, let screen = store.treeScreen(id) {
            CGRect(origin: .zero, size: store.tree.device(of: screen).size)
        } else {
            nil
        }
        let box = TurnedRect(rect: placed.frame, degrees: placed.degrees).bounds
        let shift = CGSize(width: box.minX - placed.frame.minX, height: box.minY - placed.frame.minY)
        return { origin, translation in
            let start = CGRect(x: origin.minX + shift.width, y: origin.minY + shift.height, width: box.width, height: box.height)
            func framed(_ box: CGRect) -> CGRect {
                CGRect(x: box.minX - shift.width, y: box.minY - shift.height, width: origin.width, height: origin.height)
            }
            let moved = ElementLayout.moved(start, by: translation, snapsToCenter: false)
            if canvas.snapsToGrid {
                return (framed(ElementLayout.snappedToGrid(moved, spacing: canvas.gridSpacing, placement: placement)), [])
            }
            guard canvas.snapsToGuides else { return (framed(moved), []) }
            let threshold = ElementLayout.snapThreshold(zoom: zoom, placementScale: placement.scale)
            let (snapped, lines) = ElementLayout.snapped(moved, to: others, in: container, threshold: threshold)
            return (framed(snapped), lines)
        }
    }

    func adjust(_ ref: NodeRef, findsNewHome: Bool, model: AppModel, owner: Owner,
                rule: @escaping (PlacedNode) -> Rule) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(SelectionLayer.space))
            .onChanged { [self] value in
                moveNode(ref, by: value.translation, startingAt: value.startLocation, findsNewHome: findsNewHome, owner: owner, model: model, rule: rule)
            }
            .onEnded { [self] _ in
                dropElement(ref, findsNewHome: findsNewHome, owner: owner, model: model)
            }
    }

    func resize(_ ref: NodeRef, from corner: ElementLayout.Corner, touching area: TurnedRect, model: AppModel, owner: Owner) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(SelectionLayer.space))
            .onChanged { [self] value in
                if movesElement(under: value.startLocation, besides: area, by: value.translation, owner: owner, model: model) { return }
                moveNode(ref, by: value.translation, startingAt: value.startLocation, findsNewHome: false, owner: owner, model: model) {
                    Self.handleRule(for: $0, corner: corner)
                }
            }
            .onEnded { [self] value in
                if dropsElement(under: value.startLocation, owner: owner, model: model) { return }
                dropElement(ref, findsNewHome: false, owner: owner, model: model)
            }
    }

    func movesElement(under start: CGPoint, besides area: TurnedRect, by translation: CGSize, owner: Owner, model: AppModel) -> Bool {
        if owner.under?.start != start { owner.under = (start, model.element(under: start, besides: area)) }
        guard let element = owner.under?.element else { return false }
        moveOnTarget(element, by: translation, startingAt: start, owner: owner, model: model)
        return true
    }

    func dropsElement(under start: CGPoint, owner: Owner, model: AppModel) -> Bool {
        guard let under = owner.under, under.start == start, let element = under.element else { return false }
        owner.under = nil
        dropOnTarget(element, startingAt: start, owner: owner, model: model)
        return true
    }

    func moveNode(
        _ ref: NodeRef, by glassTranslation: CGSize, startingAt start: CGPoint, findsNewHome: Bool = true,
        owner: Owner, model: AppModel, rule makeRule: (PlacedNode) -> Rule
    ) {
        let turn = begins(owner, at: start, moving: [.element(ref)], model: model)
        guard turn != .ignored else { return }
        if turn == .new {
            guard var placed = model.store.placed(ref), !placed.isLocked else {
                session = nil
                leaveAlone(owner, startingAt: start)
                return
            }
            beginEdit(model: model, named: findsNewHome ? String(localized: "Move") : String(localized: "Resize"))
            if findsNewHome {
                loosen([ref], model: model)
                placed = model.store.placed(ref) ?? placed
            }
            dragged = [.element(ref)]
            self.findsNewHome = findsNewHome
            model.selection = .element(ref)
            oneThing = (ref, placed.placement)
            elementOrigin = placed.frame
            if findsNewHome, placed.isLaidOut {
                beginLift(of: placed)
            } else {
                if findsNewHome { startBoxes = Self.freeBoxes(round: ref.node, in: model.store) }
                pinnedDrag = findsNewHome && placed.node.pin != nil
                    ? (placed.frame.height, placed.node.kind.spec.staysPinned) : nil
                laidOutStart = !findsNewHome && placed.isLaidOut ? placed.node : nil
                groupPose = !findsNewHome && laidOutStart == nil && placed.node.isContainer ? model.store.groupPose(of: ref) : nil
                elementOrigin = groupPose?.box ?? placed.frame
                rule = makeRule(placed)
            }
            model.isAdjusting = true
        }
        guard let elementOrigin, let placement = oneThing?.placement else { return }
        let scale = placement.scale * model.zoomScale
        let translation = CGSize(width: glassTranslation.width / scale, height: glassTranslation.height / scale)
        let finger = fingerOnCanvas(from: start, by: glassTranslation, model: model)
        if lift != nil {
            follow(by: translation, finger: finger, model: model)
            return
        }
        guard let rule else { return }
        var (frame, snappedTo) = rule(elementOrigin, translation)
        if !findsNewHome, let placed = model.store.placed(ref), !placed.isLaidOut, model.store.canvas.snapsToGuides {
            let snapped = Self.snapResized(frame, from: elementOrigin, placed: placed, model: model)
            frame = snapped.frame
            snappedTo = snapped.guides
        }
        let staysPinned = pinnedDrag.map {
            !Pinning.comesLoose(by: translation, height: $0.height, staysPinned: $0.staysPinned)
        }
        if staysPinned == true { frame.origin.y = elementOrigin.minY }
        if guidePlacement != placement { guidePlacement = placement }
        model.store.act(for: edit) {
            if let laidOutStart = self.laidOutStart {
                model.store.resizeLaidOut(ref.node, to: frame.size, from: laidOutStart)
            } else if let groupPose {
                model.store.resizeGroup(ref, to: frame, from: groupPose)
            } else if self.findsNewHome {
                if let staysPinned, (model.store.node(ref.node)?.pin != nil) != staysPinned {
                    model.store.update(ref.node) { $0.pin = staysPinned ? .bottom : nil }
                }
                model.store.place(ref.node, at: frame)
            } else {
                model.store.resize(ref.node, to: frame)
            }
        }
        if staysPinned == true {
            let target = TreeDrop.Target.free(on: ref.host)
            if dropTarget != target { dropTarget = target }
            isInItsGroupsBox = false
            if !guides.isEmpty { guides = [] }
            return
        }
        let showsLine = self.findsNewHome
            && aim(ref, centre: placement.canvasPoint(for: CGPoint(x: frame.midX, y: frame.midY)), finger: finger, model: model)
        let shown = showsLine ? [] : snappedTo
        if guides != shown { guides = shown }
    }

    func dropElement(_ ref: NodeRef, findsNewHome: Bool, owner: Owner, model: AppModel) {
        guard ends(owner) else { return }
        let drop = drop(in: model)
        finish(model: model)
        if findsNewHome {
            let store = model.store
            store.act(for: edit) { Self.land(ref, drop, in: store) }
            model.selection = .element(store.ref(of: ref.node) ?? ref)
        }
        endEdit(model: model)
    }

    func adjustOnTarget(_ ref: NodeRef, model: AppModel, owner: Owner) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(SelectionLayer.space))
            .onChanged { [self] value in
                moveOnTarget(ref, by: value.translation, startingAt: value.startLocation, owner: owner, model: model)
            }
            .onEnded { [self] value in
                dropOnTarget(ref, startingAt: value.startLocation, owner: owner, model: model)
            }
    }

    func moveOnTarget(_ ref: NodeRef, by translation: CGSize, startingAt start: CGPoint, owner: Owner, model: AppModel) {
        let moving = ink(under: start, for: owner, model: model) ?? ref
        if moving == ref, model.store.node(ref.node)?.isContainer == true {
            moveGroup(by: translation, startingAt: start, owner: owner, model: model, selecting: .element(ref))
            return
        }
        moveNode(moving, by: translation, startingAt: start, owner: owner, model: model) { [self] placed in
            moveRule(for: placed, model: model)
        }
    }

    func dropOnTarget(_ ref: NodeRef, startingAt start: CGPoint, owner: Owner, model: AppModel) {
        let drawing = owner.ink.flatMap { $0.start == start ? $0.drawing : nil }
        owner.ink = nil
        if drawing == nil, groupOrigins != nil {
            dropGroup(owner: owner, model: model)
        } else {
            dropElement(drawing ?? ref, findsNewHome: true, owner: owner, model: model)
        }
    }

    private func ink(under start: CGPoint, for owner: Owner, model: AppModel) -> NodeRef? {
        if let ink = owner.ink, ink.start == start, session?.owner === owner { return ink.drawing }
        let drawing = model.inkTarget(at: start)
        owner.ink = (start, drawing)
        return drawing
    }

    func moveSelection(model: AppModel, owner: Owner) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(SelectionLayer.space))
            .onChanged { [self] value in
                moveGroup(by: value.translation, startingAt: value.startLocation, owner: owner, model: model)
            }
            .onEnded { [self] _ in
                dropGroup(owner: owner, model: model)
            }
    }

    func moveGroup(by translation: CGSize, startingAt start: CGPoint, owner: Owner, model: AppModel, selecting thing: CanvasSelection? = nil) {
        let selects = thing.flatMap { model.selection?.contains($0) == true ? nil : $0 }
        let turn = begins(owner, at: start, moving: selects?.things ?? model.selection?.things ?? [], model: model)
        guard turn != .ignored else { return }
        if turn == .new {
            if let selects {
                guard !model.store.isLocked(selects) else {
                    session = nil
                    leaveAlone(owner, startingAt: start)
                    return
                }
            }
            beginEdit(model: model)
            if let selects { model.selection = selects }
            model.selectionWillMove()
            loosen(model.selectedThings.filter { !model.store.isLocked($0) }.compactMap { if case .element(let ref) = $0 { ref } else { nil } },
                   model: model)
            var origins: [CanvasSelection: CGRect] = [:]
            for thing in model.selectedThings where !model.store.isLocked(thing) {
                origins[thing] = model.store.canvasFrame(of: thing)
            }
            groupOrigins = origins
            dragged = Array(origins.keys)
            findsNewHome = true
            if case .element(let ref)? = model.selection, origins.count == 1, origins[.element(ref)] != nil,
               let placed = model.store.placed(ref) {
                oneThing = (ref, placed.placement)
                if placed.isLaidOut {
                    beginLift(of: placed)
                } else {
                    startBoxes = Self.freeBoxes(round: ref.node, in: model.store)
                }
            }
            model.isAdjusting = true
        }
        guard let origins = groupOrigins,
              let area = origins.values.dropFirst().reduce(origins.values.first, { $0?.union($1) })
        else { return }
        let zoom = max(model.zoomScale, 0.01)
        let finger = fingerOnCanvas(from: start, by: translation, model: model)
        if lift != nil, let placement = oneThing?.placement {
            let scale = max(placement.scale * zoom, 0.01)
            follow(by: CGSize(width: translation.width / scale, height: translation.height / scale), finger: finger, model: model)
            return
        }
        var delta = CGSize(width: translation.width / zoom, height: translation.height / zoom)
        let moved = area.offsetBy(dx: delta.width, dy: delta.height)
        let canvas = model.store.canvas
        var snappedTo: [SnapGuide] = []
        if canvas.snapsToGrid, canvas.gridSpacing > 0 {
            delta.width += (moved.minX / canvas.gridSpacing).rounded() * canvas.gridSpacing - moved.minX
            delta.height += (moved.minY / canvas.gridSpacing).rounded() * canvas.gridSpacing - moved.minY
        } else if canvas.snapsToGuides {
            let others = model.store.canvasFrames(besides: Set(origins.keys))
            let (snapped, lines) = ElementLayout.snapped(moved, to: others, in: nil, threshold: ElementLayout.snapThreshold(zoom: zoom))
            delta.width += snapped.minX - moved.minX
            delta.height += snapped.minY - moved.minY
            snappedTo = lines
        }
        let onCanvas = Placement(origin: .zero, scale: 1)
        if guidePlacement != onCanvas { guidePlacement = onCanvas }
        model.store.act(for: edit) {
            model.store.position(origins.mapValues { CGPoint(x: $0.minX + delta.width, y: $0.minY + delta.height) })
            model.selectionMoved(by: delta)
        }
        if let one = oneThing, let centre = model.store.placed(one.ref)?.canvasShape.centre,
           aim(one.ref, centre: centre, finger: finger, model: model) {
            snappedTo = []
        }
        if guides != snappedTo { guides = snappedTo }
    }

    func dropGroup(owner: Owner, model: AppModel) {
        guard ends(owner) else { return }
        let things = dragged
        let drop = oneThing.map { _ in self.drop(in: model) }
        finish(model: model)
        model.store.act(for: edit) {
            if let drop {
                model.rehost(things) {
                    Self.land($0, drop, in: model.store)
                }
            } else {
                model.rehostSelection()
            }
        }
        endEdit(model: model)
    }

    func moveScreen(_ id: TreeScreen.ID, model: AppModel, owner: Owner) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { [self] value in
                moveScreen(id, by: value.translation, startingAt: value.startLocation, owner: owner, model: model)
            }
            .onEnded { [self] _ in
                dropScreen(owner: owner, model: model)
            }
    }

    func moveScreen(_ id: TreeScreen.ID, by translation: CGSize, startingAt start: CGPoint, owner: Owner, model: AppModel) {
        let turn = begins(owner, at: start, moving: [.screen(id)], model: model)
        guard turn != .ignored else { return }
        let store = model.store
        if turn == .new {
            guard let screen = store.treeScreen(id) else {
                session = nil
                leaveAlone(owner, startingAt: start)
                return
            }
            beginEdit(model: model)
            dragged = [.screen(id)]
            model.selection = .screen(id)
            screenOrigin = screen.origin
            model.isAdjusting = true
        }
        guard let screenOrigin else { return }
        let scale = model.zoomScale
        let canvas = store.canvas
        var origin = CGPoint(
            x: (screenOrigin.x + translation.width / scale).rounded(),
            y: (screenOrigin.y + translation.height / scale).rounded()
        )
        if canvas.snapsToGrid, canvas.gridSpacing > 0 {
            origin.x = (origin.x / canvas.gridSpacing).rounded() * canvas.gridSpacing
            origin.y = (origin.y / canvas.gridSpacing).rounded() * canvas.gridSpacing
        } else if canvas.snapsToGuides {
            let tree = store.tree
            guard let screen = tree.screens.first(where: { $0.id == id }) else { return }
            let others = tree.screens.filter { $0.id != id }.map { $0.canvasFrame(on: tree.device(of: $0)) }
            let frame = CGRect(origin: origin, size: screen.canvasFrame(on: tree.device(of: screen)).size)
            let snapped = ElementLayout.snapped(frame, to: others, in: nil, threshold: ElementLayout.snapThreshold(zoom: scale, points: 8))
            origin = snapped.frame.origin
            if guidePlacement != Placement(origin: .zero, scale: 1) { guidePlacement = Placement(origin: .zero, scale: 1) }
            if guides != snapped.guides { guides = snapped.guides }
        } else if !guides.isEmpty {
            guides = []
        }
        store.act(for: edit) { store.updateTreeScreen(id) { $0.origin = origin } }
    }

    func dropScreen(owner: Owner, model: AppModel) {
        guard ends(owner) else { return }
        finish(model: model)
        endEdit(model: model)
    }
}

extension View {
    func canvasDrag<G: Gesture>(_ drags: CanvasDrags, model: AppModel, isEnabled: Bool = true, _ make: @escaping (CanvasDrags.Owner) -> G) -> some View {
        modifier(CanvasDragModifier(drags: drags, model: model, isEnabled: isEnabled, make: make))
    }
}

private struct CanvasDragModifier<G: Gesture>: ViewModifier {
    let drags: CanvasDrags
    let model: AppModel
    let isEnabled: Bool
    let make: (CanvasDrags.Owner) -> G
    @State private var owner = CanvasDrags.Owner()
    @GestureState private var isDragging = false

    func body(content: Content) -> some View {
        content
            .gesture(make(owner).updating($isDragging) { _, dragging, _ in dragging = true }, including: isEnabled ? .all : .subviews)
            .onChange(of: isDragging) { _, dragging in
                if !dragging { drags.cancel(owner, model: model) }
            }
            .onDisappear { drags.cancel(owner, model: model) }
    }
}

extension View {
    func onStillTouch(in space: String, _ action: @escaping (CGPoint) -> Void) -> some View {
        modifier(StillTouch(space: space, action: action))
    }
}

private struct StillTouch: ViewModifier {
    let space: String
    let action: (CGPoint) -> Void
    @State private var began: Date?

    func body(content: Content) -> some View {
        content.simultaneousGesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
            .onChanged { value in
                if began == nil { began = value.time }
            }
            .onEnded { value in
                let lasted = value.time.timeIntervalSince(began ?? value.time)
                began = nil
                guard hypot(value.translation.width, value.translation.height) < 3, lasted < 0.5 else { return }
                action(value.startLocation)
            })
    }
}

private struct ElementTargets: View {
    @Environment(AppModel.self) private var model
    let drags: CanvasDrags

    var body: some View {
        let store = model.store
        let targets = store.treeTargets(entered: model.enteredGroups)
        let tree = store.tree
        let minimum = 30 / max(model.settledScale, 0.01)
        ZStack(alignment: .topLeading) {
            ForEach(tree.screens) { screen in
                if store.canvas.showsFrameNames {
                    ScreenNameTarget(id: screen.id, frame: screen.labelFrame(on: tree.device(of: screen)), isLocked: screen.isLocked == true,
                                     minimum: minimum, model: model, drags: drags)
                        .equatable()
                }
                ForEach(targets.hosts[.screen(screen.id)] ?? [], id: \.id) { target in
                    self.target(target, on: .screen(screen.id), minimum: minimum)
                }
            }
            ForEach(targets.hosts[.canvas] ?? [], id: \.id) { target in
                self.target(target, on: .canvas, minimum: minimum)
            }
        }
        .frame(width: Viewport.canvasSize.width, height: Viewport.canvasSize.height, alignment: .topLeading)
    }

    private func target(_ target: TreeTargets.Target, on host: NodeRef.Host, minimum: CGFloat) -> some View {
        ElementTarget(
            ref: .init(host: host, node: target.id), shape: target.shape, isLocked: target.isLocked,
            minimum: minimum, model: model, drags: drags
        )
        .equatable()
    }
}

private func targetArea(_ rect: CGRect, degrees: Double = 0, minimum: CGFloat) -> some View {
    Color.clear
        .contentShape(Rectangle())
        .frame(width: max(rect.width, minimum), height: max(rect.height, minimum))
        .rotationEffect(.degrees(degrees))
        .position(x: rect.midX, y: rect.midY)
}

private struct ElementTarget: View, Equatable {
    let ref: NodeRef
    let shape: TurnedRect
    let isLocked: Bool
    let minimum: CGFloat
    let model: AppModel
    let drags: CanvasDrags

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.ref == b.ref && a.shape == b.shape && a.isLocked == b.isLocked && a.minimum == b.minimum
    }

    var body: some View {
        #if DEBUG
        let _ = CanvasWork.builtTarget(ref.node)
        #endif
        targetArea(shape.rect, degrees: shape.degrees, minimum: minimum)
            .onTapGesture(coordinateSpace: .named(SelectionLayer.space)) { [model, ref] in model.targetTapped(.element(ref), at: $0) }
            .canvasDrag(drags, model: model, isEnabled: !isLocked) { [drags, model, ref] owner in
                drags.adjustOnTarget(ref, model: model, owner: owner)
            }
    }
}

private struct ScreenNameTarget: View, Equatable {
    let id: TreeScreen.ID
    let frame: CGRect
    let isLocked: Bool
    let minimum: CGFloat
    let model: AppModel
    let drags: CanvasDrags

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.id == b.id && a.frame == b.frame && a.isLocked == b.isLocked && a.minimum == b.minimum
    }

    var body: some View {
        targetArea(frame, minimum: minimum)
            .onTapGesture(coordinateSpace: .named(SelectionLayer.space)) { [model, id] in model.targetTapped(.screen(id), at: $0) }
            .canvasDrag(drags, model: model, isEnabled: !isLocked) { [drags, model, id] owner in
                drags.moveScreen(id, model: model, owner: owner)
            }
    }
}

private struct InViewport<Content: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder var content: Content

    var body: some View {
        Color.clear.overlay(alignment: .topLeading) {
            content
                .scaleEffect(model.zoomScale, anchor: .topLeading)
                .offset(x: -model.scrollOffset.x, y: -model.scrollOffset.y)
        }
    }
}

private struct SnapGuidesOverlay: View {
    let guides: [SnapGuide]
    let placement: Placement
    let viewport: Viewport

    var body: some View {
        Path { path in
            for guide in guides {
                let (start, end) = guide.axis == .vertical
                    ? (CGPoint(x: guide.position, y: guide.start), CGPoint(x: guide.position, y: guide.end))
                    : (CGPoint(x: guide.start, y: guide.position), CGPoint(x: guide.end, y: guide.position))
                path.move(to: viewport.viewPoint(for: placement.canvasPoint(for: start)))
                path.addLine(to: viewport.viewPoint(for: placement.canvasPoint(for: end)))
            }
        }
        .stroke(Theme.guide, lineWidth: 1)
        .allowsHitTesting(false)
    }
}

private struct SpacingOverlay: View {
    let guides: SpacingGuides
    let placement: Placement
    let screenFrame: CGRect
    let viewport: Viewport

    var body: some View {
        ZStack(alignment: .topLeading) {
            if guides.isCentered {
                let frame = viewport.viewRect(for: screenFrame)
                Path { path in
                    path.move(to: CGPoint(x: frame.midX, y: frame.minY))
                    path.addLine(to: CGPoint(x: frame.midX, y: frame.maxY))
                }
                .stroke(Theme.guide, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }

            ForEach(Array(guides.gaps.enumerated()), id: \.offset) { _, gap in
                if gap.distance >= 1 {
                    let start = viewport.viewPoint(for: placement.canvasPoint(for: gap.start))
                    let end = viewport.viewPoint(for: placement.canvasPoint(for: gap.end))
                    Path { path in
                        path.move(to: start)
                        path.addLine(to: end)
                    }
                    .stroke(Theme.guide, lineWidth: 1)

                    Text("\(Int(gap.distance))")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.black)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(.white, in: .rect(cornerRadius: 4))
                        .fixedSize()
                        .position(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

#if DEBUG
@MainActor
enum CanvasWork {
    static var strokesRead = 0
    static var dragChecks = 0
    private static var targets: [UUID: Int] = [:]
    static var ownersMade = 0
    static var targetPasses = 0
    static var turnSessionsFormed = 0
    static var thingsListed = 0
    static var readingLogTasks = 0

    static func targetsBuilt(of id: UUID) -> Int { targets[id] ?? 0 }

    static func builtTarget(_ id: UUID) {
        targets[id, default: 0] += 1
    }
}
#endif
