import CoreGraphics
import Foundation
import Testing
@testable import Layer

/// Plan 4's kinds go out and come back: what the canvas picture tells of each, the outline reads back as the same leaf.
@Suite @MainActor struct ComponentRoundTripTests {
    /// The first leaf in `node`, depth first.
    private static func firstLeaf(in node: LayerNode) -> LayerNode? {
        if !node.isContainer { return node }
        for child in node.children {
            if let leaf = firstLeaf(in: child) { return leaf }
        }
        return nil
    }

    @Test func everyNewKindReadsBackFromItsPicture() throws {
        let leaves = ComponentShowcase.leaves()
        #expect(!leaves.isEmpty)
        for leaf in leaves {
            let model = AppModel(document: LayerDocument())
            model.store.addFreeScreen([leaf], name: "Showcase")
            let picture = CanvasPicture.capture(from: model, handles: VoiceHandles())
            let element = try #require(picture.screens.first?.elements.first)

            var line = "row: \(element.kind)"
            if !element.text.isEmpty { line += ": \(element.text)" }
            if !element.look.isEmpty { line += " [\(element.look.joined(separator: ", "))]" }
            let read = try #require(Self.firstLeaf(in: Outline.parse(line, isComplete: true)), "\(line)")
            #expect(read.kind == leaf.kind, "\(line)")
            for property in leaf.kind.spec.properties where property.outline != .notWritten {
                #expect(read.content.value(of: property) == leaf.content.value(of: property),
                        "\(line): \(property.key.rawValue)")
            }
        }
    }
}
