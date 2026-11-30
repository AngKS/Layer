import CoreGraphics
import Foundation
import Testing
@testable import Layer

// The list section block (spec §7): a short header in the secondary grey, then a card of list rows separated by
// dividers. Its header is set when it is placed; its rows, 1 to 8, can be changed after, more coming at the end with
// their dividers and fewer taking only untouched rows from the end, and its count follows the rows its card holds by
// whatever path they change.

@MainActor
@Suite struct ListSectionTests {
    private static let block = Catalogue.listSection

    /// The card a list section holds.
    private static func card(_ node: LayerNode?) -> LayerNode? {
        node?.children.first { $0.kind == .card }
    }

    private static func kinds(_ node: LayerNode?) -> [ElementKind] {
        card(node)?.children.map(\.kind) ?? []
    }

    private static func rows(_ count: Int) -> [ElementKind] {
        (0..<count).flatMap { $0 == 0 ? [ElementKind.listRow] : [.divider, .listRow] }
    }

    private static func controls(_ node: LayerNode?) -> [String] {
        guard let node, let block = node.block else { return [] }
        return node.liveBlockProperties().map { "\($0.spec.label) \(block.count($0.spec.key, in: node.content))" }
    }

    /// A design with one laid-out screen holding a title and a list section, an undo history and a call's handles.
    private static func board(_ values: [PropertyKey: PropertyValue] = [:])
        -> (model: AppModel, box: VoiceToolbox, handles: VoiceHandles, id: UUID, undo: UndoManager) {
        let model = AppModel(document: LayerDocument())
        model.phoneLine = PhoneLine()
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.store.undoManager = undo
        var root = Outline.parse("title: Settings", isComplete: true)
        let placed = LayerNode.block(block, setting: values)
        root.children.append(placed)
        _ = model.store.addLaidOutScreens([TreeScreen(name: "Settings", origin: .zero, scale: 1, deviceID: nil, root: root)])
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: model, handles: handles)
        return (model, VoiceToolbox(model: model, handles: handles), handles, placed.id, undo)
    }

    // MARK: - The entry

    @Test func theListSectionIsAsTheCatalogueSays() {
        #expect(Self.block.id == "listSection" && Self.block.name == "List Section")
        #expect(Self.block.writtenNames.first == "list section")
        #expect(Catalogue.block(named: "List Section")?.id == "listSection")
        #expect(Catalogue.blocks.map(\.id) == ["imageGallery", "profileHeader", "listSection", "statRow", "emptyState", "bottomActionBar"])
        #expect(Self.block.exposure == [.screenPrompt, .hostedVoice])
        #expect(Self.block.library.section == .blocks)
        #expect(!Self.block.modelDescription.isEmpty)
        #expect(Self.block.properties.map(\.spec.key) == [.header, .count])
        #expect(Self.block.property(.header)?.isLive == false)
        #expect(Self.block.property(.header)?.spec.defaultValue == .text("Settings"))
        let count = Self.block.property(.count)
        #expect(count?.isLive == true)
        #expect(count?.spec.type == .number(range: 1...8, step: 1))
        #expect(count?.spec.defaultValue == .number(3))
        #expect(Self.block.liveProperties.map(\.spec.key) == [.count])
    }

    @Test func itPlacesAHeaderAndACardOfRowsBetweenDividers() throws {
        let placed = LayerNode.block(Self.block)
        #expect(placed.children.map(\.kind) == [.text, .card])
        let header = placed.children[0]
        #expect(header.content.text == "Settings")
        #expect(header.style.textColor == BlockParts.secondary)
        let card = try #require(Self.card(placed))
        #expect(Self.kinds(placed) == Self.rows(3))
        if case .stack(let stack) = card.resolvedLayout {
            #expect(stack.axis == .vertical && stack.spacing == 0)
        } else {
            Issue.record("the card should be a column")
        }
        let rows = card.children.filter { $0.kind == .listRow }
        #expect(rows.allSatisfy { $0.width.mode == .fill(weight: 1) })
        #expect(rows.map(\.content.text) == ["Notifications", "Privacy", "Sounds"])
        #expect(rows.compactMap(\.content.symbol).count == 3)

        let account = LayerNode.block(Self.block, setting: [.header: .text("Account"), .count: .number(5)])
        #expect(account.children.first?.content.text == "Account")
        #expect(Self.kinds(account) == Self.rows(5))
        #expect(Self.kinds(LayerNode.block(Self.block, setting: [.count: .number(1)])) == Self.rows(1))
        #expect(Self.kinds(LayerNode.block(Self.block, setting: [.count: .number(20)])) == Self.rows(8))
    }

    // MARK: - Its rows

    @Test func moreRowsComeAtTheEndWithTheirDividers() throws {
        var section = LayerNode.block(Self.block)
        let before = try #require(Self.card(section)).children.map(\.id)
        let grew = section.setBlockProperty(.count, to: .number(5))
        #expect(grew)
        let card = try #require(Self.card(section))
        #expect(card.children.map(\.kind) == Self.rows(5))
        #expect(Array(card.children.prefix(5).map(\.id)) == before)
        #expect(section.content[.count] == .number(5))
        #expect(Self.controls(section) == ["Rows 5"])
    }

    @Test func fewerRowsTakeOnlyUntouchedOnesFromTheEnd() throws {
        var section = LayerNode.block(Self.block, setting: [.count: .number(4)])
        let shrank = section.setBlockProperty(.count, to: .number(2))
        #expect(shrank)
        #expect(Self.kinds(section) == Self.rows(2))

        // The last row reworded stays; the untouched one before it goes, with its divider.
        var edited = LayerNode.block(Self.block)
        let cardIndex = try #require(edited.children.firstIndex { $0.kind == .card })
        edited.children[cardIndex].children[4].content.text = "Wi-Fi"
        let kept = edited.setBlockProperty(.count, to: .number(1))
        #expect(kept)
        let card = try #require(Self.card(edited))
        #expect(card.children.map(\.kind) == Self.rows(2))
        #expect(card.children.last?.content.text == "Wi-Fi")
        // As many as could go went: the count is the rows left.
        #expect(edited.content[.count] == .number(2))
    }

    @Test func itsCountIsTheRowsItsCardHolds() throws {
        let (model, box, handles, id, undo) = Self.board()
        let first = try #require(Self.card(model.store.node(id))?.children.first)
        _ = box.deleteElement(element: handles.handle(forNode: first.id), named: nil)
        #expect(Self.controls(model.store.node(id)) == ["Rows 2"])
        undo.undo()
        #expect(Self.controls(model.store.node(id)) == ["Rows 3"])

        let row = try #require(Self.card(model.store.node(id))?.children.last)
        _ = CanvasPicture.capture(from: model, handles: handles)
        _ = box.duplicateElement(element: handles.handle(forNode: row.id))
        #expect(Self.controls(model.store.node(id)) == ["Rows 4"])
        let file = try JSONSerialization.jsonObject(with: JSONEncoder().encode(try #require(model.store.node(id)))) as? [String: Any]
        #expect(file?["count"] as? Double == 4)
    }

    /// A row deleted leaves the divider before it behind; what is left after the last row isn't a row, so the count and
    /// the rows agree and the panel's + and − still change them: more rows come after the last row, before what is left.
    @Test func aDividerLeftBehindDoesntHoldTheRows() throws {
        let (model, box, handles, id, _) = Self.board()
        let last = try #require(Self.card(model.store.node(id))?.children.last)
        _ = box.deleteElement(element: handles.handle(forNode: last.id), named: nil)
        #expect(Self.kinds(model.store.node(id)) == [.listRow, .divider, .listRow, .divider])
        #expect(Self.controls(model.store.node(id)) == ["Rows 2"])

        #expect(model.store.setBlockProperty(.count, to: .number(3), of: id))
        #expect(Self.controls(model.store.node(id)) == ["Rows 3"])
        #expect(Self.kinds(model.store.node(id)) == [.listRow, .divider, .listRow, .divider, .listRow, .divider])

        #expect(model.store.setBlockProperty(.count, to: .number(1), of: id))
        #expect(Self.controls(model.store.node(id)) == ["Rows 1"])
        #expect(Self.kinds(model.store.node(id)) == [.listRow, .divider])
    }

    @Test func theStoreSetsItsRowsAsOneStep() throws {
        let (model, _, _, id, undo) = Self.board()
        #expect(model.store.setBlockProperty(.count, to: .number(6), of: id))
        #expect(Self.kinds(model.store.node(id)) == Self.rows(6))
        #expect(model.store.node(id)?.content[.count] == .number(6))
        undo.undo()
        #expect(Self.kinds(model.store.node(id)) == Self.rows(3))
        #expect(model.store.node(id)?.content[.count] == nil)
    }

    @Test func withoutItsCardItsRowsCantBeChanged() {
        var section = LayerNode.block(Self.block)
        section.children.removeAll { $0.kind == .card }
        #expect(section.liveBlockProperties().isEmpty)
        let changed = section.setBlockProperty(.count, to: .number(5))
        #expect(!changed)
        // The header gone, the card is still found.
        var headless = LayerNode.block(Self.block)
        headless.children.removeFirst()
        #expect(headless.liveBlockProperties().map(\.spec.key) == [.count])
    }

    // MARK: - Every surface

    @Test func thePanelShowsItsRows() {
        #expect(LayerNode.block(Self.block).liveBlockProperties().compactMap(BlockControl.init)
            == [.stepper(label: "Rows", range: 1...8)])
    }

    @Test func itIsReadAndWrittenAsWords() throws {
        #expect(Self.block.values(fromLook: ["header Account", "5 rows"]) == [.header: .text("Account"), .count: .number(5)])
        #expect(Self.block.values(fromLook: ["4"]) == [.count: .number(4)])
        let placed = LayerNode.block(Self.block, setting: [.header: .text("Account"), .count: .number(2)])
        #expect(Self.block.lookWords(for: placed.content) == ["header Account", "2 rows"])
        #expect(Self.block.lookWords(for: LayerNode.block(Self.block).content) == ["3 rows"])

        let root = Outline.parse("list section [header Account, 2]:\n  list row: Wi-Fi [symbol wifi]\n  list row: Bluetooth",
                                 isComplete: true)
        let read = try #require(root.children.first { $0.block != nil })
        #expect(read.block?.id == "listSection")
        #expect(read.children.first?.content.text == "Account")
        let rows = try #require(Self.card(read)).children.filter { $0.kind == .listRow }
        #expect(rows.map(\.content.text) == ["Wi-Fi", "Bluetooth"])
        #expect(rows.first?.content.symbol == "wifi")
    }

    @Test func whatThePictureWritesReadsBackAsTheSameSection() throws {
        let (model, _, handles, id, _) = Self.board([.header: .text("Account"), .count: .number(2)])
        let picture = CanvasPicture.capture(from: model, handles: handles)
        let element = try #require(picture.screens.first?.elements.first { $0.kind == "list section" })
        #expect(element.look == ["header Account", "2 rows"])
        func outline(_ element: CanvasPicture.Element, indent: String = "") -> [String] {
            var line = indent + element.kind
            if element.isContainer {
                if !element.look.isEmpty { line += " [\(element.look.joined(separator: ", "))]" }
                return [line + ":"] + element.children.flatMap { outline($0, indent: indent + "  ") }
            }
            if !element.text.isEmpty { line += ": \(element.text)" }
            if !element.look.isEmpty { line += " [\(element.look.joined(separator: ", "))]" }
            return [line]
        }
        let lines = outline(element).joined(separator: "\n")
        let read = try #require(Outline.parse(lines, isComplete: true).children.first { $0.block != nil }, "\(lines)")
        let placed = try #require(model.store.node(id))
        #expect(read.block?.id == "listSection", "\(lines)")
        #expect(read.content == placed.content, "\(lines)")
        #expect(read.isUntouched(asMade: LayerNode.block(Self.block, setting: [.header: .text("Account"), .count: .number(2)])),
                "\(lines)")
    }

    @Test func itGoesThroughA2UI() throws {
        let placed = LayerNode.block(Self.block, setting: [.header: .text("Account"), .count: .number(4)])
        var root = Outline.parse("title: Settings", isComplete: true)
        root.children.append(placed)
        let data = Data(A2UIExporter.jsonLines(for: root, surfaceID: "s").utf8)
        let imported = try #require(A2UIImporter.importJSON(data).screens.first?.root)
        let back = try #require(imported.children.first { $0.block != nil })
        #expect(back.block?.id == "listSection")
        #expect(back.content == placed.content)
        #expect(back.isUntouched(asMade: placed))
    }

    @Test func hostedVoiceAddsItAndSetsItsRows() throws {
        let (model, box, handles, _, _) = Self.board()
        let screen = try #require(model.store.tree.screens.first?.id)
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "list section", text: nil, look: "header Account, 2",
                           relation: nil, target: nil)
        #expect(box.failures.isEmpty, "\(box.failures)")
        let added = try #require(model.store.tree.screens.first?.root.children.last { $0.block?.id == "listSection" })
        #expect(added.children.first?.content.text == "Account")
        #expect(Self.kinds(added) == Self.rows(2))
        _ = CanvasPicture.capture(from: model, handles: handles)
        let said = box.styleElement(element: handles.handle(forNode: added.id), look: "5 rows")
        #expect(said == "Made the list section 5 rows.", "\(said)")
        #expect(Self.kinds(model.store.node(added.id)) == Self.rows(5))

        #expect(VoiceProfile.hostedBlocks.contains("list section"))
        #expect(VoiceToolbox.cantAdd("spaceship").contains("list section"))
        #expect(!Catalogue.blocks(exposedTo: .onDeviceVoice).contains { $0.id == "listSection" })
        #expect(!Catalogue.blocks(exposedTo: .compactScreenPrompt).contains { $0.id == "listSection" })
        #expect(Catalogue.blocks(exposedTo: .screenPrompt).contains { $0.id == "listSection" })
    }

    @Test func theLibraryPlacesIt() throws {
        let asset = try #require(AssetLibrary.asset(id: "block:listSection"))
        #expect(asset.name == "List Section")
        #expect(AssetLibrary.matching("settings", in: .components).contains { $0.id == "block:listSection" })
    }
}
