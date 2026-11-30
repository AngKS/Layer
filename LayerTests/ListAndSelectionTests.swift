import CoreGraphics
import Foundation
import Testing
@testable import Layer

/// Lists and selections on every surface, with the segmented control (plan 4, Task 5): the Format panel's list and menu,
/// the A2UI ChoicePicker both ways, Siri and voice adding one and setting its words and choice, and Get Design Layout.
@Suite @MainActor struct ListAndSelectionTests {
    /// The login design, known to a call: S1 with E1 the title, E2 the button, E3 the image.
    private struct Bench {
        let app: AppModel
        let handles: VoiceHandles
        let box: VoiceToolbox

        /// The segmented control on the screen, and its handle.
        @MainActor func segmented() throws -> (node: LayerNode, handle: String) {
            let node = try #require(app.store.tree.screens.flatMap(\.root.leaves).first { $0.kind == .segmentedControl })
            return (node, handles.handle(forNode: node.id))
        }
    }

    private func bench() -> Bench {
        let (app, _) = VoiceFixture.undoableLogin()
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        return Bench(app: app, handles: handles, box: VoiceToolbox(model: app, handles: handles))
    }

    /// A column screen root holding `leaves`.
    private static func column(_ leaves: [LayerNode]) -> LayerNode {
        .container(layout: .stack(LayerNode.Stack(axis: .vertical, spacing: 12, alignment: .start)), children: leaves)
    }

    /// Every component `root` is exported as, as Foundation's JSON.
    private static func components(of root: LayerNode) throws -> [[String: Any]] {
        try A2UIExporter.jsonLines(for: root, surfaceID: "s").split(separator: "\n").flatMap { line -> [[String: Any]] in
            let message = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            return ((message["updateComponents"] as? [String: Any])?["components"] as? [[String: Any]]) ?? []
        }
    }

    /// The first leaf below `node`, depth first.
    private static func firstLeaf(in node: LayerNode) -> LayerNode? {
        if !node.isContainer { return node }
        for child in node.children {
            if let leaf = firstLeaf(in: child) { return leaf }
        }
        return nil
    }

    private static var showcase: LayerNode {
        get throws { try #require(ComponentShowcase.leaves().first { $0.kind == .segmentedControl }) }
    }

    @Test func theFormatPanelOffersAListAndAMenu() {
        #expect(ElementKind.segmentedControl.spec.properties.compactMap(\.formatControl)
            == [.list(label: "Segments", maximum: 5), .indexMenu(label: "Selected", into: .segments)])
    }

    @Test func aListIsEditedButNeverEmptied() {
        #expect(ListEditing.newWord(after: ["A", "B"]) == "Option 3")
        #expect(!ListEditing.canAdd(5, maximum: 5))
        #expect(ListEditing.canAdd(4, maximum: 5))
        #expect(!ListEditing.canRemove(1))
        #expect(ListEditing.canRemove(2))
    }

    @Test func aSegmentedControlGoesThroughA2UI() throws {
        let leaf = try Self.showcase
        let root = Self.column([leaf])
        let components = try Self.components(of: root)
        let picker = try #require(components.first { $0["component"] as? String == "ChoicePicker" })
        #expect(picker["variant"] as? String == "mutuallyExclusive")
        #expect(picker["displayStyle"] as? String == "chips")
        #expect(picker["label"] as? String == "View")
        let options = try #require(picker["options"] as? [[String: String]])
        #expect(options == [["label": "List", "value": "0"], ["label": "Grid", "value": "1"],
                            ["label": "Map", "value": "2"], ["label": "Saved", "value": "3"]])
        #expect(picker["value"] as? [String] == ["2"])

        let lines = Data(A2UIExporter.jsonLines(for: root, surfaceID: "s").utf8)
        let imported = try #require(A2UIImporter.importJSON(lines).screens.first?.root)
        let trusted = try #require(Self.firstLeaf(in: imported))
        #expect(trusted.kind == .segmentedControl)
        #expect(trusted.name == "View")
        #expect(trusted.content == leaf.content)

        let foreign = try #require(A2UIImporter.importJSON(lines, tokens: .standard, trustsLayerLook: false).screens.first?.root)
        let column = try #require(foreign.children.first)
        #expect(column.isContainer)
        #expect(column.children.first?.kind == .text)
        #expect(column.children.first?.content.text == "View")
        let rows = Array(column.children.dropFirst())
        #expect(rows.count == 4)
        #expect(rows.map { $0.children.map(\.kind) } == Array(repeating: [.radio, .text], count: 4))
        #expect(rows.map { $0.children.first?.content.isOn } == [false, false, true, false])
    }

    @Test func aChosenValueThatIsntAnIndexIsFoundByItsOption() throws {
        let surface = Data("""
            [{"version":"1.0","createSurface":{"surfaceId":"s","catalogId":"\(LayerCatalog.id)"}},
             {"version":"1.0","updateComponents":{"surfaceId":"s","components":[
                {"id":"root","component":"Column","children":["pick"]},
                {"id":"pick","component":"ChoicePicker","variant":"mutuallyExclusive","options":[{"label":"Day","value":"d"},{"label":"Week","value":"w"}],"value":["w"],
                 "@metadata":{"extensions":{"layer":{"kind":"segmentedControl"}}}}
             ]}}]
            """.utf8)
        let root = try #require(A2UIImporter.importJSON(surface).screens.first?.root)
        let leaf = try #require(Self.firstLeaf(in: root))
        #expect(leaf.kind == .segmentedControl)
        #expect(leaf.content[.segments] == .texts(["Day", "Week"]))
        #expect(leaf.content[.selection] == .number(1))
    }

    @Test func aForeignChoicePickerReadsAsToday() throws {
        let surface = Data("""
            [{"version":"1.0","createSurface":{"surfaceId":"s","catalogId":"\(LayerCatalog.id)"}},
             {"version":"1.0","updateComponents":{"surfaceId":"s","components":[
                {"id":"root","component":"Column","children":["pick"]},
                {"id":"pick","component":"ChoicePicker","options":[{"label":"Small","value":"s"},{"label":"Large","value":"l"}],"value":["l"]}
             ]}}]
            """.utf8)
        let root = try #require(A2UIImporter.importJSON(surface).screens.first?.root)
        let column = try #require(root.children.first)
        #expect(column.isContainer)
        #expect(column.children.map { $0.children.map(\.kind) } == [[.radio, .text], [.radio, .text]])
        #expect(column.children.map { $0.children.first?.content.isOn } == [false, true])
    }

    @Test func siriAddsASegmentedControlWithItsSegments() {
        let node = AddElementIntent.node(.segmentedControl, text: "Day / Week", symbol: nil, colour: nil,
                                         look: "selected week", in: nil)
        #expect(node.kind == .segmentedControl)
        #expect(node.content[.segments] == .texts(["Day", "Week"]))
        #expect(node.content[.selection] == .number(1))
    }

    @Test func voiceAddsAndChoosesASegment() throws {
        let bench = bench()
        _ = bench.box.addElement(screen: nil, kind: "segmented control", text: "Day / Week / Month / Year", look: nil,
                                 relation: nil, target: nil)
        var (node, handle) = try bench.segmented()
        #expect(node.content[.segments] == .texts(["Day", "Week", "Month", "Year"]))
        _ = bench.box.styleElement(element: handle, look: "selected Year")
        (node, handle) = try bench.segmented()
        #expect(node.content[.selection] == .number(3))
        #expect(bench.box.failures.isEmpty, "\(bench.box.failures)")
    }

    @Test func voiceRewordsTheSegmentsAndTheChoiceStaysInTheList() throws {
        let bench = bench()
        _ = bench.box.addElement(screen: nil, kind: "segmented control", text: "Day / Week / Month / Year", look: nil,
                                 relation: nil, target: nil)
        var (node, handle) = try bench.segmented()
        _ = bench.box.styleElement(element: handle, look: "selected Year")
        _ = bench.box.setText(element: handle, text: "A / B")
        (node, handle) = try bench.segmented()
        #expect(node.content[.segments] == .texts(["A", "B"]))
        #expect(node.content[.selection] == .number(1))
        #expect(bench.box.failures.isEmpty, "\(bench.box.failures)")
    }

    @Test func anEmptyListIsTheDefault() throws {
        let bench = bench()
        _ = bench.box.addElement(screen: nil, kind: "segmented control", text: nil, look: nil, relation: nil, target: nil)
        let (before, handle) = try bench.segmented()
        let line = bench.box.setText(element: handle, text: " / ")
        let (after, _) = try bench.segmented()
        #expect(after.content == before.content)
        #expect(line == "\(handle) needs at least one word, so its segments stay as they were.")
        #expect(bench.box.failures == [line])

        let read = try #require(Self.firstLeaf(in: Outline.parse("segmented control: /", isComplete: true)))
        #expect(read.kind == .segmentedControl)
        #expect(read.content[.segments] == nil)
        #expect(read.writtenWords == "Day / Week / Month")
    }

    /// Voice knows a control by the words the canvas picture shows of it: a segmented control by a segment, a tab bar by
    /// a tab, a picker menu by an option.
    @Test func voiceKnowsAListByItsWords() throws {
        for (kind, named) in [("segmented control", "the Week segment"), ("tab bar", "the Search tab"), ("picker menu", "Oldest")] {
            let board = self.bench()
            _ = board.box.addElement(screen: nil, kind: kind, text: nil, look: nil, relation: nil, target: nil)
            let node = try #require(board.app.store.tree.screens.flatMap(\.root.leaves).first {
                $0.kind == LookWords.kind(named: kind)
            })
            let line = board.box.deleteElement(element: board.handles.handle(forNode: node.id), named: named)
            #expect(line.hasPrefix("Deleted"), "\(kind): \(line)")
            #expect(board.app.store.node(node.id) == nil, "\(kind)")
        }
        // Not by words it doesn't show.
        let board = self.bench()
        _ = board.box.addElement(screen: nil, kind: "segmented control", text: nil, look: nil, relation: nil, target: nil)
        let (node, handle) = try board.segmented()
        #expect(board.box.deleteElement(element: handle, named: "the Year segment").hasPrefix("There is no"))
        #expect(board.app.store.node(node.id) != nil)
    }

    @Test func getDesignLayoutTellsTheSegments() throws {
        var content = TreeContent()
        content.screens = [TreeScreen(name: "Screen 1", origin: .zero, scale: 1, deviceID: nil,
                                      root: .container(children: [.standard(.segmentedControl)]))]
        let json = DesignLayoutWriter.json(for: DesignSnapshot(id: "design", name: "Design", content: content, modified: nil))
        let root = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let screens = try #require(root["screens"] as? [[String: Any]])
        let entry = try #require((screens.first?["elements"] as? [[String: Any]])?.first)
        #expect(entry["segments"] as? [String] == ["Day", "Week", "Month"])
        #expect(entry["selection"] as? Double == 0)
    }

    @Test func aSegmentedControlIsDescribedByItsWords() {
        #expect(DesignDescriber.describe(LayerNode.standard(.segmentedControl)) == "segmented control “Day / Week / Month”")
    }
}
