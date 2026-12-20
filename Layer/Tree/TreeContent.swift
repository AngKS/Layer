import CoreGraphics
import Foundation

struct TreeScreen: Identifiable, Equatable, Sendable, Codable, KeepsUnknownKeys {
    var id = UUID()
    var name: String
    var origin: CGPoint
    var scale: CGFloat
    var deviceID: String?
    var isLocked: Bool?
    var colorScheme: ColorSchemeChoice?
    var root: LayerNode
    var unknownKeys = UnknownKeys()

    var resolvedColorScheme: ColorSchemeChoice { colorScheme ?? .light }

    var device: DeviceFrame { DeviceFrame.named(deviceID) }

    init(name: String, origin: CGPoint, scale: CGFloat, deviceID: String?, root: LayerNode? = nil) {
        self.name = name
        self.origin = origin
        self.scale = scale
        self.deviceID = deviceID
        self.root = root ?? LayerNode(kind: .group)
        keepRootToDevice()
    }

    mutating func keepRootToDevice() { keepRootToDevice(device) }

    mutating func keepRootToDevice(_ device: DeviceFrame) {
        root.kind = .group
        root.frame = CGRect(origin: .zero, size: device.size)
        root.width = LayerNode.Sizing(.fixed)
        root.height = LayerNode.Sizing(.fixed)
        root.rotation = nil
    }

    enum CodingKeys: String, CodingKey {
        case id, name, origin, scale, deviceID, isLocked, colorScheme, root
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        origin = try container.decode(CGPoint.self, forKey: .origin)
        scale = try container.decode(CGFloat.self, forKey: .scale)
        deviceID = try container.decodeIfPresent(String.self, forKey: .deviceID)
        isLocked = try container.decodeIfPresent(Bool.self, forKey: .isLocked)
        colorScheme = try? container.decodeIfPresent(ColorSchemeChoice.self, forKey: .colorScheme)
        root = try container.decode(LayerNode.self, forKey: .root)
        unknownKeys = try UnknownKeys(from: decoder, besides: CodingKeys.self)
        keepRootToDevice()
    }

    func encode(to encoder: any Encoder) throws {
        try unknownKeys.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(origin, forKey: .origin)
        try container.encode(scale, forKey: .scale)
        try container.encodeIfPresent(deviceID, forKey: .deviceID)
        try container.encodeIfPresent(isLocked, forKey: .isLocked)
        try container.encodeIfPresent(colorScheme, forKey: .colorScheme)
        try container.encode(root, forKey: .root)
    }
}

struct TreeContent: Equatable, Sendable, Codable, KeepsUnknownKeys {
    var screens: [TreeScreen] = []
    var canvas: [LayerNode] = []
    var unreadCanvas: [LayerNode.UnreadChild] = []
    var unreadScreens: [LayerNode.UnreadChild] = []
    var title: String?
    var settings = CanvasSettings()
    var components: [UserComponent] = []
    var startScreenID: UUID?
    var unknownKeys = UnknownKeys()
    var manifestUnknownKeys = UnknownKeys()

    init() {}

    var resolvedStartScreenID: UUID? {
        if let startScreenID, screens.contains(where: { $0.id == startScreenID }) { return startScreenID }
        return screens.first?.id
    }

    enum CodingKeys: String, CodingKey {
        case screens, canvas, title, settings, components, startScreenID
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.screens), try !container.decodeNil(forKey: .screens) {
            var list = try container.nestedUnkeyedContainer(forKey: .screens)
            while !list.isAtEnd {
                let index = list.currentIndex
                if let screen = try? list.decode(TreeScreen.self) {
                    screens.append(screen)
                } else {
                    unreadScreens.append(LayerNode.UnreadChild(index: index, raw: try list.decode(JSONValue.self)))
                }
            }
        }
        if container.contains(.canvas), try !container.decodeNil(forKey: .canvas) {
            var list = try container.nestedUnkeyedContainer(forKey: .canvas)
            (canvas, unreadCanvas) = try LayerNode.read(from: &list)
        }
        title = try container.decodeIfPresent(String.self, forKey: .title)
        settings = try container.decodeIfPresent(CanvasSettings.self, forKey: .settings) ?? CanvasSettings()
        components = (try? container.decodeIfPresent([UserComponent].self, forKey: .components)) ?? []
        startScreenID = try container.decodeIfPresent(UUID.self, forKey: .startScreenID)
        unknownKeys = try UnknownKeys(from: decoder, besides: CodingKeys.self)
    }

    func encode(to encoder: any Encoder) throws {
        try unknownKeys.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        var screenList = container.nestedUnkeyedContainer(forKey: .screens)
        try LayerNode.write(screens, with: unreadScreens, to: &screenList)
        var list = container.nestedUnkeyedContainer(forKey: .canvas)
        try LayerNode.write(canvas, with: unreadCanvas, to: &list)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encode(settings, forKey: .settings)
        if !components.isEmpty { try container.encode(components, forKey: .components) }
        try container.encodeIfPresent(startScreenID, forKey: .startScreenID)
    }
}

enum TreeManifest {
    static let version = 4

    enum ReadError: LocalizedError, Equatable {
        case olderVersion(Int)
        case newerVersion(Int)
        case unreadable

        var errorDescription: String? {
            switch self {
            case .olderVersion: "This design was made by an earlier version of Layer and can't be opened by this one."
            case .newerVersion: "This design was saved by a newer version of Layer. Update Layer to open it."
            case .unreadable: "This design can't be read."
            }
        }
    }

    static func encode(_ content: TreeContent, fileName: String?, version: Int = TreeManifest.version) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(WithUnknownKeys(File(content: content, fileName: fileName, version: version)))
    }

    static func decode(_ data: Data) throws -> (content: TreeContent, fileName: String?) {
        guard let header = try? JSONDecoder().decode(Header.self, from: data) else { throw ReadError.unreadable }
        if header.version < version { throw ReadError.olderVersion(header.version) }
        if header.version > version { throw ReadError.newerVersion(header.version) }
        guard var file = try? JSONDecoder().decode(File.self, from: data) else { throw ReadError.unreadable }
        file.content.manifestUnknownKeys = file.unknownKeys
        return (file.content, file.fileName)
    }

    private struct Header: Decodable {
        var version: Int
    }

    private struct File: Codable, KeepsUnknownKeys {
        var content: TreeContent
        var fileName: String?
        var version = TreeManifest.version
        var unknownKeys: UnknownKeys { content.manifestUnknownKeys }

        enum CodingKeys: String, CodingKey {
            case version, content, fileName
        }

        init(content: TreeContent, fileName: String?, version: Int) {
            self.content = content
            self.fileName = fileName
            self.version = version
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            content = try container.decode(TreeContent.self, forKey: .content)
            fileName = try container.decodeIfPresent(String.self, forKey: .fileName)
            content.manifestUnknownKeys = try UnknownKeys(from: decoder, besides: CodingKeys.self)
        }

        func encode(to encoder: any Encoder) throws {
            try unknownKeys.encode(to: encoder)
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(version, forKey: .version)
            try container.encode(content, forKey: .content)
            try container.encodeIfPresent(fileName, forKey: .fileName)
        }
    }
}
