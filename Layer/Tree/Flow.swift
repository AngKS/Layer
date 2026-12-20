import CoreGraphics
import Foundation

struct FlowTransition: Equatable, Sendable, Codable {
    enum Animation: String, Equatable, Sendable, Codable, CaseIterable {
        case system, slideLeft, slideRight, slideUp, dissolve, instant
    }

    enum Easing: String, Equatable, Sendable, Codable, CaseIterable {
        case spring, easeInOut, easeOut, easeIn, linear
    }

    static let durationRange: ClosedRange<Double> = 0.10...1.20
    static let `default` = FlowTransition()

    var animation: Animation
    var duration: Double
    var easing: Easing

    init(animation: Animation = .system, duration: Double = 0.35, easing: Easing = .spring) {
        self.animation = animation
        self.duration = Self.clamped(duration)
        self.easing = easing
    }

    static func clamped(_ duration: Double) -> Double {
        min(max(duration.isFinite ? duration : 0.35, durationRange.lowerBound), durationRange.upperBound)
    }

    private enum CodingKeys: String, CodingKey { case animation, duration, easing }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        animation = try container.decodeIfPresent(Animation.self, forKey: .animation) ?? .system
        duration = Self.clamped(try container.decodeIfPresent(Double.self, forKey: .duration) ?? 0.35)
        easing = try container.decodeIfPresent(Easing.self, forKey: .easing) ?? .spring
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(animation, forKey: .animation)
        try container.encode(duration, forKey: .duration)
        try container.encode(easing, forKey: .easing)
    }
}

enum LayerInteraction: Equatable, Sendable {
    case push(screenID: UUID, transition: FlowTransition = .default)
    case presentSheet(screenID: UUID, transition: FlowTransition = .default)
    case fullScreenCover(screenID: UUID, transition: FlowTransition = .default)
    case switchTab(screenID: UUID, transition: FlowTransition = .default)
    case dismiss(transition: FlowTransition = .default)

    var screenID: UUID? {
        switch self {
        case .push(let screenID, _), .presentSheet(let screenID, _), .fullScreenCover(let screenID, _), .switchTab(let screenID, _):
            screenID
        case .dismiss:
            nil
        }
    }

    var transition: FlowTransition {
        switch self {
        case .push(_, let transition), .presentSheet(_, let transition), .fullScreenCover(_, let transition),
             .switchTab(_, let transition), .dismiss(let transition):
            transition
        }
    }

    var isDismiss: Bool {
        if case .dismiss = self { true } else { false }
    }

    func with(transition: FlowTransition) -> LayerInteraction {
        switch self {
        case .push(let screenID, _): .push(screenID: screenID, transition: transition)
        case .presentSheet(let screenID, _): .presentSheet(screenID: screenID, transition: transition)
        case .fullScreenCover(let screenID, _): .fullScreenCover(screenID: screenID, transition: transition)
        case .switchTab(let screenID, _): .switchTab(screenID: screenID, transition: transition)
        case .dismiss: .dismiss(transition: transition)
        }
    }

    func retargeted(to screenID: UUID) -> LayerInteraction {
        switch self {
        case .push(_, let transition): .push(screenID: screenID, transition: transition)
        case .presentSheet(_, let transition): .presentSheet(screenID: screenID, transition: transition)
        case .fullScreenCover(_, let transition): .fullScreenCover(screenID: screenID, transition: transition)
        case .switchTab(_, let transition): .switchTab(screenID: screenID, transition: transition)
        case .dismiss(let transition): .push(screenID: screenID, transition: transition)
        }
    }
}

extension LayerInteraction: Codable {
    private enum CodingKeys: String, CodingKey { case kind, screenID, transition }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let transition = try container.decodeIfPresent(FlowTransition.self, forKey: .transition) ?? .default
        switch try container.decode(String.self, forKey: .kind) {
        case "push":
            self = .push(screenID: try container.decode(UUID.self, forKey: .screenID), transition: transition)
        case "presentSheet", "sheet":
            self = .presentSheet(screenID: try container.decode(UUID.self, forKey: .screenID), transition: transition)
        case "fullScreenCover", "cover":
            self = .fullScreenCover(screenID: try container.decode(UUID.self, forKey: .screenID), transition: transition)
        case "switchTab", "tab":
            self = .switchTab(screenID: try container.decode(UUID.self, forKey: .screenID), transition: transition)
        case "dismiss":
            self = .dismiss(transition: transition)
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: other)
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .push(let screenID, let transition):
            try container.encode("push", forKey: .kind)
            try container.encode(screenID, forKey: .screenID)
            try container.encode(transition, forKey: .transition)
        case .presentSheet(let screenID, let transition):
            try container.encode("presentSheet", forKey: .kind)
            try container.encode(screenID, forKey: .screenID)
            try container.encode(transition, forKey: .transition)
        case .fullScreenCover(let screenID, let transition):
            try container.encode("fullScreenCover", forKey: .kind)
            try container.encode(screenID, forKey: .screenID)
            try container.encode(transition, forKey: .transition)
        case .switchTab(let screenID, let transition):
            try container.encode("switchTab", forKey: .kind)
            try container.encode(screenID, forKey: .screenID)
            try container.encode(transition, forKey: .transition)
        case .dismiss(let transition):
            try container.encode("dismiss", forKey: .kind)
            try container.encode(transition, forKey: .transition)
        }
    }
}

enum FlowGeometry {
    struct Connector: Equatable, Sendable {
        var start: CGPoint
        var control1: CGPoint
        var control2: CGPoint
        var end: CGPoint
    }

    struct Link: Equatable, Sendable, Identifiable {
        var id: UUID { nodeID }
        var nodeID: UUID
        var sourceScreenID: UUID
        var interaction: LayerInteraction
        var source: CGRect
        var target: CGRect?
    }

    static func screenFrame(_ screen: TreeScreen, device: DeviceFrame) -> CGRect {
        screen.canvasFrame(on: device)
    }

    static func nodeCanvasFrame(_ local: CGRect, on screen: TreeScreen) -> CGRect {
        screen.placement.canvasRect(for: local)
    }

    static func handle(on node: CGRect) -> CGRect {
        let side: CGFloat = 14
        return CGRect(x: node.maxX - side / 2, y: node.midY - side / 2, width: side, height: side)
    }

    static func connector(from source: CGRect, to target: CGRect) -> Connector {
        let start = CGPoint(x: source.maxX, y: source.midY)
        let end = CGPoint(x: target.minX, y: target.midY)
        let reach = max(abs(end.x - start.x) * 0.45, 48)
        let outward: CGFloat = end.x >= start.x ? 1 : -1
        return Connector(
            start: start,
            control1: CGPoint(x: start.x + reach * outward, y: start.y),
            control2: CGPoint(x: end.x - reach * outward, y: end.y),
            end: end
        )
    }

    static func connector(from source: CGRect, to point: CGPoint) -> Connector {
        connector(from: source, to: CGRect(origin: point, size: .zero))
    }

    static func point(on connector: Connector, t: CGFloat) -> CGPoint {
        let u = 1 - t
        let tt = t * t, uu = u * u
        let uuu = uu * u, ttt = tt * t
        return CGPoint(
            x: uuu * connector.start.x + 3 * uu * t * connector.control1.x + 3 * u * tt * connector.control2.x + ttt * connector.end.x,
            y: uuu * connector.start.y + 3 * uu * t * connector.control1.y + 3 * u * tt * connector.control2.y + ttt * connector.end.y
        )
    }

    static func arrow(at end: CGPoint, from control: CGPoint, length: CGFloat = 10, width: CGFloat = 7) -> [CGPoint] {
        let dx = end.x - control.x, dy = end.y - control.y
        let span = max(hypot(dx, dy), 0.001)
        let ux = dx / span, uy = dy / span
        let px = -uy, py = ux
        let base = CGPoint(x: end.x - ux * length, y: end.y - uy * length)
        return [
            end,
            CGPoint(x: base.x + px * width / 2, y: base.y + py * width / 2),
            CGPoint(x: base.x - px * width / 2, y: base.y - py * width / 2),
        ]
    }

    static func distance(from point: CGPoint, to connector: Connector, samples: Int = 24) -> CGFloat {
        var best = CGFloat.greatestFiniteMagnitude
        var previous = connector.start
        for index in 1...max(samples, 1) {
            let next = Self.point(on: connector, t: CGFloat(index) / CGFloat(max(samples, 1)))
            best = min(best, distance(from: point, toSegment: previous, next))
            previous = next
        }
        return best
    }

    static func screen(at point: CGPoint, in screens: [TreeScreen], devices: (TreeScreen) -> DeviceFrame) -> TreeScreen? {
        screens.last { screenFrame($0, device: devices($0)).contains(point) }
    }

    static func links(in content: TreeContent) -> [Link] {
        var found: [Link] = []
        for screen in content.screens {
            collect(in: screen.root, origin: .zero, screen: screen, content: content, into: &found)
        }
        return found
    }

    struct NodeFrame: Equatable, Sendable, Identifiable {
        var id: String { "\(node.id.uuidString)-\(Int(frame.minX))-\(Int(frame.minY))" }
        var node: LayerNode
        var frame: CGRect
    }

    static func wiredNodes(on screen: TreeScreen, components: [UserComponent]) -> [NodeFrame] {
        var found: [NodeFrame] = []
        collectWired(in: screen.root, origin: .zero, components: components, into: &found)
        return found
    }

    static func tappableNodes(on screen: TreeScreen, components: [UserComponent]) -> [NodeFrame] {
        var found: [NodeFrame] = []
        collectTappable(in: screen.root, origin: .zero, components: components, into: &found)
        return found
    }

    private static func collect(in node: LayerNode, origin: CGPoint, screen: TreeScreen, content: TreeContent, into found: inout [Link]) {
        let drawn = ComponentResolver.resolved(node, in: content.components)
        let frame = CGRect(origin: CGPoint(x: origin.x + node.frame.minX, y: origin.y + node.frame.minY), size: node.frame.size)
        if let interaction = node.interaction, node.controlState != .disabled {
            let source = nodeCanvasFrame(frame, on: screen)
            let target = interaction.screenID.flatMap { id in
                content.screens.first { $0.id == id }.map { screenFrame($0, device: content.device(of: $0)) }
            }
            found.append(Link(nodeID: node.id, sourceScreenID: screen.id, interaction: interaction, source: source, target: target))
        }
        let childOrigin = node.instance == nil ? CGPoint(x: origin.x + node.frame.minX, y: origin.y + node.frame.minY) : frame.origin
        let children = node.instance == nil ? node.children : drawn.children
        for child in children where !child.isHidden {
            collect(in: child, origin: childOrigin, screen: screen, content: content, into: &found)
        }
    }

    private static func collectWired(in node: LayerNode, origin: CGPoint, components: [UserComponent],
                                     into found: inout [NodeFrame]) {
        let drawn = ComponentResolver.resolved(node, in: components)
        let frame = CGRect(origin: CGPoint(x: origin.x + node.frame.minX, y: origin.y + node.frame.minY), size: node.frame.size)
        if node.interaction != nil, node.controlState != .disabled, !node.isHidden {
            found.append(NodeFrame(node: node, frame: frame))
        }
        let childOrigin = frame.origin
        let children = node.instance == nil ? node.children : drawn.children
        for child in children where !child.isHidden {
            collectWired(in: child, origin: childOrigin, components: components, into: &found)
        }
    }

    private static func collectTappable(in node: LayerNode, origin: CGPoint, components: [UserComponent],
                                        into found: inout [NodeFrame]) {
        let drawn = ComponentResolver.resolved(node, in: components)
        let frame = CGRect(origin: CGPoint(x: origin.x + node.frame.minX, y: origin.y + node.frame.minY), size: node.frame.size)
        if PreviewPlay.isTappable(node), !node.isHidden {
            found.append(NodeFrame(node: node, frame: frame))
        }
        let childOrigin = frame.origin
        let children = node.instance == nil ? node.children : drawn.children
        for child in children where !child.isHidden {
            collectTappable(in: child, origin: childOrigin, components: components, into: &found)
        }
    }

    private static func distance(from point: CGPoint, toSegment start: CGPoint, _ end: CGPoint) -> CGFloat {
        let dx = end.x - start.x, dy = end.y - start.y
        let length = dx * dx + dy * dy
        guard length > 0 else { return hypot(point.x - start.x, point.y - start.y) }
        let t = min(max(((point.x - start.x) * dx + (point.y - start.y) * dy) / length, 0), 1)
        return hypot(point.x - (start.x + t * dx), point.y - (start.y + t * dy))
    }
}

enum PreviewPlay {
    struct LiveSlot: Hashable, Sendable {
        var nodeID: UUID
        var instanceID: UUID?
    }

    struct Target: Equatable, Sendable {
        var node: LayerNode
        var instanceID: UUID?
        var frame: CGRect
    }

    struct Session: Equatable, Sendable {
        var origin: UUID
        var stack: [UUID]
        var sheet: UUID?
        var cover: UUID?
        var live: [LiveSlot: Bool] = [:]
        var transition: FlowTransition = .default

        var shown: UUID { cover ?? sheet ?? stack.last ?? origin }
        var underlying: UUID { stack.last ?? origin }
        var canGoBack: Bool { cover != nil || sheet != nil || stack.count > 1 }
        var presentsModal: Bool { cover != nil || sheet != nil }
    }

    static func start(on screenID: UUID) -> Session {
        Session(origin: screenID, stack: [screenID], sheet: nil, cover: nil, live: [:], transition: .default)
    }

    static func startScreen(in content: TreeContent, selectedScreenID: UUID?) -> UUID? {
        if let id = content.startScreenID, content.screens.contains(where: { $0.id == id }) { return id }
        if let selectedScreenID, content.screens.contains(where: { $0.id == selectedScreenID }) { return selectedScreenID }
        return content.screens.first?.id
    }

    static func applying(_ interaction: LayerInteraction, to session: Session, screens: [TreeScreen]) -> Session {
        var next = session
        next.transition = interaction.transition
        switch interaction {
        case .push(let screenID, _):
            guard screens.contains(where: { $0.id == screenID }) else { return session }
            next.sheet = nil
            next.cover = nil
            next.stack.append(screenID)
        case .presentSheet(let screenID, _):
            guard screens.contains(where: { $0.id == screenID }) else { return session }
            next.cover = nil
            next.sheet = screenID
        case .fullScreenCover(let screenID, _):
            guard screens.contains(where: { $0.id == screenID }) else { return session }
            next.sheet = nil
            next.cover = screenID
        case .switchTab(let screenID, _):
            guard screens.contains(where: { $0.id == screenID }) else { return session }
            next.sheet = nil
            next.cover = nil
            next.stack = [screenID]
            next.origin = screenID
        case .dismiss:
            if next.cover != nil {
                next.cover = nil
            } else if next.sheet != nil {
                next.sheet = nil
            } else if next.stack.count > 1 {
                next.stack.removeLast()
            }
        }
        return next
    }

    static func interaction(at node: LayerNode, in root: LayerNode) -> LayerInteraction? {
        if let found = node.interaction { return found }
        return firstInteraction(in: root)
    }

    static func isTappable(_ node: LayerNode) -> Bool {
        guard node.controlState != .disabled, !node.isHidden else { return false }
        if node.interaction != nil { return true }
        return isStateful(node)
    }

    static func isStateful(_ node: LayerNode) -> Bool {
        node.kind == .toggle || node.kind == .checkbox || node.kind == .radio
    }

    static func hit(_ point: CGPoint, in root: LayerNode, components: [UserComponent]) -> Target? {
        hit(point, in: root, origin: .zero, instanceID: nil, components: components)
    }

    static func toggling(_ target: Target, in session: Session, documentOn: Bool) -> Session {
        guard isStateful(target.node), target.node.controlState != .disabled else { return session }
        var next = session
        let slot = LiveSlot(nodeID: target.node.id, instanceID: target.instanceID)
        let current = next.live[slot] ?? documentOn
        next.live[slot] = !current
        return next
    }

    static func applyingLive(_ session: Session, to screen: TreeScreen, components: [UserComponent]) -> TreeScreen {
        var shown = screen
        shown.root = applyingLive(session, to: screen.root, instanceID: nil, components: components)
        return shown
    }

    static func swipeBack(from start: CGPoint, translation: CGSize, edge: CGFloat = 28, threshold: CGFloat = 80) -> Bool {
        start.x <= edge && translation.width >= threshold && abs(translation.height) < translation.width
    }

    static func swipeDown(translation: CGSize, threshold: CGFloat = 80) -> Bool {
        translation.height >= threshold && abs(translation.width) < translation.height
    }

    private static func firstInteraction(in node: LayerNode) -> LayerInteraction? {
        if let interaction = node.interaction { return interaction }
        for child in node.children {
            if let found = firstInteraction(in: child) { return found }
        }
        return nil
    }

    private static func hit(_ point: CGPoint, in node: LayerNode, origin: CGPoint, instanceID: UUID?,
                            components: [UserComponent]) -> Target? {
        guard !node.isHidden else { return nil }
        let frame = CGRect(origin: CGPoint(x: origin.x + node.frame.minX, y: origin.y + node.frame.minY), size: node.frame.size)
        let drawn = ComponentResolver.resolved(node, in: components)
        let nestedInstance = node.instance == nil ? instanceID : node.id
        let childOrigin = node.instance == nil ? frame.origin : frame.origin
        let children = node.instance == nil ? node.children : drawn.children
        for child in children.reversed() where !child.isHidden {
            if let found = hit(point, in: child, origin: childOrigin, instanceID: nestedInstance, components: components) {
                return found
            }
        }
        guard frame.contains(point), isTappable(node) else { return nil }
        return Target(node: node, instanceID: instanceID, frame: frame)
    }

    private static func applyingLive(_ session: Session, to node: LayerNode, instanceID: UUID?,
                                     components: [UserComponent]) -> LayerNode {
        var next = node
        let slot = LiveSlot(nodeID: node.id, instanceID: instanceID)
        if let isOn = session.live[slot] { next.content.isOn = isOn }
        if node.instance != nil {
            var overrides = next.instance?.overrides ?? []
            let drawn = ComponentResolver.resolved(node, in: components)
            applyLiveOverrides(session, in: drawn, instanceID: node.id, overrides: &overrides)
            next.instance?.overrides = overrides
        } else {
            next.children = node.children.map { applyingLive(session, to: $0, instanceID: instanceID, components: components) }
        }
        return next
    }

    private static func applyLiveOverrides(_ session: Session, in node: LayerNode, instanceID: UUID,
                                           overrides: inout [ComponentOverride]) {
        let slot = LiveSlot(nodeID: node.id, instanceID: instanceID)
        if let isOn = session.live[slot] {
            overrides.removeAll { $0.nodeID == node.id }
            overrides.append(ComponentOverride(nodeID: node.id, isOn: isOn))
        }
        for child in node.children {
            applyLiveOverrides(session, in: child, instanceID: instanceID, overrides: &overrides)
        }
    }
}
