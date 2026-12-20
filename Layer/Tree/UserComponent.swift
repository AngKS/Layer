import CoreGraphics
import Foundation

enum ControlState: String, Equatable, Sendable, Codable, CaseIterable {
    case normal, disabled, selected, error

    var canvasOpacity: Double {
        switch self {
        case .disabled: 0.4
        case .normal, .selected, .error: 1
        }
    }
}

enum LayerInteraction: Equatable, Sendable {
    case push(screenID: UUID)
    case presentSheet(screenID: UUID)
    case dismiss

    var screenID: UUID? {
        switch self {
        case .push(let screenID), .presentSheet(let screenID): screenID
        case .dismiss: nil
        }
    }
}

extension LayerInteraction: Codable {
    private enum CodingKeys: String, CodingKey { case kind, screenID }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .kind) {
        case "push":
            self = .push(screenID: try container.decode(UUID.self, forKey: .screenID))
        case "presentSheet", "sheet":
            self = .presentSheet(screenID: try container.decode(UUID.self, forKey: .screenID))
        case "dismiss":
            self = .dismiss
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: other)
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .push(let screenID):
            try container.encode("push", forKey: .kind)
            try container.encode(screenID, forKey: .screenID)
        case .presentSheet(let screenID):
            try container.encode("presentSheet", forKey: .kind)
            try container.encode(screenID, forKey: .screenID)
        case .dismiss:
            try container.encode("dismiss", forKey: .kind)
        }
    }
}

struct ComponentOverride: Equatable, Sendable, Codable {
    var nodeID: UUID
    var text: String?
    var symbol: String?
    var imageID: UUID?
    var isOn: Bool?

    var isEmpty: Bool { text == nil && symbol == nil && imageID == nil && isOn == nil }

    init(nodeID: UUID, text: String? = nil, symbol: String? = nil, imageID: UUID? = nil, isOn: Bool? = nil) {
        self.nodeID = nodeID
        self.text = text
        self.symbol = symbol
        self.imageID = imageID
        self.isOn = isOn
    }
}

struct ComponentInstance: Equatable, Sendable, Codable {
    var componentID: UUID
    var overrides: [ComponentOverride] = []

    func override(for nodeID: UUID) -> ComponentOverride? {
        overrides.first { $0.nodeID == nodeID }
    }
}

struct UserComponent: Identifiable, Equatable, Sendable, Codable {
    var id = UUID()
    var name: String
    var root: LayerNode

    init(name: String, root: LayerNode, id: UUID = UUID()) {
        self.id = id
        self.name = name
        self.root = root
    }

    var typeName: String { TreeScreen.typeName(forScreenNamed: name) }
}

enum ComponentResolver {
    static func component(_ id: UUID, in components: [UserComponent]) -> UserComponent? {
        components.first { $0.id == id }
    }

    static func resolved(_ node: LayerNode, in components: [UserComponent]) -> LayerNode {
        guard let instance = node.instance, let definition = component(instance.componentID, in: components) else { return node }
        var drawn = applying(instance.overrides, to: definition.root)
        drawn.frame = CGRect(origin: .zero, size: node.frame.size == .zero ? drawn.frame.size : node.frame.size)
        drawn.rotation = nil
        drawn.scale = nil
        return drawn
    }

    static func applying(_ overrides: [ComponentOverride], to root: LayerNode) -> LayerNode {
        var node = root
        if let override = overrides.first(where: { $0.nodeID == node.id }) {
            if let text = override.text { node.content.text = text }
            if let symbol = override.symbol { node.content.symbol = symbol }
            if let imageID = override.imageID { node.content.imageID = imageID }
            if let isOn = override.isOn { node.content.isOn = isOn }
        }
        node.children = node.children.map { applying(overrides, to: $0) }
        return node
    }

    static func overridableNodes(in root: LayerNode) -> [LayerNode] {
        var found: [LayerNode] = []
        func walk(_ node: LayerNode) {
            if node.kind.hasText || node.content.symbol != nil || node.content.imageID != nil || node.kind == .toggle
                || node.kind == .checkbox || node.kind == .radio {
                found.append(node)
            }
            for child in node.children { walk(child) }
        }
        walk(root)
        return found
    }

    static func parameterName(for node: LayerNode, used: inout Set<String>) -> String {
        let raw = (node.name ?? node.kind.layerName).filter { $0.isLetter || $0.isNumber }
        var base = raw.isEmpty ? "value" : raw.prefix(1).lowercased() + raw.dropFirst()
        if base.first?.isNumber == true { base = "value" + base }
        var name = String(base)
        var number = 2
        while used.contains(name.lowercased()) {
            name = "\(base)\(number)"
            number += 1
        }
        used.insert(name.lowercased())
        return name
    }
}

enum PreviewPlay {
    struct Session: Equatable, Sendable {
        var origin: UUID
        var stack: [UUID]
        var sheet: UUID?

        var shown: UUID { sheet ?? stack.last ?? origin }
    }

    static func start(on screenID: UUID) -> Session {
        Session(origin: screenID, stack: [screenID], sheet: nil)
    }

    static func applying(_ interaction: LayerInteraction, to session: Session, screens: [TreeScreen]) -> Session {
        var next = session
        switch interaction {
        case .push(let screenID):
            guard screens.contains(where: { $0.id == screenID }) else { return session }
            next.sheet = nil
            next.stack.append(screenID)
        case .presentSheet(let screenID):
            guard screens.contains(where: { $0.id == screenID }) else { return session }
            next.sheet = screenID
        case .dismiss:
            if next.sheet != nil {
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

    private static func firstInteraction(in node: LayerNode) -> LayerInteraction? {
        if let interaction = node.interaction { return interaction }
        for child in node.children {
            if let found = firstInteraction(in: child) { return found }
        }
        return nil
    }
}
