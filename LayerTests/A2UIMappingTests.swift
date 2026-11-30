import BasicCatalog
import Foundation
import Testing
@testable import Layer

// The A2UI mapping (plan 1, Task 8): each kind's A2UI component and fields come from its catalogue entry. The exporter
// writes every leaf from it, the importer reads Layer's own components by it alone, and Layer's look carries a node's
// properties as the file does.

@Suite struct A2UIMappingTests {
    // MARK: The mapping

    @Test func everyLeafKindIsMappedInLayersCatalogue() {
        let basic = Set(BasicCatalog.makeCatalog(version: .v10).components.keys)
        for kind in ElementKind.allCases {
            guard let mapping = kind.spec.a2ui else {
                // The segmented control is mapped from plan 4's Task 5.
                #expect([.drawing, .group, .card, .segmentedControl].contains(kind), "\(kind) has no mapping")
                continue
            }
            #expect(![.drawing, .group, .card].contains(kind), "\(kind) is mapped")
            if mapping.component.hasPrefix("Layer") {
                #expect(LayerCatalog.componentNames.contains(mapping.component), "\(kind): \(mapping.component)")
            } else {
                #expect(basic.contains(mapping.component), "\(kind): \(mapping.component)")
            }
            for field in mapping.fields {
                if case .property(let key) = field.source {
                    #expect(kind.spec.property(key) != nil, "\(kind) maps \(key.rawValue), which it doesn't have")
                }
            }
        }
    }

    @Test func theButtonsActionIsTheImportersOwn() throws {
        let action = try #require(ElementKind.button.spec.a2ui?.fields.first { $0.name == "action" })
        guard case .fixed(let value) = action.source else {
            Issue.record("the button's action isn't fixed")
            return
        }
        #expect(value == .object(["event": .object(["name": .string(A2UIImporter.layerActionName)])]))
    }

    // MARK: Export and import

    @Test func everyMappedPropertyComesBackFromItsComponent() throws {
        // The export with Layer's look kept but for each node's content, so what comes back is what the mapping carries.
        let lines = A2UIExporter.jsonLines(for: PropertyShowcase.root(), surfaceID: "showcase")
        var messages: [Any] = []
        for line in lines.split(separator: "\n") {
            var message = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            if var update = message["updateComponents"] as? [String: Any],
               let components = update["components"] as? [[String: Any]] {
                update["components"] = components.map(Self.withoutContent)
                message["updateComponents"] = update
            }
            messages.append(message)
        }
        let result = A2UIImporter.importJSON(try JSONSerialization.data(withJSONObject: messages))
        let root = try #require(result.screens.first?.root)

        for leaf in PropertyShowcase.leaves() {
            let imported = try #require(root.children.first { $0.source?.key == Self.componentID(of: leaf) }, "\(leaf.kind)")
            #expect(imported.kind == leaf.kind)
            for field in leaf.kind.spec.a2ui?.fields ?? [] {
                guard case .property(let key) = field.source else { continue }
                #expect(imported.content[key] == leaf.content[key], "\(leaf.kind): \(key.rawValue)")
            }
        }
        let body = try #require(root.children.first { $0.kind == .body })
        #expect(body.content.text == "Two lines\nof words")
    }

    @Test func layersOwnComponentsAreReadByTheirMappingAlone() throws {
        let result = A2UIImporter.importJSON(Self.surface("""
            {"id":"root","component":"Column","children":["toggle","radio","progress","symbol","shape"]},
            {"id":"toggle","component":"LayerToggle","label":"Wi-Fi","value":false},
            {"id":"radio","component":"LayerRadio","value":true},
            {"id":"progress","component":"LayerProgress","value":0.25},
            {"id":"symbol","component":"LayerSymbol","name":"bolt"},
            {"id":"shape","component":"LayerShape","shape":"star","filled":false}
            """), tokens: .standard, trustsLayerLook: false)
        let root = try #require(result.screens.first?.root)

        let toggle = try Self.node("toggle", in: root)
        #expect(toggle.kind == .toggle)
        #expect(toggle.name == "Wi-Fi")
        #expect(toggle.content.isOn == false)
        let radio = try Self.node("radio", in: root)
        #expect(radio.kind == .radio)
        #expect(radio.content.isOn == true)
        let progress = try Self.node("progress", in: root)
        #expect(progress.kind == .progress)
        #expect(progress.content.value == 0.25)
        let symbol = try Self.node("symbol", in: root)
        #expect(symbol.kind == .symbol)
        #expect(symbol.content.symbol == "bolt")
        let shape = try Self.node("shape", in: root)
        #expect(shape.kind == .shape)
        #expect(shape.content.shape == .star)
        #expect(shape.content.isOn == false)
    }

    @Test func aLayerComponentWithMissingOrWrongFieldsReadsAsBefore() throws {
        let result = A2UIImporter.importJSON(Self.surface("""
            {"id":"root","component":"Column","children":["blob","toggle","lots","hero","noName","unshaped","button"]},
            {"id":"blob","component":"LayerShape","shape":"blob"},
            {"id":"toggle","component":"LayerToggle","label":"A"},
            {"id":"lots","component":"LayerProgress","value":"lots"},
            {"id":"hero","component":"Image","url":"","variant":"hero"},
            {"id":"noName","component":"LayerSymbol"},
            {"id":"unshaped","component":"LayerShape","filled":false},
            {"id":"button","component":"Button","child":"button_label","action":{"event":{"name":"\(A2UIImporter.layerActionName)"}}},
            {"id":"button_label","component":"Text","text":"Go"}
            """), tokens: .standard, trustsLayerLook: false)
        let root = try #require(result.screens.first?.root)

        let blob = try Self.node("blob", in: root)
        #expect(blob.kind == .shape)
        #expect(blob.content.shape == nil)
        let toggle = try Self.node("toggle", in: root)
        #expect(toggle.kind == .toggle)
        #expect(toggle.content.isOn == true)
        let lots = try Self.node("lots", in: root)
        #expect(lots.kind == .progress)
        #expect(lots.content.value == nil)
        let hero = try Self.node("hero", in: root)
        #expect(hero.kind == .image)
        let noName = try Self.node("noName", in: root)
        #expect(noName.kind == .symbol)
        #expect(noName.content.symbol == nil)
        let unshaped = try Self.node("unshaped", in: root)
        #expect(unshaped.kind == .shape)
        #expect(unshaped.content.shape == nil)
        #expect(unshaped.content.isOn == false)
        let button = try Self.node("button", in: root)
        #expect(button.kind == .button)
        #expect(button.content.buttonLook == .bordered)

        for id in ["blob", "toggle", "lots", "hero"] {
            #expect(result.diagnostics.contains { $0.reason == .invalidComponent && $0.componentID == id }, "\(id)")
        }
    }

    // MARK: Layer's look

    @Test func layersLookHoldsWhatTheFileHolds() throws {
        for leaf in PropertyShowcase.leaves() {
            let file = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(leaf)) as? [String: Any])
            let held = file.filter { Catalogue.propertyTypes[PropertyKey(rawValue: $0.key)] != nil }
            #expect(NSDictionary(dictionary: leaf.content.propertiesObject).isEqual(to: held), "\(leaf.kind)")
        }
    }

    // MARK: Helpers

    /// createSurface naming Layer's catalogue, then one updateComponents holding `components`.
    private static func surface(_ components: String) -> Data {
        Data("""
            [{"version":"1.0","createSurface":{"surfaceId":"s","catalogId":"\(LayerCatalog.id)"}},
             {"version":"1.0","updateComponents":{"surfaceId":"s","components":[\(components)]}}]
            """.utf8)
    }

    /// The node made from component `id`, anywhere under `root`.
    private static func node(_ id: String, in root: LayerNode) throws -> LayerNode {
        func find(_ node: LayerNode) -> LayerNode? {
            node.source?.key == id ? node : node.children.lazy.compactMap(find).first
        }
        return try #require(find(root), "no node for \(id)")
    }

    /// The id the exporter gives `node`'s component: "n_" and its UUID in lower-case hex.
    private static func componentID(of node: LayerNode) -> String {
        "n_" + node.id.uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    /// `component` without `@metadata.extensions.layer.content`.
    private static func withoutContent(_ component: [String: Any]) -> [String: Any] {
        guard var metadata = component["@metadata"] as? [String: Any],
              var extensions = metadata["extensions"] as? [String: Any],
              var layer = extensions["layer"] as? [String: Any] else { return component }
        layer["content"] = nil
        extensions["layer"] = layer
        metadata["extensions"] = extensions
        var component = component
        component["@metadata"] = metadata
        return component
    }
}
