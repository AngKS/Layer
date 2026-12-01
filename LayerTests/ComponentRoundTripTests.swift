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

    /// The picture tells a fill as `colour <name>`, or as a hex code for a colour without a name, and the outline reads
    /// it back as the same fill, for every kind that shows one and reads back by the name the picture gives it.
    @Test func aFillReadsBackFromItsPicture() throws {
        let kinds = ElementKind.allCases.filter {
            $0.spec.traits.contains(.fill) && $0.spec.belongsOnScreens && LookWords.kind(named: $0.layerName.lowercased()) == $0
        }
        #expect(kinds.contains(.button) && kinds.contains(.slider))
        for kind in kinds {
            // Its kind's own colour too, told as every fill is, which reads back as no colour of its own.
            for tint in [RGBColor(hex: 0x34C759), RGBColor(hex: 0x123456), nil] {
                var leaf = LayerNode(kind: kind)
                leaf.frame = CGRect(x: 20, y: 60, width: 200, height: 44)
                leaf.style.tint = tint
                let model = AppModel(document: LayerDocument())
                model.store.addFreeScreen([leaf], name: "Fill")
                let picture = CanvasPicture.capture(from: model, handles: VoiceHandles())
                let element = try #require(picture.screens.first?.elements.first)

                var line = element.kind
                if !element.text.isEmpty { line += ": \(element.text)" }
                line += " [\(element.look.joined(separator: ", "))]"
                #expect(element.look.contains { $0.hasPrefix("colour ") }, "\(line)")
                let read = try #require(Self.firstLeaf(in: Outline.parse(line, isComplete: true)), "\(line)")
                #expect(read.kind == kind, "\(line)")
                #expect(read.style.tint == tint, "\(line)")
            }
        }
    }

    /// `colour` and `color` before a colour's name or hex code set the fill wherever look words are read.
    @Test func colourBeforeAColourSetsTheFill() {
        #expect(LookWords.look(from: ["colour green"]).tint == ColourWords.named["green"])
        #expect(LookWords.look(from: ["Color #123456"]).tint == RGBColor(hex: 0x123456))
        #expect(LookWords.look(from: ["colour"]).tint == nil)
        #expect(LookWords.look(from: ["colour nonsense"]).tint == nil)
    }

    /// `json` with `content` removed from each component's Layer look, its `kind` kept.
    private static func withoutContent(_ lines: String) throws -> Data {
        func strip(_ value: Any) -> Any {
            if var object = value as? [String: Any] {
                if var layer = ((object["@metadata"] as? [String: Any])?["extensions"] as? [String: Any])?["layer"] as? [String: Any] {
                    layer["content"] = nil
                    object["@metadata"] = ["extensions": ["layer": layer]]
                }
                return object.mapValues(strip)
            }
            if let array = value as? [Any] { return array.map(strip) }
            return value
        }
        let messages = try lines.split(separator: "\n").map { try JSONSerialization.jsonObject(with: Data($0.utf8)) }
        return try JSONSerialization.data(withJSONObject: messages.map(strip))
    }

    @Test func everyNewKindComesBackThroughA2UI() throws {
        for leaf in ComponentShowcase.leaves() {
            let root = LayerNode.container(layout: .stack(LayerNode.Stack(axis: .vertical, spacing: 12, alignment: .start)),
                                           children: [leaf])
            let lines = A2UIExporter.jsonLines(for: root, surfaceID: "s")
            let imported = try #require(A2UIImporter.importJSON(Data(lines.utf8)).screens.first?.root)
            let whole = try #require(Self.firstLeaf(in: imported))
            #expect(whole.kind == leaf.kind, "\(leaf.kind)")
            for property in leaf.kind.spec.properties {
                #expect(whole.content.value(of: property) == leaf.content.value(of: property),
                        "\(leaf.kind): \(property.key.rawValue)")
            }

            let stripped = try Self.withoutContent(lines)
            let importedBare = try #require(A2UIImporter.importJSON(stripped).screens.first?.root)
            let mapped = try #require(Self.firstLeaf(in: importedBare))
            #expect(mapped.kind == leaf.kind, "\(leaf.kind) without content")
            let carried = Set(leaf.kind.spec.a2ui?.fields.compactMap { field -> PropertyKey? in
                if case .property(let key) = field.source { key } else { nil }
            } ?? [])
            for property in leaf.kind.spec.properties where carried.contains(property.key) {
                #expect(mapped.content.value(of: property) == leaf.content.value(of: property),
                        "\(leaf.kind) without content: \(property.key.rawValue)")
            }
        }
    }
}
