import CoreGraphics
import Foundation
import Testing
@testable import Layer

/// The slider (plan 4, Task 6), with numbers on every surface: value, from-to and step words, numbers kept between bounds
/// that stay in order, the Format panel's number controls, the Basic Slider both ways and Get Design Layout.
@Suite @MainActor struct SliderTests {
    /// The first leaf below `node`, depth first.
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

    private static func numbers(_ node: LayerNode) -> [Double?] {
        [PropertyKey.value, .minimum, .maximum, .step].map { key in
            if case .number(let amount)? = node.content.value(of: node.kind.spec.property(key)!) { amount } else { nil }
        }
    }

    private static var showcase: LayerNode {
        get throws { try #require(ComponentShowcase.leaves().first { $0.kind == .slider }) }
    }

    private static func surface(_ components: String, dataModel: String? = nil) -> Data {
        let model = dataModel.map { #","dataModel":\#($0)"# } ?? ""
        return Data("""
            [{"version":"1.0","createSurface":{"surfaceId":"s","catalogId":"\(LayerCatalog.id)"\(model)}},
             {"version":"1.0","updateComponents":{"surfaceId":"s","components":[
                {"id":"root","component":"Column","children":["slide"]},\(components)]}}]
            """.utf8)
    }

    @Test func theSliderIsAsTheCatalogueSays() {
        let spec = ElementKind.slider.spec
        #expect(spec.name == "Slider")
        #expect(spec.symbol == "slider.horizontal.below.rectangle")
        #expect(spec.promptName == "slider")
        #expect(spec.writtenNames == ["slider", "range slider"])
        if case .fixed(let size) = spec.size { #expect(size == CGSize(width: 353, height: 28)) } else { Issue.record("not fixed") }
        #expect(spec.minimumSize == CGSize(width: 64, height: 20))
        #expect(spec.hasFixedHeight)
        #expect(spec.runsAcross && spec.fillsWrittenWidth && !spec.isAskedForOnScreens)
        #expect(spec.sketchHint == nil)
        #expect(spec.traits == [.fill])
        #expect(spec.tint == Theme.accent)
        let bounds = NumberBounds(lower: .minimum, upper: .maximum)
        #expect(spec.properties == [
            PropertySpec(key: .value, type: .number(range: -PropertySpec.largestNumber...PropertySpec.largestNumber, step: 0.1),
                         defaultValue: .number(0.5), placeholder: nil, label: "Value", spokenName: "value",
                         outline: .named("value"), within: bounds,
                         modelDescription: "Where its knob is, between its minimum and maximum."),
            PropertySpec(key: .minimum, type: .number(range: -PropertySpec.largestNumber...PropertySpec.largestNumber, step: 1),
                         defaultValue: .number(0), placeholder: nil, label: "Minimum", spokenName: "range",
                         outline: .from(to: .maximum), modelDescription: "Its least value."),
            PropertySpec(key: .maximum, type: .number(range: -PropertySpec.largestNumber...PropertySpec.largestNumber, step: 1),
                         defaultValue: .number(1), placeholder: nil, label: "Maximum", spokenName: "range",
                         outline: .to, modelDescription: "Its greatest value."),
            PropertySpec(key: .step, type: .number(range: 0.001...PropertySpec.largestNumber, step: 0.1),
                         defaultValue: nil, placeholder: nil, label: "Step", spokenName: "step",
                         outline: .named("step"), modelDescription: "How far it moves at a time; none to move freely."),
        ])
        #expect(spec.natural == .widthOffered(ideal: 353, height: 28))
        #expect(spec.recipe == Recipe(
            root: .init(view: .slider(value: .property(.value), minimum: .property(.minimum),
                                      maximum: .property(.maximum), step: .property(.step)),
                        modifiers: [.tintIfNotItsKinds, .frame]),
            frame: .init(inferred: .sizeOrFill, positioned: .size)))
        #expect(spec.library == LibraryEntry(section: .controls, position: 70, variants: [
            LibraryVariant(id: "slider", name: "Slider", keywords: ["range", "volume", "brightness", "level"]),
        ]))
        #expect(spec.exposure == [.screenPrompt, .hostedVoice, .onDeviceVoice, .siri])
        let mapping = spec.a2ui
        #expect(mapping?.component == "Slider")
        #expect(mapping?.fields.map(\.name) == ["label", "min", "max", "value", "steps"])
        for name in spec.writtenNames {
            #expect(LookWords.kind(named: name) == .slider, Comment(rawValue: name))
        }
    }

    @Test func numberWordsSetASlider() throws {
        #expect(Self.numbers(try #require(Self.read("slider [value 30, from 0 to 100, step 5]"))) == [30, 0, 100, 5])
        #expect(Self.numbers(try #require(Self.read("slider [value 150, from 0 to 100]"))) == [100, 0, 100, nil])
        #expect(Self.numbers(try #require(Self.read("slider [from 10 to 0]"))) == [0.5, 0, 10, nil])
        #expect(Self.numbers(try #require(Self.read("slider [value 30]"))) == [1, 0, 1, nil])
        let lots = try #require(Self.read("slider [value lots]"))
        #expect(lots.content.others.isEmpty && lots.content.value == nil)
    }

    @Test func aPatternLeavesAKindWithoutItsFormAlone() {
        var slider = LayerNode.standard(.slider)
        LookWords.look(from: ["40%"]).apply(to: &slider)
        #expect(slider.content.value == nil)
        #expect(slider.content.value(of: ElementKind.slider.spec.property(.value)!) == .number(0.5))
        var progress = LayerNode.standard(.progress)
        LookWords.look(from: ["value 3"]).apply(to: &progress)
        #expect(progress.content.value == nil)
        #expect(progress.content.value(of: PropertySpec.progress) == .number(0.5))
    }

    @Test func aSlidersWordsAreWrittenWhenNotTheDefault() throws {
        #expect(LookWords.words(for: LayerNode.standard(.slider)) == [])
        #expect(LookWords.words(for: try Self.showcase) == ["value 30", "from 0 to 100", "step 5"])
    }

    @Test func theValidatorKeepsASlidersNumbers() throws {
        var slider = LayerNode.standard(.slider)
        slider.content.value = .nan
        slider.content.others[.minimum] = .number(10)
        slider.content.others[.maximum] = .number(0)
        slider.content.others[.step] = .number(-1)
        var column = LayerNode.container(layout: .stack(LayerNode.Stack(axis: .vertical, spacing: 12, alignment: .start)),
                                         children: [slider])
        let issues = TreeValidator.check(column, on: nil)
        #expect(issues.contains { $0.node == slider.id && $0.kind == .badGeometry })
        _ = TreeValidator.fixGenerated(&column)
        let fixed = try #require(column.children.first)
        #expect(Self.numbers(fixed) == [0.5, 0, 10, 0.001])
        #expect(TreeValidator.fixGenerated(&column).isEmpty)
    }

    @Test func theFormatPanelOffersNumbers() {
        #expect(ElementKind.slider.spec.properties.compactMap(\.formatControl) == [
            .number(label: "Value", step: 0.1, isOptional: false),
            .number(label: "Minimum", step: 1, isOptional: false),
            .number(label: "Maximum", step: 1, isOptional: false),
            .number(label: "Step", step: 0.1, isOptional: true),
        ])
    }

    @Test func aSliderGoesThroughA2UI() throws {
        let leaf = try Self.showcase
        let root = LayerNode.container(layout: .stack(LayerNode.Stack(axis: .vertical, spacing: 12, alignment: .start)),
                                       children: [leaf])
        let lines = A2UIExporter.jsonLines(for: root, surfaceID: "s")
        let components = try lines.split(separator: "\n").flatMap { line -> [[String: Any]] in
            let message = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            return ((message["updateComponents"] as? [String: Any])?["components"] as? [[String: Any]]) ?? []
        }
        let slider = try #require(components.first { $0["component"] as? String == "Slider" })
        #expect(Set(slider.keys) == ["id", "component", "label", "min", "max", "value", "steps", "@metadata"])
        #expect(slider["label"] as? String == "Volume")
        #expect(slider["min"] as? Double == 0)
        #expect(slider["max"] as? Double == 100)
        #expect(slider["value"] as? Double == 30)
        #expect(slider["steps"] as? Int == 20)

        let foreign = try #require(A2UIImporter.importJSON(Data(lines.utf8), tokens: .standard, trustsLayerLook: false)
            .screens.first?.root)
        let read = try #require(Self.firstLeaf(in: foreign))
        #expect(read.kind == .slider)
        #expect(Self.numbers(read) == [30, 0, 100, 5])
    }

    @Test func aForeignSliderIsASlider() throws {
        let result = A2UIImporter.importJSON(Self.surface(#"{"id":"slide","component":"Slider","value":5,"max":10}"#))
        let root = try #require(result.screens.first?.root)
        let slider = try #require(Self.firstLeaf(in: root))
        #expect(slider.kind == .slider)
        #expect(Self.numbers(slider) == [5, 0, 10, nil])
        #expect(!result.diagnostics.contains { $0.reason == .nearestKind })

        let bound = A2UIImporter.importJSON(Self.surface(#"{"id":"slide","component":"Slider","value":{"@path":"/level"},"max":10}"#,
                                                         dataModel: #"{"level":7}"#))
        let boundRoot = try #require(bound.screens.first?.root)
        let boundSlider = try #require(Self.firstLeaf(in: boundRoot))
        #expect(Self.numbers(boundSlider).first == 7)
    }

    @Test func getDesignLayoutWritesASlidersValue() throws {
        var content = TreeContent()
        content.screens = [TreeScreen(name: "Screen 1", origin: .zero, scale: 1, deviceID: nil,
                                      root: .container(children: [try Self.showcase, .standard(.progress)]))]
        let json = DesignLayoutWriter.json(for: DesignSnapshot(id: "design", name: "Design", content: content, modified: nil))
        let root = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let elements = try #require((root["screens"] as? [[String: Any]])?.first?["elements"] as? [[String: Any]])
        let slider = try #require(elements.first { $0["kind"] as? String == "slider" })
        #expect(slider["value"] as? Double == 30)
        #expect(slider["minimum"] as? Double == 0)
        #expect(slider["maximum"] as? Double == 100)
        #expect(slider["step"] as? Double == 5)
        #expect(slider["progress"] == nil)
        let progress = try #require(elements.first { $0["kind"] as? String == "progress" })
        #expect(progress["progress"] as? Double == 0.5)
        #expect(progress["value"] == nil)
    }

    @Test func voiceSetsASlidersValueAndRange() throws {
        let (app, _) = VoiceFixture.undoableLogin()
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)
        _ = box.addElement(screen: nil, kind: "slider", text: nil, look: nil, relation: nil, target: nil)
        let added = try #require(app.store.tree.screens.flatMap(\.root.leaves).first { $0.kind == .slider })
        let line = box.styleElement(element: handles.handle(forNode: added.id), look: "value 30, from 0 to 100")
        let slider = try #require(app.store.node(added.id))
        #expect(Self.numbers(slider) == [30, 0, 100, nil])
        #expect(line.contains("value 30"), "\(line)")
        #expect(line.contains("from 0 to 100"), "\(line)")
    }

    @Test func siriAddsASlider() {
        let node = AddElementIntent.node(.slider, text: nil, symbol: nil, colour: nil, look: "value 3, from 1 to 10", in: nil)
        #expect(node.kind == .slider)
        #expect(Self.numbers(node) == [3, 1, 10, nil])
    }
}
