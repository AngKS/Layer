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

    /// The stepper beside a number never takes it down past the least its rule keeps it to, where the rule would land it
    /// on that least (a step of 1 down to 0.001): an optional number left empty stays empty going down, and goes to none
    /// below its least, as typing 0 does; another stays where it is. Going up from none starts at one step.
    @Test func theStepperBesideANumberStopsAtItsLeast() throws {
        func stepper(_ kind: ElementKind, _ key: PropertyKey) throws -> (spec: PropertySpec, lowest: Double, step: Double) {
            let spec = try #require(kind.spec.property(key))
            guard case .number(let range, let step) = spec.type else { throw CancellationError() }
            return (spec, range.lowerBound, step ?? 1)
        }
        func stepped(_ number: Double?, _ step: Double, _ control: (spec: PropertySpec, lowest: Double, step: Double)) -> Double? {
            PropertyControl.stepped(number, by: step, isOptional: control.spec.defaultValue == nil, lowest: control.lowest)
        }
        // A slider's step: optional.
        let sliderStep = try stepper(.slider, .step)
        #expect(stepped(nil, -sliderStep.step, sliderStep) == nil)
        #expect(stepped(nil, sliderStep.step, sliderStep) == sliderStep.step)
        #expect(stepped(sliderStep.step, -sliderStep.step, sliderStep) == nil)
        #expect(stepped(0.5, -0.25, sliderStep) == 0.25)
        // A stepper's step: never none.
        let stepperStep = try stepper(.stepper, .step)
        #expect(stepped(1, -stepperStep.step, stepperStep) == 1)
        #expect(stepped(2, -stepperStep.step, stepperStep) == 1)
        #expect(stepped(1, stepperStep.step, stepperStep) == 2)
        var node = LayerNode.standard(.stepper)
        _ = node.set(.step, to: stepped(1, -stepperStep.step, stepperStep).map(PropertyValue.number))
        #expect(node.content.value(of: stepperStep.spec) == .number(1))
        // A value with no least worth the name goes down as before.
        let value = try stepper(.stepper, .value)
        #expect(stepped(0, -value.step, value) == -1)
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
