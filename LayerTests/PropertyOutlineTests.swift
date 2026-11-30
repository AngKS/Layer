import CoreGraphics
import Foundation
import Testing
@testable import Layer

// The outline and the canvas picture on properties (plan 1, Task 6): an outline line's words fill the kind's words
// property, the picture tells each node's words and property looks from the same tables, and what the picture writes the
// outline reads back.

@Suite @MainActor struct PropertyOutlineTests {
    /// The picture of `leaves` on a screen, and of `loose` on the canvas, as the property goldens capture it.
    private static func picture(of leaves: [LayerNode], loose: [LayerNode] = []) -> CanvasPicture {
        let model = AppModel(document: LayerDocument())
        model.store.addFreeScreen(leaves, name: "Showcase")
        for node in loose { model.store.addCanvasNode(node) }
        return CanvasPicture.capture(from: model, handles: VoiceHandles())
    }

    /// The first leaf in `node`, depth first.
    private static func firstLeaf(in node: LayerNode) -> LayerNode? {
        if !node.isContainer { return node }
        for child in node.children {
            if let leaf = firstLeaf(in: child) { return leaf }
        }
        return nil
    }

    /// The leaf an outline line reads as.
    private static func read(_ line: String) -> LayerNode? {
        firstLeaf(in: Outline.parse(line, isComplete: true))
    }

    @Test func whatThePictureWritesTheOutlineReadsBack() throws {
        var leaves = PropertyShowcase.leaves()
        let note = leaves.remove(at: 8)
        let picture = Self.picture(of: leaves, loose: [note])
        let screen = try #require(picture.screens.first)
        try #require(screen.elements.count == leaves.count)
        let pairs = zip(leaves, screen.elements).map { ($0, $1) } + [(note, try #require(picture.loose.first))]

        var checked = 0
        for (leaf, element) in pairs where !leaf.kind.spec.writtenNames.isEmpty {
            let text = element.text.replacingOccurrences(of: "\n", with: " ")
            var line = "row: \(element.kind)"
            if !text.isEmpty { line += ": \(text)" }
            if !element.look.isEmpty { line += " [\(element.look.joined(separator: ", "))]" }

            let read = try #require(Self.read(line), "\(line)")
            #expect(read.kind == leaf.kind, "\(line)")
            for property in leaf.kind.spec.properties where property.outline != .notWritten {
                var expected = leaf.content[property.key]
                if leaf.kind == .body, property.key == .text { expected = .text("Two lines of words") }
                #expect(read.content[property.key] == expected, "\(line): \(property.key.rawValue)")
            }
            if leaf.kind == .toggle { #expect(read.content.text == "Wi-Fi", "\(line)") }
            checked += 1
        }
        #expect(checked == 15)
    }

    @Test func anOutlineLinesWordsFillTheKindsWordsProperty() throws {
        let bolt = try #require(Self.read("symbol: bolt"))
        #expect(bolt.content.symbol == "bolt" && bolt.content.text == "")
        let star = try #require(Self.read("symbol"))
        #expect(star.content.symbol == "star")
        let button = try #require(Self.read("button"))
        #expect(button.content.text == "Continue")
        let image = try #require(Self.read("image: Skyline"))
        #expect(image.content.text == "Skyline")
    }

    @Test func aValueThatIsntANumberIsToldAsNoProgress() throws {
        for (value, told) in [(Double.nan, "0%"), (5, "100%"), (1e300, "100%"), (-.infinity, "0%")] {
            let bar = LayerNode.leaf(.progress, frame: CGRect(x: 20, y: 60, width: 200, height: 6), value: value)
            let element = try #require(Self.picture(of: [bar]).screens.first?.elements.first)
            #expect(element.look.contains(told), "\(value): \(element.look)")
            #expect(!element.look.contains { $0.hasSuffix("%") && $0 != told }, "\(value): \(element.look)")
        }
    }

    @Test func thePictureTellsAFillWhereTheKindShowsOne() throws {
        let leaves = PropertyShowcase.leaves()
        let shape = leaves[14], avatar = leaves[10]
        #expect(shape.kind == .shape && avatar.kind == .avatar)
        let elements = try #require(Self.picture(of: [avatar, shape]).screens.first?.elements)
        try #require(elements.count == 2)
        #expect(!elements[0].look.contains { $0.hasPrefix("colour") }, "\(elements[0].look)")
        #expect(elements[1].look.contains("colour green"), "\(elements[1].look)")
        #expect(elements[1].look.contains("off"), "\(elements[1].look)")
    }
}
