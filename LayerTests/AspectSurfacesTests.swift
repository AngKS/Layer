import CoreGraphics
import Foundation
import Testing
@testable import Layer

// The aspect in code, voice, A2UI, Get Design Layout, the picture and the outline (plan 3, Task 8): an image's shape is
// written as its box's aspect ratio with the picture filling it, carried through A2UI and Get Design Layout, and voice
// says why it won't set the height of an image that keeps a shape.

@MainActor
@Suite struct AspectSurfacesTests {
    typealias Tests = SwiftUIExportTests

    private static func image(_ aspect: String?, frame: CGRect? = nil) -> LayerNode {
        var node = Tests.leaf(.image, frame: frame)
        if let aspect { node.content[.aspect] = .text(aspect) }
        return node
    }

    private static let column = Tests.stack(.vertical, spacing: 24)

    /// The lines of the image's view, trimmed: from `Image(` to its `.clipShape(`.
    private static func imageLines(in code: String) -> [String] {
        let lines = Tests.lines(code)
        guard let start = lines.firstIndex(where: { $0.hasPrefix("Image(") }),
              let end = lines[start...].firstIndex(where: { $0.hasPrefix(".clipShape(") }) else { return [] }
        return Array(lines[start...end])
    }

    // MARK: - Code

    @Test func anImageInAColumnIsWrittenInItsShape() throws {
        let wide = Self.imageLines(in: Tests.code(Tests.design(Self.column, [Self.image("16:9")])))
        let box = ".frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)"
        let order = [".scaledToFill()", box, ".aspectRatio(16 / 9, contentMode: .fit)", ".clipShape("]
        let places = order.map { line in wide.firstIndex { $0.hasPrefix(line) } }
        #expect(places.allSatisfy { $0 != nil }, "\(wide)")
        #expect(places.compactMap { $0 } == places.compactMap { $0 }.sorted(), "\(wide)")
        #expect(!wide.contains { $0.contains("height:") }, "\(wide)")

        let square = Self.imageLines(in: Tests.code(Tests.design(Self.column, [Self.image("square")])))
        #expect(square.contains(".aspectRatio(1, contentMode: .fit)"), "\(square)")

        var narrow = Self.image("4:3")
        narrow.width = LayerNode.Sizing(.fixed)
        narrow.frame.size.width = 200
        let fixed = Self.imageLines(in: Tests.code(Tests.design(Self.column, [narrow])))
        let aspect = try #require(fixed.firstIndex(of: ".aspectRatio(4 / 3, contentMode: .fit)"), "\(fixed)")
        let width = try #require(fixed.firstIndex(of: ".frame(width: 200)"), "\(fixed)")
        #expect(aspect < width)
    }

    @Test func anImageOnAFreeRootIsWrittenAtItsFrame() {
        let code = Tests.code(Tests.design(.free, [Self.image("16:9", frame: CGRect(x: 20, y: 100, width: 333, height: 120))]))
        #expect(code.contains(".frame(width: 333, height: 187)"))
        #expect(!code.contains(".aspectRatio"))
    }

    // MARK: - A2UI and Get Design Layout

    @Test func theAspectGoesThroughA2UI() throws {
        let content = Tests.design(Self.column, [Self.image("16:9")])
        let data = Data(A2UIExporter.jsonLines(for: content.screens[0], surfaceID: "s").utf8)
        func image(in result: A2UIImport) throws -> LayerNode {
            let root = try #require(result.screens.first?.root)
            return try #require(root.leaves.first { $0.kind == .image })
        }
        #expect(try image(in: A2UIImporter.importJSON(data)).content[.aspect] == .text("16:9"))
        let foreign = A2UIImporter.importJSON(data, tokens: .standard, trustsLayerLook: false)
        #expect(try image(in: foreign).content.others.isEmpty)
    }

    @Test func getDesignLayoutTellsTheAspect() throws {
        let shaped = Self.image("16:9"), plain = Self.image(nil)
        let content = Tests.design(Self.column, [shaped, plain])
        let json = DesignLayoutWriter.json(for: DesignSnapshot(id: "design", name: "Images", content: content, modified: nil))
        let layout = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let elements = try #require((layout["screens"] as? [[String: Any]])?.first?["elements"] as? [[String: Any]])
        func entry(_ id: UUID) throws -> [String: Any] {
            try #require(elements.first { ($0["id"] as? String)?.hasSuffix(id.uuidString) == true })
        }
        #expect(try entry(shaped.id)["aspect"] as? String == "16:9")
        #expect(try entry(plain.id)["aspect"] == nil)
    }

    // MARK: - Voice

    @Test func voiceWontSetTheHeightOfAnImageWithAnAspect() throws {
        let app = AppModel(document: LayerDocument())
        app.phoneLine = PhoneLine()
        let image = Self.image("16:9", frame: CGRect(x: 20, y: 100, width: 333, height: 120))
        var screen = TreeScreen(name: "Photos", origin: CGPoint(x: 4000, y: 4000), scale: 0.6, deviceID: nil)
        screen.root.children = [image]
        _ = app.store.addScreen(screen)
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)
        let handle = handles.handle(forNode: image.id)
        let line = "\(handle) keeps its 16:9 shape, so its height follows its width. Give it a width, or make it any aspect first."
        let before = try #require(app.store.node(image.id)?.frame)
        #expect(before.size == CGSize(width: 333, height: 187))

        #expect(box.moveElement(element: handle, x: nil, y: nil, width: nil, height: "300", takeOut: nil) == line)
        #expect(app.store.node(image.id)?.frame == before)

        let reply = box.moveElement(element: handle, x: nil, y: nil, width: "200", height: "300", takeOut: nil)
        #expect(app.store.node(image.id)?.frame.size == CGSize(width: 200, height: 113))
        #expect(reply.contains(line), "\(reply)")
    }

    // MARK: - The picture and the outline

    @Test func thePictureAndTheOutlineCarryTheAspect() throws {
        let app = AppModel(document: LayerDocument())
        let image = Self.image("16:9", frame: CGRect(x: 20, y: 100, width: 333, height: 120))
        var screen = TreeScreen(name: "Photos", origin: .zero, scale: 1, deviceID: nil)
        screen.root.children = [image]
        _ = app.store.addScreen(screen)
        let lines = CanvasPicture.capture(from: app, handles: VoiceHandles()).text(.full).split(separator: "\n")
        let imageLine = try #require(lines.first { $0.contains(" image ") })
        #expect(imageLine.contains("16:9"), "\(imageLine)")

        for readsNumbers in [true, false] {
            let root = Outline.parse("image [16:9]", isComplete: true, tokens: .standard, readsLookNumbers: readsNumbers)
            let parsed = try #require(root.leaves.first { $0.kind == .image })
            #expect(parsed.content[.aspect] == .text("16:9"), "reads numbers: \(readsNumbers)")
        }
    }
}
