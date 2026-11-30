import CoreGraphics
import Foundation
import Testing
@testable import Layer

// Text aligned by its container (plan 3, Task 10; spec §8): text in a row, column, grid or overlay takes its
// container's alignment when it is generated, imported or added, so a profile's bio sits on the leading edge like its
// title. Sketched text and alignments set by hand keep theirs.

@MainActor
@Suite struct TextAlignmentTests {
    private static let basic = "https://a2ui.org/specification/v1_0/catalogs/basic/catalog.json"

    private static func container(_ layout: LayerNode.Layout?) -> LayerNode {
        var node = LayerNode(kind: .group)
        node.layout = layout
        return node
    }

    private static func column(_ alignment: LayerNode.CrossAlignment) -> LayerNode {
        container(.stack(LayerNode.Stack(axis: .vertical, spacing: 12, alignment: alignment)))
    }

    private static func generated(_ kind: ElementKind, _ words: String) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.content.text = words
        (node.width, node.height) = NaturalSize.defaultSizing(for: kind)
        return node
    }

    // MARK: - The rule

    @Test func aContainerGivesItsTextAnAlignment() {
        let columns: [(LayerNode.CrossAlignment, TextAlignmentChoice)] = [
            (.start, .leading), (.fill, .leading), (.center, .center), (.end, .trailing),
        ]
        for (alignment, expected) in columns {
            #expect(Self.column(alignment).textAlignmentForChildren == expected, "\(alignment)")
        }
        for alignment in [LayerNode.CrossAlignment.start, .center, .end, .fill] {
            let row = Self.container(.stack(LayerNode.Stack(axis: .horizontal, spacing: 8, alignment: alignment)))
            #expect(row.textAlignmentForChildren == .leading, "a row aligned \(alignment)")
        }
        let edges: [(LayerNode.Edge3, TextAlignmentChoice)] = [(.start, .leading), (.center, .center), (.end, .trailing)]
        for (edge, expected) in edges {
            let alignment = LayerNode.Alignment(horizontal: edge, vertical: .start)
            #expect(Self.container(.grid(LayerNode.Grid(columns: 2, alignment: alignment))).textAlignmentForChildren == expected)
            #expect(Self.container(.overlay(alignment)).textAlignmentForChildren == expected)
        }
        #expect(Self.container(.free).textAlignmentForChildren == nil)
        #expect(Self.container(nil).textAlignmentForChildren == nil)
        #expect(LayerNode(kind: .text).textAlignmentForChildren == nil)
    }

    @Test func onlyTextFollowsItsContainer() {
        #expect(ElementKind.allCases.filter(\.spec.alignsWithItsContainer) == [.title, .body, .text])
    }

    @Test func anAlignmentOfItsOwnIsKept() {
        var centred = Self.column(.center)
        var body = Self.generated(.body, "Words")
        body.style.textAlignment = .trailing
        centred.children = [body, Self.generated(.text, "More")]
        centred.alignTextWithContainers()
        #expect(centred.children[0].style.textAlignment == .trailing)
        #expect(centred.children[1].style.textAlignment == .center)

        var free = Self.container(.free)
        free.children = [Self.generated(.text, "Sketched")]
        free.alignTextWithContainers()
        #expect(free.children[0].style.textAlignment == nil, "a free container's text is left as it is")
    }

    // MARK: - Generated, imported and added

    @Test func anOutlinesTextIsAlignedByItsContainer() throws {
        let root = Outline.parse("title: Hi\nbody: Words\nbutton: Go", isComplete: true)
        let leaves = root.leaves
        #expect(leaves.first { $0.kind == .title }?.style.textAlignment == .leading)
        #expect(leaves.first { $0.kind == .body }?.style.textAlignment == .leading)
        #expect(leaves.first { $0.kind == .button }?.style.textAlignment == nil)

        let centred = Outline.parse("body: Words [centre]", isComplete: true)
        #expect(centred.leaves.first?.style.textAlignment == .center)

        for outline in ["card:\n  text: Inside", "grid 2:\n  text: One\n  text: Two", "row: text: Wi-Fi | toggle"] {
            let text = try #require(Outline.parse(outline, isComplete: true).leaves.first { $0.kind == .text }, "\(outline)")
            #expect(text.style.textAlignment == .leading, "\(outline)")
        }
    }

    @Test func anImportedTextIsAlignedByItsContainer() throws {
        let foreign = Data("""
            {"version":"1.0","createSurface":{"surfaceId":"s","catalogId":"\(Self.basic)"}}
            {"version":"1.0","updateComponents":{"surfaceId":"s","components":[{"id":"root","component":"Column","children":["t"]},{"id":"t","component":"Text","text":"Hello"}]}}
            """.utf8)
        let imported = try #require(A2UIImporter.importJSON(foreign).screens.first?.root)
        let text = try #require(imported.leaves.first)
        #expect(text.style.textAlignment == .leading)

        var root = Self.column(.start)
        root.children = [Self.generated(.body, "Kept as it was")]
        let ours = try #require(A2UIImporter.importJSON(Data(A2UIExporter.jsonLines(for: root, surfaceID: "s").utf8)).screens.first?.root)
        let body = try #require(ours.leaves.first { $0.kind == .body })
        #expect(body.style.textAlignment == nil, "Layer's own look keeps its alignment, none included")
    }

    @Test func anAddedTextIsAlignedByItsContainer() {
        #expect(LayerNode.standard(.body, in: Self.column(.center)).style.textAlignment == .center)
        #expect(LayerNode.standard(.text, in: Self.column(.start)).style.textAlignment == .leading)
        #expect(LayerNode.standard(.button, in: Self.column(.center)).style.textAlignment == nil)
        #expect(LayerNode.standard(.body, in: Self.container(.free)).style.textAlignment == nil)
    }

    // MARK: - The user's screenshot (Verification 2)

    @Test func theScreenshotIsFixed() throws {
        let model = AppModel(document: LayerDocument())
        model.phoneLine = PhoneLine()
        let root = Outline.parse("avatar\ntitle: Emma Carter\nbody: UX designer in San Francisco.\nbutton: Follow", isComplete: true)
        let screen = TreeScreen(name: "Profile", origin: .zero, scale: 1, deviceID: nil, root: root)
        let id = try #require(model.store.addLaidOutScreens([screen]).first)
        let laid = try #require(model.store.tree.screens.first { $0.id == id }?.root)
        guard case .stack(let stack) = laid.resolvedLayout else {
            Issue.record("the profile's root should be a column")
            return
        }
        #expect(stack.axis == .vertical && stack.alignment == .start)

        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: model, handles: handles)
        let box = VoiceToolbox(model: model, handles: handles)
        let handle = handles.handle(forScreen: id)
        _ = box.addElement(screen: handle, kind: "image", text: nil, look: nil, relation: nil, target: nil)
        _ = box.addElement(screen: handle, kind: "body", text: "Photos from my trips", look: nil, relation: nil, target: nil)

        let now = try #require(model.store.tree.screens.first { $0.id == id }?.root)
        let image = try #require(now.leaves.last { $0.kind == .image })
        #expect(image.frame.width == 353)
        let trips = try #require(now.leaves.first { $0.content.text == "Photos from my trips" })
        #expect(trips.style.textAlignment == .leading)
        let bio = try #require(now.leaves.first { $0.content.text == "UX designer in San Francisco." })
        #expect(bio.style.textAlignment == .leading)
    }
}
