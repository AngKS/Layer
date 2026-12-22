import CoreGraphics
import Foundation

enum PreviewPlay {
    struct LiveSlot: Hashable, Sendable {
        var nodeID: UUID
        var instanceID: UUID?
    }

    struct Target: Equatable, Sendable {
        var node: LayerNode
        var instanceID: UUID?
    }

    enum Presentation: Equatable, Sendable {
        case root, sheet, cover
    }

    struct Entry: Equatable, Sendable, Identifiable {
        var id: Int
        var screenID: UUID
        var arrival: FlowTransition
    }

    struct Layer: Equatable, Sendable, Identifiable {
        var id: Int
        var presentation: Presentation
        var arrival: FlowTransition
        var entries: [Entry]
    }

    enum Move: Equatable, Sendable {
        case push, pop, present, dismiss, replace
    }

    struct Step: Equatable, Sendable {
        var move: Move
        var arrival: FlowTransition
        var transition: FlowTransition
        var undoesArrival = false
        var from: [Layer]
    }

    struct Session: Equatable, Sendable {
        fileprivate(set) var layers: [Layer]
        fileprivate(set) var step: Step?
        fileprivate(set) var stepCount = 0
        fileprivate var nextID: Int
        var live: [LiveSlot: Bool] = [:]
        var scrolls: [LiveSlot: CGFloat] = [:]
        var pressed: LiveSlot?

        fileprivate init(screenID: UUID) {
            layers = [Layer(id: 0, presentation: .root, arrival: .default, entries: [Entry(id: 1, screenID: screenID, arrival: .default)])]
            nextID = 2
        }

        private var top: Layer { layers[layers.count - 1] }
        var shown: UUID { top.entries[top.entries.count - 1].screenID }
        var canPop: Bool { top.entries.count > 1 }
        var canGoBack: Bool { canPop || presentsModal }
        var presentsModal: Bool { layers.count > 1 }
        var presentsSheet: Bool { top.presentation == .sheet }

        fileprivate mutating func makeID() -> Int {
            defer { nextID += 1 }
            return nextID
        }

        fileprivate mutating func take(_ move: Move, arrival: FlowTransition, transition: FlowTransition,
                                       undoesArrival: Bool = false, _ change: (inout Session) -> Void) {
            let before = layers
            change(&self)
            step = Step(move: move, arrival: arrival, transition: transition, undoesArrival: undoesArrival, from: before)
            stepCount += 1
        }

        fileprivate mutating func present(_ screenID: UUID, as presentation: Presentation, transition: FlowTransition) {
            take(.present, arrival: transition, transition: transition) { next in
                let entry = Entry(id: next.makeID(), screenID: screenID, arrival: transition)
                next.layers.append(Layer(id: next.makeID(), presentation: presentation, arrival: transition, entries: [entry]))
            }
        }

        fileprivate mutating func goBack(with chosen: FlowTransition?) {
            if canPop {
                let arrival = top.entries[top.entries.count - 1].arrival
                take(.pop, arrival: arrival, transition: chosen ?? arrival, undoesArrival: undoes(chosen)) {
                    $0.layers[$0.layers.count - 1].entries.removeLast()
                }
            } else {
                closeModal(with: chosen)
            }
        }

        fileprivate mutating func closeModal(with chosen: FlowTransition?) {
            guard presentsModal else { return }
            let arrival = top.arrival
            take(.dismiss, arrival: arrival, transition: chosen ?? arrival, undoesArrival: undoes(chosen)) { $0.layers.removeLast() }
        }

        private func undoes(_ chosen: FlowTransition?) -> Bool { chosen == nil || chosen?.animation == .system }
    }

    static func start(on screenID: UUID) -> Session {
        Session(screenID: screenID)
    }

    static func startScreen(in content: TreeContent, selectedScreenID: UUID?) -> UUID? {
        if let id = content.startScreenID, content.screens.contains(where: { $0.id == id }) { return id }
        if let selectedScreenID, content.screens.contains(where: { $0.id == selectedScreenID }) { return selectedScreenID }
        return content.screens.first?.id
    }

    static func applying(_ interaction: LayerInteraction, to session: Session, screens: [TreeScreen]) -> Session {
        var next = session
        if let screenID = interaction.screenID, !screens.contains(where: { $0.id == screenID }) { return session }
        switch interaction {
        case .push(let screenID, let transition):
            next.take(.push, arrival: transition, transition: transition) {
                let entry = Entry(id: $0.makeID(), screenID: screenID, arrival: transition)
                $0.layers[$0.layers.count - 1].entries.append(entry)
            }
        case .presentSheet(let screenID, let transition):
            next.present(screenID, as: .sheet, transition: transition)
        case .fullScreenCover(let screenID, let transition):
            next.present(screenID, as: .cover, transition: transition)
        case .switchTab(let screenID, let transition):
            guard session.canGoBack || session.shown != screenID else { return session }
            next.take(.replace, arrival: transition, transition: transition) {
                let entry = Entry(id: $0.makeID(), screenID: screenID, arrival: transition)
                $0.layers = [Layer(id: $0.makeID(), presentation: .root, arrival: transition, entries: [entry])]
            }
        case .dismiss(let transition):
            next.goBack(with: transition)
        }
        return next
    }

    static func goingBack(_ session: Session) -> Session {
        var next = session
        next.goBack(with: nil)
        return next
    }

    static func closingModal(_ session: Session) -> Session {
        var next = session
        next.closeModal(with: nil)
        return next
    }

    static func tapping(_ target: Target, in session: Session, screens: [TreeScreen]) -> Session {
        let toggled = toggling(target, in: session, documentOn: target.node.content.isOn)
        guard let interaction = target.node.interaction else { return toggled }
        return applying(interaction, to: toggled, screens: screens)
    }

    static func isTappable(_ node: LayerNode) -> Bool {
        guard node.controlState != .disabled, !node.isHidden else { return false }
        return node.interaction != nil || isStateful(node)
    }

    static func isStateful(_ node: LayerNode) -> Bool {
        node.kind == .toggle || node.kind == .checkbox || node.kind == .radio
    }

    static func hit(_ point: CGPoint, in root: LayerNode, components: [UserComponent]) -> Target? {
        FlowItem.all(in: root, components: components).last { isTappable($0.node) && $0.contains(point) }
            .map { Target(node: $0.node, instanceID: $0.instanceID) }
    }

    static func hit(_ point: CGPoint, on screen: TreeScreen, during session: Session, components: [UserComponent]) -> Target? {
        var released = session
        released.pressed = nil
        return hit(point, in: applyingLive(released, to: screen, components: components).root, components: components)
    }

    static func toggling(_ target: Target, in session: Session, documentOn: Bool) -> Session {
        guard isStateful(target.node), target.node.controlState != .disabled else { return session }
        var next = session
        let slot = LiveSlot(nodeID: target.node.id, instanceID: target.instanceID)
        next.live[slot] = !(next.live[slot] ?? documentOn)
        return next
    }

    static func applyingLive(_ session: Session, to screen: TreeScreen, components: [UserComponent]) -> TreeScreen {
        var shown = screen
        shown.root = applyingLive(session, to: screen.root, components: components)
        return shown
    }

    struct ScrollArea: Equatable, Sendable {
        var slot: LiveSlot
        var limit: CGFloat
    }

    static func scrollArea(at point: CGPoint, in screen: TreeScreen, scrolled scrolls: [LiveSlot: CGFloat] = [:], components: [UserComponent]) -> ScrollArea? {
        let row = FlowItem.all(in: screen.root, components: components).last { item in
            item.instanceID == nil && item.node.instance == nil && item.node.scrolls && item.contains(point)
        }
        guard let node = row?.node else { return nil }
        let end = (node.children.filter { !$0.isHidden }.map(\.frame.maxX).max() ?? 0) + node.padding.trailing
        let limit = end + (scrolls[LiveSlot(nodeID: node.id)] ?? 0) - node.frame.width
        return limit > 0 ? ScrollArea(slot: LiveSlot(nodeID: node.id), limit: limit) : nil
    }

    private static func applyingLive(_ session: Session, to node: LayerNode, components: [UserComponent]) -> LayerNode {
        var next = node
        if let isOn = session.live[LiveSlot(nodeID: node.id)] { next.content.isOn = isOn }
        if let instance = node.instance {
            var overrides = instance.overrides
            applyLiveOverrides(session, in: ComponentResolver.resolved(node, in: components), instanceID: node.id, overrides: &overrides)
            next.instance?.overrides = overrides
            guard let pressed = session.pressed, pressed.instanceID == node.id || pressed == LiveSlot(nodeID: node.id) else { return next }
            var drawn = ComponentResolver.resolved(next, in: components)
            drawn.id = next.id
            drawn.frame = next.frame
            drawn.rotation = next.rotation
            drawn.scale = next.scale
            drawn.pin = next.pin
            return dimming(pressed.instanceID == nil ? next.id : pressed.nodeID, in: drawn)
        }
        let offset = session.scrolls[LiveSlot(nodeID: node.id)] ?? 0
        next.children = node.children.map { child in
            var child = applyingLive(session, to: child, components: components)
            child.frame.origin.x -= offset
            return child
        }
        return session.pressed == LiveSlot(nodeID: node.id) ? dimmed(next) : next
    }

    private static func dimming(_ id: UUID, in node: LayerNode) -> LayerNode {
        guard node.id != id else { return dimmed(node) }
        var next = node
        next.children = node.children.map { dimming(id, in: $0) }
        return next
    }

    private static func dimmed(_ node: LayerNode) -> LayerNode {
        var next = node
        next.style.opacity = (node.style.opacity ?? 1) * 0.55
        next.children = node.children.map(dimmed)
        return next
    }

    private static func applyLiveOverrides(_ session: Session, in node: LayerNode, instanceID: UUID,
                                           overrides: inout [ComponentOverride]) {
        if let isOn = session.live[LiveSlot(nodeID: node.id, instanceID: instanceID)] {
            if let index = overrides.firstIndex(where: { $0.nodeID == node.id }) {
                overrides[index].isOn = isOn
            } else {
                overrides.append(ComponentOverride(nodeID: node.id, isOn: isOn))
            }
        }
        for child in node.children {
            applyLiveOverrides(session, in: child, instanceID: instanceID, overrides: &overrides)
        }
    }
}
