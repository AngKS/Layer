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
        var id: FlowItem.ID { FlowItem.ID(nodeID: nodeID, instanceID: instanceID, outerID: outerID) }
        var nodeID: UUID
        var instanceID: UUID?
        var outerID: UUID?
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

    static func connector(from source: CGRect, to target: CGRect) -> Connector {
        let start = CGPoint(x: source.maxX, y: source.midY)
        let goesRight = target.minX >= start.x
        let end = CGPoint(x: goesRight ? target.minX : target.maxX, y: target.midY)
        let reach = max(abs(end.x - start.x) * 0.45, 48)
        return Connector(
            start: start,
            control1: CGPoint(x: start.x + reach, y: start.y),
            control2: CGPoint(x: end.x + (goesRight ? -reach : reach), y: end.y),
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
        content.screens.flatMap { screen in
            wiredItems(on: screen, components: content.components).compactMap { item in
                guard let interaction = item.node.interaction else { return nil }
                let target = interaction.screenID.flatMap { id in
                    content.screens.first { $0.id == id }.map { screenFrame($0, device: content.device(of: $0)) }
                }
                return Link(nodeID: item.node.id, instanceID: item.instanceID, outerID: item.outerID, sourceScreenID: screen.id,
                            interaction: interaction, source: nodeCanvasFrame(item.frame, on: screen), target: target)
            }
        }
    }

    static func wiredItems(on screen: TreeScreen, components: [UserComponent]) -> [FlowItem] {
        FlowItem.all(in: screen.root, components: components).filter {
            $0.node.interaction != nil && $0.node.controlState != .disabled && $0.isVisible
        }
    }

    static func linkableItems(on screen: TreeScreen, components: [UserComponent], selected: UUID?) -> [FlowItem] {
        FlowItem.all(in: screen.root, components: components).filter { item in
            guard item.node.id != screen.root.id, item.node.controlState != .disabled, item.isVisible else { return false }
            let isSelected = item.instanceID == nil ? item.node.id == selected
                : item.instanceID == selected && components.contains { $0.root.id == item.node.id }
            if item.node.interaction != nil || isSelected { return true }
            return item.instanceID == nil && item.node.instance == nil && item.node.kind == .button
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
