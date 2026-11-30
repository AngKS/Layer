import Foundation
import Testing
@testable import Layer

// The Format panel and Get Design Layout on properties (plan 1, Task 7): the panel's on/off, progress and button style
// controls come from the node's kind's properties, with today's labels, and set through `LayerNode.set(_:to:)`; Get
// Design Layout writes `on`, `progress`, `buttonStyle` and `shape` for a kind that has the property.

@Suite struct PropertyControlTests {
    @Test func theFormatPanelOffersTodaysControls() {
        let expected: [ElementKind: [PropertyControl]] = [
            .toggle: [.toggle(label: "On")],
            .checkbox: [.toggle(label: "Checked")],
            .radio: [.toggle(label: "Selected")],
            .shape: [.toggle(label: "Filled")],
            .progress: [.percentSlider(label: "Progress")],
            .button: [.segmented(label: "Button style", options: ["Filled", "Bordered", "Plain"])],
            .segmentedControl: [.list(label: "Segments", maximum: 5), .indexMenu(label: "Selected", into: .segments)],
            .slider: [.number(label: "Value", step: 0.1, isOptional: false), .number(label: "Minimum", step: 1, isOptional: false),
                      .number(label: "Maximum", step: 1, isOptional: false), .number(label: "Step", step: 0.1, isOptional: true)],
            .stepper: [.number(label: "Value", step: 1, isOptional: false), .number(label: "Minimum", step: 1, isOptional: false),
                       .number(label: "Maximum", step: 1, isOptional: false), .number(label: "Step", step: 1, isOptional: false)],
            .pickerMenu: [.list(label: "Options", maximum: 12), .indexMenu(label: "Selected", into: .options)],
            .listRow: [.symbolSearch(label: "Symbol", isOptional: true), .textField(label: "Detail"),
                       .segmented(label: "Accessory", options: ["Chevron", "None"])],
            .tabBar: [.items(label: "Tabs", maximum: 5), .indexMenu(label: "Selected", into: .items)],
            // Clause k: the Symbol kind's symbol is chosen with the Library's icon search.
            .symbol: [.symbolSearch(label: "Symbol", isOptional: false)],
            .image: [.segmented(label: "Aspect", options: ["None", "Square", "4:3", "16:9", "3:4"])],
        ]
        for kind in ElementKind.allCases {
            #expect(kind.spec.properties.compactMap(\.formatControl) == expected[kind] ?? [], "\(kind)")
        }
    }

    @Test func aProgressSetFromThePanelIsToTheNearestHundredth() {
        #expect(PropertyControl.panelFraction(0.456) == 0.46)
    }

    @Test func aSettingIsSetThroughItsProperty() {
        var checkbox = LayerNode.standard(.checkbox)
        let checkboxSet = checkbox.set(.isOn, to: .bool(false))
        #expect(checkboxSet)
        #expect(checkbox.content.isOn == false)

        var button = LayerNode.standard(.button)
        let buttonSet = button.set(.buttonLook, to: .text("bordered"))
        #expect(buttonSet)
        #expect(button.content.buttonLook == .bordered)

        let text = LayerNode.standard(.text)
        var changed = text
        let textSet = changed.set(.isOn, to: .bool(false))
        #expect(textSet == false)
        #expect(changed == text)
    }

    @Test @MainActor func getDesignLayoutAsksTheCatalogue() throws {
        let shape = try Self.layoutEntry(.shape)
        #expect(shape["on"] as? Bool == true)
        #expect(shape["shape"] as? String == "rectangle")

        let button = try Self.layoutEntry(.button)
        #expect(button["buttonStyle"] as? String == "filled")

        let progress = try Self.layoutEntry(.progress)
        #expect(progress["progress"] as? Double == 0.5)

        let text = try Self.layoutEntry(.text)
        for key in ["on", "progress", "buttonStyle", "shape"] {
            #expect(text[key] == nil, "a text has no \(key)")
        }
    }

    /// `kind`'s standard node, alone on a screen, as Get Design Layout writes it.
    @MainActor private static func layoutEntry(_ kind: ElementKind) throws -> [String: Any] {
        var content = TreeContent()
        content.screens = [TreeScreen(name: "Screen 1", origin: .zero, scale: 1, deviceID: nil,
                                      root: .container(children: [.standard(kind)]))]
        let json = DesignLayoutWriter.json(for: DesignSnapshot(id: "design", name: "Design", content: content, modified: nil))
        let root = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let screens = try #require(root["screens"] as? [[String: Any]])
        return try #require((screens.first?["elements"] as? [[String: Any]])?.first)
    }
}
