import Foundation
import UIKit

struct FlowPrototypeBundle: Equatable, Sendable, Codable {
    static let schema = 1
    static let compressedLimit = 5 * 1024 * 1024

    var schemaVersion: Int
    var title: String?
    var startScreenID: UUID?
    var tokens: DesignTokens
    var customDevices: [DeviceFrame]
    var components: [UserComponent]
    var screens: [TreeScreen]
    var images: [String: Data]

    init(schemaVersion: Int = schema, title: String?, startScreenID: UUID?, tokens: DesignTokens,
         customDevices: [DeviceFrame], components: [UserComponent], screens: [TreeScreen], images: [String: Data]) {
        self.schemaVersion = schemaVersion
        self.title = title
        self.startScreenID = startScreenID
        self.tokens = tokens
        self.customDevices = customDevices
        self.components = components
        self.screens = screens
        self.images = images
    }

    var tree: TreeContent {
        var content = TreeContent()
        content.title = title
        content.startScreenID = startScreenID
        content.settings.tokens = tokens
        content.settings.customDevices = customDevices
        content.components = components
        content.screens = screens
        return content
    }

    static func pack(from content: TreeContent, pictures: [UUID: Data]) throws -> FlowPrototypeBundle {
        let screens = content.screens.map(stripped)
        let components = content.components.map { component -> UserComponent in
            var next = component
            next.root = stripped(component.root)
            return next
        }
        let referenced = referencedImageIDs(screens: screens, components: components)
        var images: [String: Data] = [:]
        for id in referenced {
            guard let picture = pictures[id], let packed = packedPicture(picture, longestSide: 1200, quality: 0.72) else { continue }
            images[id.uuidString] = packed
        }
        var bundle = FlowPrototypeBundle(
            title: content.title,
            startScreenID: content.resolvedStartScreenID,
            tokens: content.settings.tokens,
            customDevices: content.settings.customDevices,
            components: components,
            screens: screens,
            images: images
        )
        try bundle.fitCompressedLimit()
        return bundle
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) throws -> FlowPrototypeBundle {
        let bundle = try JSONDecoder().decode(FlowPrototypeBundle.self, from: data)
        guard bundle.schemaVersion == schema else { throw FlowShareError.invalidResponse }
        return bundle
    }

    func compressed() throws -> Data {
        try FlowGzip.compress(try encoded())
    }

    private mutating func fitCompressedLimit() throws {
        var payload = try compressed()
        var side: CGFloat = 1200
        var quality: CGFloat = 0.72
        while payload.count > Self.compressedLimit, side > 240 {
            side = max(240, (side * 0.7).rounded())
            quality = max(0.4, quality - 0.1)
            images = images.compactMapValues { Self.packedPicture($0, longestSide: side, quality: quality) }
            payload = try compressed()
        }
        if payload.count > Self.compressedLimit { throw FlowShareError.payloadTooLarge }
    }

    private static func stripped(_ screen: TreeScreen) -> TreeScreen {
        var next = screen
        next.root = stripped(screen.root)
        return next
    }

    private static func stripped(_ node: LayerNode) -> LayerNode {
        var next = node
        next.content.ink = nil
        next.sketch = nil
        next.children = node.children.compactMap { child in
            child.kind == .drawing ? nil : stripped(child)
        }
        return next
    }

    private static func referencedImageIDs(screens: [TreeScreen], components: [UserComponent]) -> Set<UUID> {
        var ids: Set<UUID> = []
        func visit(_ node: LayerNode) {
            if let id = node.content.imageID { ids.insert(id) }
            if let overrides = node.instance?.overrides {
                for override in overrides {
                    if let id = override.imageID { ids.insert(id) }
                }
            }
            node.children.forEach(visit)
        }
        screens.forEach { visit($0.root) }
        components.forEach { visit($0.root) }
        return ids
    }

    private static func packedPicture(_ data: Data, longestSide: CGFloat, quality: CGFloat) -> Data? {
        guard let cgImage = ImageImport.downsampled(data, longestSide: longestSide) else { return data }
        let image = UIImage(cgImage: cgImage)
        let hasAlpha: Bool = switch cgImage.alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast: true
        default: false
        }
        if hasAlpha { return image.pngData() ?? data }
        return image.jpegData(compressionQuality: quality) ?? data
    }
}
