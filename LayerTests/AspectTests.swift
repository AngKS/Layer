import CoreGraphics
import Foundation
import Testing
@testable import Layer

// The image's aspect (plan 3, Task 7): none, square, 4:3, 16:9 or 3:4, a property set by look words, and wherever the
// image is its height follows its width, across devices too. A column root (spacing 24, start) on an iPhone screen has
// a content width of 353.

@MainActor
@Suite struct AspectTests {
    private static func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    /// An image as generation makes one: filling across, fitting down.
    private static func image(_ aspect: String? = nil) -> LayerNode {
        var node = LayerNode(kind: .image)
        (node.width, node.height) = NaturalSize.defaultSizing(for: .image)
        if let aspect { node.content[.aspect] = .text(aspect) }
        return node
    }

    private static func fixedImage(_ frame: CGRect, _ aspect: String? = nil) -> LayerNode {
        var node = LayerNode(kind: .image)
        node.frame = frame
        if let aspect { node.content[.aspect] = .text(aspect) }
        return node
    }

    private static let column = LayerNode.Layout.stack(LayerNode.Stack(axis: .vertical, spacing: 24, alignment: .start))

    private static func laidOut(layout: LayerNode.Layout?, _ children: [LayerNode], device: String? = nil) -> TreeContent {
        var screen = TreeScreen(name: "Screen", origin: .zero, scale: 1, deviceID: device)
        screen.root.layout = layout
        screen.root.children = children
        var content = TreeContent()
        content.screens = [screen]
        TreeRules.apply(to: &content, after: nil)
        return content
    }

    private static func frame(of id: UUID, in content: TreeContent) throws -> CGRect {
        func find(_ node: LayerNode) -> LayerNode? {
            node.id == id ? node : node.children.lazy.compactMap(find).first
        }
        let found = content.screens.lazy.compactMap { find($0.root) }.first ?? content.canvas.lazy.compactMap(find).first
        return try #require(found).frame
    }

    private static func isFinite(_ rect: CGRect) -> Bool {
        [rect.minX, rect.minY, rect.width, rect.height].allSatisfy(\.isFinite)
    }

    // MARK: - The property

    @Test func theImageDeclaresItsAspect() throws {
        let aspect = try #require(ElementKind.image.spec.property(.aspect))
        #expect(aspect == PropertySpec.aspect)
        #expect(aspect == PropertySpec(
            key: "aspect", type: .choice(["none", "square", "4:3", "16:9", "3:4"]), defaultValue: .text("none"),
            placeholder: nil, label: "Aspect", spokenName: "aspect ratio", outline: .lookWords([
                ValueWords(value: .text("none"), words: ["any aspect", "free aspect"]),
                ValueWords(value: .text("square"), words: ["square", "1:1"]),
                ValueWords(value: .text("4:3"), words: ["4:3"]),
                ValueWords(value: .text("16:9"), words: ["16:9"]),
                ValueWords(value: .text("3:4"), words: ["3:4"]),
            ])))
        for kind in ElementKind.allCases where kind != .image {
            #expect(kind.spec.property(.aspect) == nil, "\(kind)")
        }
        #expect(PropertySpec.ratio(ofAspect: "square") == 1)
        #expect(PropertySpec.ratio(ofAspect: "4:3") == CGFloat(4) / 3)
        #expect(PropertySpec.ratio(ofAspect: "16:9") == CGFloat(16) / 9)
        #expect(PropertySpec.ratio(ofAspect: "3:4") == CGFloat(3) / 4)
        #expect(PropertySpec.ratio(ofAspect: "none") == nil)
        #expect(PropertySpec.ratio(ofAspect: "21:9") == nil)
    }

    @Test func anAspectWordSetsIt() {
        var image = LayerNode(kind: .image)
        LookWords.look(from: ["16:9"]).apply(to: &image)
        #expect(image.content[.aspect] == .text("16:9"))
        for word in ["square", "1:1"] {
            var square = LayerNode(kind: .image)
            LookWords.look(from: [word]).apply(to: &square)
            #expect(square.content[.aspect] == .text("square"), "\(word)")
        }
        var free = LayerNode(kind: .image)
        LookWords.look(from: ["any aspect"]).apply(to: &free)
        #expect(free.content.others.isEmpty)

        let button = LayerNode.standard(.button)
        var styled = button
        LookWords.look(from: ["16:9"]).apply(to: &styled)
        #expect(styled == button)
    }

    @Test func settingAnAspectToNoneLeavesNothingWritten() throws {
        var image = LayerNode(kind: .image)
        image.set(.aspect, to: .text("16:9"))
        #expect(image.content[.aspect] == .text("16:9"))
        image.set(.aspect, to: .text("none"))
        #expect(image.content.others.isEmpty)
        #expect(!(try Self.json(image)).contains("aspect"))
    }

    @Test func anAspectIsAFlatKeyOfTheImage() throws {
        var image = LayerNode(kind: .image)
        image.content[.aspect] = .text("16:9")
        let written = try Self.json(image)
        #expect(written.contains(#""aspect":"16:9""#))
        #expect(try JSONDecoder().decode(LayerNode.self, from: Data(written.utf8)) == image)

        let json = """
        {"id":"\(UUID().uuidString)","kind":"group","children":[\
        {"id":"\(UUID().uuidString)","kind":"text","text":"Hi"},\
        {"id":"\(UUID().uuidString)","kind":"image","aspect":"21:9"}]}
        """
        let group = try JSONDecoder().decode(LayerNode.self, from: Data(json.utf8))
        #expect(group.children.count == 1)
        #expect(group.unreadChildren.map(\.index) == [1])
        #expect(try Self.json(group).contains(#""aspect":"21:9""#))
    }

    // MARK: - Layout

    @Test func anImageInAColumnIsAsTallAsItsShape() throws {
        let plain = Self.image()
        #expect(try Self.frame(of: plain.id, in: Self.laidOut(layout: Self.column, [plain])).size == CGSize(width: 353, height: 200))

        let square = Self.image("square")
        #expect(try Self.frame(of: square.id, in: Self.laidOut(layout: Self.column, [square])).size == CGSize(width: 353, height: 353))

        for (word, ratio) in [("4:3", CGFloat(4) / 3), ("16:9", CGFloat(16) / 9), ("3:4", CGFloat(3) / 4)] {
            let shaped = Self.image(word)
            let frame = try Self.frame(of: shaped.id, in: Self.laidOut(layout: Self.column, [shaped]))
            #expect(frame.width == 353)
            #expect(abs(frame.height - 353 / ratio) <= 1, "\(word): \(frame.height)")
        }

        var narrow = Self.image("16:9")
        narrow.width = LayerNode.Sizing(.fixed)
        narrow.frame.size.width = 200
        let frame = try Self.frame(of: narrow.id, in: Self.laidOut(layout: Self.column, [narrow]))
        #expect(abs(frame.height - 112.5) <= 1)

        var tall = Self.image("square")
        tall.height = LayerNode.Sizing(.fixed)
        tall.frame.size.height = 300
        #expect(try Self.frame(of: tall.id, in: Self.laidOut(layout: Self.column, [tall])).height == 353)
    }

    @Test func aSquareGalleryInAGrid() throws {
        var grid = LayerNode(kind: .group)
        grid.layout = .grid(LayerNode.Grid(columns: 3, columnSpacing: 8, rowSpacing: 8))
        (grid.width, grid.height) = (LayerNode.Sizing(.fill(weight: 1)), LayerNode.Sizing(.fit))
        grid.children = (0..<6).map { _ in Self.image("square") }
        let content = Self.laidOut(layout: Self.column, [grid])
        let laid = try #require(content.screens[0].root.children.first)
        for child in laid.children {
            #expect(abs(child.frame.height - child.frame.width) <= 1, "\(child.frame)")
        }
        #expect(Set(laid.children.map(\.frame.minY)).count == 2)
    }

    @Test func anImageOnAFreeRootKeepsItsShape() throws {
        let image = Self.fixedImage(CGRect(x: 20, y: 100, width: 333, height: 120), "16:9")
        let store = DesignStore(content: Self.laidOut(layout: nil, [image]))
        #expect(store.node(image.id)?.frame == CGRect(x: 20, y: 100, width: 333, height: 187))
        store.place(image.id, at: CGRect(x: 20, y: 100, width: 200, height: 120))
        #expect(store.node(image.id)?.frame.height == 113)

        let inGroup = Self.fixedImage(CGRect(x: 0, y: 0, width: 333, height: 120), "16:9")
        var group = LayerNode(kind: .group)
        group.layout = .free
        group.frame = CGRect(x: 20, y: 400, width: 333, height: 200)
        group.children = [inGroup, Self.fixedImage(CGRect(x: 0, y: 150, width: 40, height: 40))]
        let grouped = Self.laidOut(layout: nil, [group])
        #expect(try Self.frame(of: inGroup.id, in: grouped).size == CGSize(width: 333, height: 187))
    }

    @Test func aLooseImageOnTheCanvasKeepsItsShape() throws {
        var image = Self.fixedImage(CGRect(x: 600, y: 600, width: 300, height: 120), "square")
        image.scale = 1
        var content = TreeContent()
        content.canvas = [image]
        TreeRules.apply(to: &content, after: nil)
        #expect(content.canvas.first?.frame.size == CGSize(width: 300, height: 300))
    }

    @Test func anAspectNeverMakesABadFrame() throws {
        let thin = Self.fixedImage(CGRect(x: 20, y: 100, width: 0, height: 120), "16:9")
        let free = Self.laidOut(layout: nil, [thin])
        #expect(try Self.frame(of: thin.id, in: free).height == 0)

        let inColumn = Self.fixedImage(CGRect(x: 0, y: 0, width: 0, height: 120), "16:9")
        let column = Self.laidOut(layout: Self.column, [inColumn])
        #expect(try Self.frame(of: inColumn.id, in: column).height == 0)

        var turned = Self.fixedImage(CGRect(x: 20, y: 300, width: 200, height: 50), "square")
        turned.rotation = 30
        let turnedFrame = try Self.frame(of: turned.id, in: Self.laidOut(layout: nil, [turned]))
        #expect(turnedFrame.width == 200 && turnedFrame.height == 200)

        var text = LayerNode(kind: .text)
        text.content.text = "Words"
        (text.width, text.height) = NaturalSize.defaultSizing(for: .text)
        var shaped = text
        shaped.content.others[.aspect] = .text("16:9")
        let plain = try Self.frame(of: text.id, in: Self.laidOut(layout: Self.column, [text]))
        let held = try Self.frame(of: shaped.id, in: Self.laidOut(layout: Self.column, [shaped]))
        #expect(plain == held)

        for content in [free, column] {
            func frames(_ node: LayerNode) -> [CGRect] { [node.frame] + node.children.flatMap(frames) }
            #expect(content.screens.flatMap { frames($0.root) }.allSatisfy(Self.isFinite))
        }
    }

    @Test func anAspectCarriesToAnotherDevice() throws {
        var loose = Self.fixedImage(CGRect(x: 20, y: 100, width: 200, height: 113), "16:9")
        loose.sketch = LayerNode.SketchIntent(sketched: loose.frame, on: CGSize(width: 393, height: 852), margin: 20,
                                              confidence: 1, decidedBy: .rules)
        loose.sketch?.placement = .proportional
        var freeScreen = TreeScreen(name: "Free", origin: .zero, scale: 1, deviceID: nil)
        freeScreen.root.children = [loose]
        let shaped = Self.image("16:9")
        var columnScreen = TreeScreen(name: "Column", origin: CGPoint(x: 1000, y: 0), scale: 1, deviceID: nil)
        columnScreen.root.layout = Self.column
        columnScreen.root.children = [shaped]
        var content = TreeContent()
        content.screens = [freeScreen, columnScreen]
        TreeRules.apply(to: &content, after: nil)
        let store = DesignStore(content: content)

        store.setDevice(of: freeScreen.id, to: "ipad")
        store.setDevice(of: columnScreen.id, to: "ipad")

        let moved = try #require(store.node(loose.id)?.frame)
        #expect(moved.width > 200, "a proportional image widens with its screen")
        #expect(abs(moved.height - moved.width * 9 / 16) <= 1, "\(moved)")
        let laid = try #require(store.node(shaped.id)?.frame)
        #expect(laid.width == CGFloat(820 - 32 * 2))
        #expect(abs(laid.height - laid.width * 9 / 16) <= 1, "\(laid)")
    }
}
