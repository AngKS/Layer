import A2UICore
import CoreGraphics
import Foundation
import OrderedJSON
import Testing
@testable import Layer

/// The stepper and the picker menu (plan 4, Task 7): their entries, their words, `LayerStepper`'s schema made from its
/// properties, both through A2UI, their Format panel controls, and Siri and voice adding them.
@Suite @MainActor struct StepperAndPickerMenuTests {
    private static func firstLeaf(in node: LayerNode) -> LayerNode? {
        if !node.isContainer { return node }
        for child in node.children {
            if let leaf = firstLeaf(in: child) { return leaf }
        }
        return nil
    }

    private static func read(_ line: String) -> LayerNode? {
        firstLeaf(in: Outline.parse(line, isComplete: true))
    }

    private static func showcase(_ kind: ElementKind) throws -> LayerNode {
        try #require(ComponentShowcase.leaves().first { $0.kind == kind })
    }

    private static func numbers(_ node: LayerNode) -> [Double?] {
        [PropertyKey.value, .minimum, .maximum, .step].map { key in
            if case .number(let amount)? = node.content.value(of: node.kind.spec.property(key)!) { amount } else { nil }
        }
    }

    /// `leaf` in a column, exported, as Foundation's JSON components.
    private static func exported(_ leaf: LayerNode) throws -> (lines: String, components: [[String: Any]]) {
        let root = LayerNode.container(layout: .stack(LayerNode.Stack(axis: .vertical, spacing: 12, alignment: .start)),
                                       children: [leaf])
        let lines = A2UIExporter.jsonLines(for: root, surfaceID: "s")
        let components = try lines.split(separator: "\n").flatMap { line -> [[String: Any]] in
            let message = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            return ((message["updateComponents"] as? [String: Any])?["components"] as? [[String: Any]]) ?? []
        }
        return (lines, components)
    }

    private static func imported(_ lines: String, trusting: Bool) throws -> LayerNode {
        let root = try #require(A2UIImporter.importJSON(Data(lines.utf8), tokens: .standard, trustsLayerLook: trusting)
            .screens.first?.root)
        return try #require(trusting ? firstLeaf(in: root) : root.children.first)
    }

    @Test func theyAreAsTheCatalogueSays() {
        let range = -PropertySpec.largestNumber...PropertySpec.largestNumber
        let stepper = ElementKind.stepper.spec
        #expect(stepper.name == "Stepper" && stepper.symbol == "plusminus" && stepper.promptName == "stepper")
        #expect(stepper.writtenNames == ["stepper", "quantity stepper"])
        if case .fixed(let size) = stepper.size { #expect(size == CGSize(width: 353, height: 32)) } else { Issue.record("not fixed") }
        #expect(stepper.minimumSize == CGSize(width: 160, height: 24))
        #expect(stepper.hasFixedHeight)
        #expect(stepper.traits == [.border])
        #expect(stepper.properties == [
            PropertySpec.text(placeholder: "Guests").described("The words before its value, such as Guests."),
            PropertySpec(key: .value, type: .number(range: range, step: 1), defaultValue: .number(2), placeholder: nil,
                         label: "Value", spokenName: "value", outline: .named("value"),
                         within: NumberBounds(lower: .minimum, upper: .maximum),
                         modelDescription: "Its number, between its minimum and maximum."),
            PropertySpec(key: .minimum, type: .number(range: range, step: 1), defaultValue: .number(0), placeholder: nil,
                         label: "Minimum", spokenName: "range", outline: .from(to: .maximum), modelDescription: "Its least value."),
            PropertySpec(key: .maximum, type: .number(range: range, step: 1), defaultValue: .number(10), placeholder: nil,
                         label: "Maximum", spokenName: "range", outline: .to, modelDescription: "Its greatest value."),
            PropertySpec(key: .step, type: .number(range: 0.001...PropertySpec.largestNumber, step: 1), defaultValue: .number(1),
                         placeholder: nil, label: "Step", spokenName: "step", outline: .named("step"),
                         modelDescription: "How far it moves at a time; none to move freely."),
        ])
        #expect(stepper.natural == .widthOffered(ideal: 353, height: 32))
        #expect(stepper.recipe == Recipe(
            root: .init(view: .stepper(label: .property(.text), value: .property(.value), minimum: .property(.minimum),
                                       maximum: .property(.maximum), step: .property(.step)),
                        modifiers: [
                            .init(.font(.usual(".body")), when: .any([.hasOwn(.fontSize), .hasOwn(.fontWeight)])),
                            .ownTextColour,
                            .frame,
                        ]),
            frame: .init(inferred: .sizeOrFill, positioned: .size)))
        #expect(stepper.a2ui?.component == "LayerStepper")
        #expect(stepper.a2ui?.fields.map(\.name) == ["label", "value", "min", "max", "step"])
        #expect(stepper.library == LibraryEntry(section: .controls, position: 80, variants: [
            LibraryVariant(id: "stepper", name: "Stepper", keywords: ["plus", "minus", "count", "quantity", "increment"]),
        ]))
        #expect(stepper.modelDescription == "A stepper: its words and a number raised or lowered by its step, within a range.")

        let menu = ElementKind.pickerMenu.spec
        #expect(menu.name == "Picker Menu" && menu.symbol == "chevron.up.chevron.down" && menu.promptName == "pickerMenu")
        #expect(menu.writtenNames == ["picker menu", "picker", "menu picker", "dropdown", "pop-up button"])
        if case .fixed(let size) = menu.size { #expect(size == CGSize(width: 353, height: 44)) } else { Issue.record("not fixed") }
        #expect(menu.minimumSize == CGSize(width: 120, height: 32))
        #expect(menu.traits == [.border, .fill])
        #expect(menu.properties == [
            PropertySpec.text(placeholder: "Sort by").described("The words before its choice, such as Sort by."),
            PropertySpec(key: .options, type: .texts(maximum: 12), defaultValue: .texts(["Newest", "Oldest", "Price"]),
                         placeholder: nil, label: "Options", spokenName: "options", outline: .named("options"),
                         modelDescription: "Its options' words, in the order the menu lists them."),
            PropertySpec(key: .selection, type: .index(into: .options), defaultValue: .number(0), placeholder: nil,
                         label: "Selected", spokenName: "selected option", outline: .selected,
                         modelDescription: "Which option is chosen, counted from 0."),
        ])
        #expect(menu.natural == .widthOffered(ideal: 353, height: 44))
        #expect(menu.recipe == Recipe(
            root: .init(view: .labeledContent(label: .property(.text), content: [
                .init(view: .picker(label: .property(.text), options: .property(.options), selection: .property(.selection),
                                    style: .menu), modifiers: [.init(.labelsHidden)]),
            ]), modifiers: [
                .init(.font(.usual(".body")), when: .any([.hasOwn(.fontSize), .hasOwn(.fontWeight)])),
                .ownTextColour,
                .tintIfNotItsKinds,
                .frame,
            ]),
            frame: .init(inferred: .sizeOrFill, positioned: .size)))
        #expect(menu.a2ui?.component == "ChoicePicker")
        #expect(menu.a2ui?.readsForeign == false)
        #expect(menu.library == LibraryEntry(section: .inputs, position: 20, variants: [
            LibraryVariant(id: "pickerMenu", name: "Picker Menu", keywords: ["dropdown", "menu", "select", "sort", "popup", "choose"]),
        ]))
        #expect(menu.modelDescription == "A menu picker: its words, and one of its options chosen.")

        for spec in [stepper, menu] {
            #expect(!spec.isAskedForOnScreens && spec.runsAcross && spec.fillsWrittenWidth)
            #expect(spec.exposure == [.screenPrompt, .hostedVoice, .onDeviceVoice, .siri])
        }
        #expect(ElementKind.segmentedControl.spec.modelDescription == "A segmented control: two to five segments, one chosen.")
        #expect(ElementKind.slider.spec.modelDescription
            == "A slider: a number set by dragging its knob between a minimum and a maximum.")
        #expect(ElementKind.title.spec.modelDescription == nil)
    }

    @Test func aStepperIsReadFromWords() throws {
        let read = try #require(Self.read("stepper: Nights [value 4, from 2 to 14, step 2]"))
        #expect(read.kind == .stepper)
        #expect(read.content.text == "Nights")
        #expect(Self.numbers(read) == [4, 2, 14, 2])
        #expect(LookWords.words(for: read) == ["value 4", "from 2 to 14", "step 2"])
    }

    /// A range that leaves the value's default outside it holds the value it is kept to, so every surface reads the
    /// same number: a new stepper "from 5 to 10" has value 5 to the canvas, the file, Get Design Layout and A2UI alike.
    @Test func aRangeKeepsTheDefaultValueWithinIt() throws {
        var stepper = LayerNode.standard(.stepper)
        LookWords.look(from: ["from 5 to 10"]).apply(to: &stepper)
        #expect(stepper.content[.value] == .number(5))
        #expect(Self.numbers(stepper) == [5, 5, 10, 1])

        var slider = LayerNode.standard(.slider)
        slider.set(.maximum, to: .number(0.25))
        #expect(slider.content[.value] == .number(0.25))

        // A range that holds the default leaves the value unheld.
        var wide = LayerNode.standard(.stepper)
        LookWords.look(from: ["from 1 to 20"]).apply(to: &wide)
        #expect(wide.content[.value] == nil)

        var content = TreeContent()
        content.screens = [TreeScreen(name: "Screen 1", origin: .zero, scale: 1, deviceID: nil,
                                      root: .container(children: [stepper]))]
        let json = DesignLayoutWriter.json(for: DesignSnapshot(id: "design", name: "Design", content: content, modified: nil))
        let root = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let entry = try #require(((root["screens"] as? [[String: Any]])?.first?["elements"] as? [[String: Any]])?.first)
        #expect(entry["value"] as? Double == 5)
    }

    @Test func aPickerMenuIsReadFromWords() throws {
        let read = try #require(Self.read("picker menu: Sort [options Price / Rating / Distance, selected rating]"))
        #expect(read.kind == .pickerMenu)
        #expect(read.content.text == "Sort")
        #expect(read.content[.options] == .texts(["Price", "Rating", "Distance"]))
        #expect(read.content[.selection] == .number(1))
        #expect(LookWords.words(for: read) == ["options Price / Rating / Distance", "selected Rating"])
    }

    @Test func layerStepperIsASchemaMadeFromItsProperties() throws {
        #expect(LayerCatalog.componentNames.contains("LayerStepper"))
        let validator = PayloadValidator(catalog: LayerCatalog.catalog, config: ValidationConfig(protocolVersion: .v10))
        func component(_ json: String) throws -> [String: OrderedJSON.JSONValue] {
            let value = try JSONDecoder().decode(OrderedJSON.JSONValue.self, from: Data(json.utf8))
            return Dictionary(uniqueKeysWithValues: try #require(value.objectValue).map { ($0.key, $0.value) })
        }
        let good = try component(#"{"id":"s","component":"LayerStepper","label":"Guests","value":2,"min":0,"max":10,"step":1}"#)
        #expect(throws: Never.self) { try validator.validateComponent(good) }
        let colour = try component(#"{"id":"s","component":"LayerStepper","label":"Guests","colour":"red"}"#)
        #expect(throws: (any Error).self) { try validator.validateComponent(colour) }
        let still = try component(#"{"id":"s","component":"LayerStepper","step":0}"#)
        #expect(throws: (any Error).self) { try validator.validateComponent(still) }

        let schema = LayerCatalog.schema(for: .stepper)
        #expect(schema["description"] as? String == ElementKind.stepper.spec.modelDescription)
        #expect(schema["required"] as? [String] == ["component"])
        let properties = try #require(schema["properties"] as? [String: [String: Any]])
        let spec = ElementKind.stepper.spec
        for field in try #require(spec.a2ui?.fields) {
            guard case .property(let key) = field.source else { continue }
            #expect(properties[field.name]?["description"] as? String == spec.property(key)?.modelDescription, "\(field.name)")
        }
    }

    @Test func aStepperGoesThroughA2UI() throws {
        let leaf = try Self.showcase(.stepper)
        let (lines, components) = try Self.exported(leaf)
        let stepper = try #require(components.first { $0["component"] as? String == "LayerStepper" })
        #expect(stepper["label"] as? String == "Nights")
        #expect(stepper["value"] as? Double == 4)
        #expect(stepper["min"] as? Double == 2)
        #expect(stepper["max"] as? Double == 14)
        #expect(stepper["step"] as? Double == 2)
        let read = try Self.imported(lines, trusting: false)
        #expect(read.kind == .stepper)
        #expect(read.content.text == "Nights")
        #expect(Self.numbers(read) == [4, 2, 14, 2])
    }

    @Test func aPickerMenuGoesThroughA2UI() throws {
        let leaf = try Self.showcase(.pickerMenu)
        let (lines, components) = try Self.exported(leaf)
        let picker = try #require(components.first { $0["component"] as? String == "ChoicePicker" })
        #expect(picker["label"] as? String == "Sort")
        #expect(picker["value"] as? [String] == ["1"])
        let trusted = try Self.imported(lines, trusting: true)
        #expect(trusted.kind == .pickerMenu)
        #expect(trusted.content == leaf.content)
        let foreign = try Self.imported(lines, trusting: false)
        #expect(foreign.isContainer)
        #expect(foreign.children.first?.content.text == "Sort")
        #expect(foreign.children.dropFirst().map { $0.children.map(\.kind) } == Array(repeating: [.radio, .text], count: 3))
        #expect(foreign.children.dropFirst().map { $0.children.first?.content.isOn } == [false, true, false])
    }

    @Test func theFormatPanelOffersTheirControls() {
        #expect(ElementKind.stepper.spec.properties.compactMap(\.formatControl) == [
            .number(label: "Value", step: 1, isOptional: false), .number(label: "Minimum", step: 1, isOptional: false),
            .number(label: "Maximum", step: 1, isOptional: false), .number(label: "Step", step: 1, isOptional: false),
        ])
        #expect(ElementKind.pickerMenu.spec.properties.compactMap(\.formatControl)
            == [.list(label: "Options", maximum: 12), .indexMenu(label: "Selected", into: .options)])
    }

    @Test func voiceAndSiriAddThem() throws {
        let (app, _) = VoiceFixture.undoableLogin()
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)
        _ = box.addElement(screen: nil, kind: "stepper", text: "Nights", look: nil, relation: nil, target: nil)
        _ = box.addElement(screen: nil, kind: "dropdown", text: "Sort", look: nil, relation: nil, target: nil)
        let leaves = app.store.tree.screens.flatMap(\.root.leaves)
        #expect(leaves.first { $0.kind == .stepper }?.content.text == "Nights")
        #expect(leaves.first { $0.kind == .pickerMenu }?.content.text == "Sort")
        #expect(box.failures.isEmpty, "\(box.failures)")

        let node = AddElementIntent.node(.pickerMenu, text: "Sort", symbol: nil, colour: nil, look: "options A / B, selected b",
                                         in: nil)
        #expect(node.kind == .pickerMenu)
        #expect(node.content.text == "Sort")
        #expect(node.content[.options] == .texts(["A", "B"]))
        #expect(node.content[.selection] == .number(1))
    }
}
