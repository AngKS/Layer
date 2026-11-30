import CoreGraphics
import Foundation
import Testing
@testable import Layer

// Blocks in A2UI (spec §9): a block exports as the plain components it placed, its container's Layer look naming the
// block beside its properties, and reads back as the same block; another renderer, or a file without the mark, sees
// plain components.

@Suite struct BlockA2UITests {
    private static let blocks: [LayerNode] = [
        LayerNode.block(Catalogue.imageGallery, setting: [.columns: .number(2), .count: .number(5), .aspect: .text("16:9")]),
        LayerNode.block(Catalogue.profileHeader, setting: [.actions: .bool(false)]),
        LayerNode.block(Catalogue.statRow, setting: [.count: .number(4)]),
        LayerNode.block(Catalogue.emptyState, setting: [.symbol: .text("magnifyingglass")]),
        LayerNode.block(Catalogue.bottomActionBar, setting: [.secondary: .bool(true)]),
    ]

    /// A column screen root holding `children`.
    private static func screen(_ children: [LayerNode]) -> LayerNode {
        var root = Outline.parse("title: Blocks", isComplete: true)
        root.children += children
        return root
    }

    /// The components of `root`'s export.
    private static func components(_ root: LayerNode) throws -> [[String: Any]] {
        let lines = A2UIExporter.jsonLines(for: root, surfaceID: "s").split(separator: "\n")
        let update = try #require(try JSONSerialization.jsonObject(with: Data(lines[1].utf8)) as? [String: Any])
        return try #require((update["updateComponents"] as? [String: Any])?["components"] as? [[String: Any]])
    }

    private static func layerLook(_ component: [String: Any]) -> [String: Any]? {
        ((component["@metadata"] as? [String: Any])?["extensions"] as? [String: Any])?["layer"] as? [String: Any]
    }

    private static func imported(_ root: LayerNode) throws -> LayerNode {
        let data = Data(A2UIExporter.jsonLines(for: root, surfaceID: "s").utf8)
        return try #require(A2UIImporter.importJSON(data).screens.first?.root)
    }

    private static func marked(in node: LayerNode) -> [LayerNode] {
        (node.block != nil ? [node] : []) + node.children.flatMap(marked)
    }

    @Test func aBlockExportsAsItsComponentsWithTheBlockInItsContainersLook() throws {
        let gallery = Self.blocks[0]
        let components = try Self.components(Self.screen([gallery]))
        let container = try #require(components.first { $0["id"] as? String == "n_" + gallery.id.uuidString.replacingOccurrences(of: "-", with: "").lowercased() })
        #expect(container["component"] as? String == "LayerGrid")
        let look = try #require(Self.layerLook(container))
        #expect(look["block"] as? String == "imageGallery")
        let content = try #require(look["content"] as? [String: Any])
        #expect(content["columns"] as? Double == 2 && content["count"] as? Double == 5 && content["aspect"] as? String == "16:9")
        #expect(components.filter { $0["component"] as? String == "Image" }.count == 5)
        // Only the container names the block.
        #expect(components.filter { Self.layerLook($0)?["block"] != nil }.count == 1)
    }

    @Test func eachBlockReadsBackAsTheSameBlock() throws {
        let root = try Self.imported(Self.screen(Self.blocks))
        let read = Self.marked(in: root)
        #expect(read.map(\.block?.id) == Self.blocks.map(\.block?.id))
        for (back, placed) in zip(read, Self.blocks) {
            #expect(back.content == placed.content, "\(placed.block?.id ?? "")")
            #expect(back.isUntouched(asMade: placed), "\(placed.block?.id ?? "")")
        }
        // Fixed sizes come back: the 88 pt avatar and the 56 pt symbol.
        let avatar = try #require(read[1].leaves.first { $0.kind == .avatar })
        #expect(avatar.frame.size == CGSize(width: 88, height: 88))
        let symbol = try #require(read[3].leaves.first { $0.kind == .symbol })
        #expect(symbol.frame.size == CGSize(width: 56, height: 56))
        #expect(read[4].pin == .bottom)
        // Each node's key is its own.
        var keys: [String] = []
        func gather(_ node: LayerNode) {
            if let key = node.source?.key { keys.append(key) }
            node.children.forEach(gather)
        }
        gather(root)
        #expect(Set(keys).count == keys.count)
    }

    @Test func withoutTheMarkTheComponentsArePlain() throws {
        var lines = A2UIExporter.jsonLines(for: Self.screen([Self.blocks[0]]), surfaceID: "s")
        lines = lines.replacingOccurrences(of: "\"block\":\"imageGallery\",", with: "")
            .replacingOccurrences(of: ",\"block\":\"imageGallery\"", with: "")
        #expect(!lines.contains("imageGallery"))
        let root = try #require(A2UIImporter.importJSON(Data(lines.utf8)).screens.first?.root)
        #expect(Self.marked(in: root).isEmpty)
        #expect(root.leaves.filter { $0.kind == .image }.count == 5)

        let unknown = A2UIExporter.jsonLines(for: Self.screen([Self.blocks[0]]), surfaceID: "s")
            .replacingOccurrences(of: "\"imageGallery\"", with: "\"spaceship\"")
        let read = try #require(A2UIImporter.importJSON(Data(unknown.utf8)).screens.first?.root)
        #expect(Self.marked(in: read).isEmpty)
        #expect(read.leaves.filter { $0.kind == .image }.count == 5)
    }
}
