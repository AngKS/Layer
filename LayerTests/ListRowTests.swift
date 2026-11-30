import CoreGraphics
import Foundation
import Testing
@testable import Layer

/// The list row (plan 4, Task 8): a symbol from the icon search, its words, a detail and an accessory, written as a Label
/// row, a Basic Row of icon and texts in A2UI that Layer reads back as one, and a Navigation section in the Library.
@Suite @MainActor struct ListRowTests {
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

    private static var showcase: LayerNode {
        get throws { try #require(ComponentShowcase.leaves().first { $0.kind == .listRow }) }
    }

    /// `leaf` in a column, exported: its lines, and its components as Foundation's JSON.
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

    /// The Row a list row is written as, and its children in order.
    private static func row(in components: [[String: Any]]) throws -> (row: [String: Any], children: [[String: Any]]) {
        let row = try #require(components.first { $0["component"] as? String == "Row" && $0["align"] as? String == "center" })
        let ids = try #require(row["children"] as? [String])
        let children = try ids.map { id in try #require(components.first { $0["id"] as? String == id }) }
        return (row, children)
    }

    @Test func theListRowIsAsTheCatalogueSays() {
        let spec = ElementKind.listRow.spec
        #expect(spec.name == "List Row" && spec.symbol == "list.bullet.rectangle" && spec.promptName == "listRow")
        #expect(spec.writtenNames == ["list row", "settings row", "list item", "table row"])
        if case .fixed(let size) = spec.size { #expect(size == CGSize(width: 353, height: 44)) } else { Issue.record("not fixed") }
        #expect(spec.minimumSize == CGSize(width: 120, height: 32))
        #expect(spec.traits == [.border])
        #expect(spec.properties == [
            PropertySpec(key: .symbol, type: .symbol, defaultValue: nil, placeholder: nil, label: "Symbol", spokenName: "symbol",
                         outline: .named("symbol"), modelDescription: "Its SF Symbol, leading; none for no symbol."),
            PropertySpec.text(placeholder: "Notifications").described("Its words, such as Notifications."),
            PropertySpec(key: .detail, type: .text, defaultValue: .text(""), placeholder: nil, label: "Detail",
                         spokenName: "detail", outline: .named("detail"),
                         modelDescription: "Words on its right, in grey, such as On; none for no detail."),
            PropertySpec(key: .accessory, type: .choice(["chevron", "none"]), defaultValue: .text("chevron"), placeholder: nil,
                         label: "Accessory", spokenName: "accessory", outline: .lookWords([
                             ValueWords(value: .text("chevron"), words: ["chevron", "disclosure"]),
                             ValueWords(value: .text("none"), words: ["no chevron", "no accessory"]),
                         ]), modelDescription: "Whether a chevron ends it: chevron or none."),
        ])
        #expect(spec.wordsKey == .text)
        #expect(spec.natural == .widthOffered(ideal: 353, height: 44))
        #expect(spec.recipe == Recipe(
            root: .init(view: .hStack([
                .init(view: .label(title: .property(.text), symbol: .property(.symbol))),
                .init(view: .spacer),
                .init(view: .text(.property(.detail), fit: .top),
                      modifiers: [.init(.foregroundStyle(.role(.secondary))), .init(.lineLimit(1))], when: .has(.detail)),
                .init(view: .glyph(.literal(.text("chevron.right"))),
                      modifiers: [.init(.font(.textStyle(".footnote", at: 13))), .init(.foregroundStyle(.role(.tertiary)))],
                      when: .equals(.accessory, .text("chevron"))),
            ], spacing: 12), modifiers: [.ownTextStyle, .ownTextColour, .frame]),
            frame: .init(inferred: .sizeOrFill, positioned: .size)))
        #expect(spec.a2ui?.component == "Row")
        #expect(spec.a2ui?.readsForeign == false)
        #expect(spec.library == LibraryEntry(section: .navigation, position: 10, variants: [
            LibraryVariant(id: "listRow", name: "List Row", keywords: ["settings", "row", "cell", "disclosure", "chevron", "table"],
                           properties: [.text: .text("Notifications"), .symbol: .text("bell")]),
        ]))
        #expect(spec.modelDescription == "A list row: an optional symbol, its words, an optional detail on the right, and a chevron.")
        #expect(!spec.isAskedForOnScreens && spec.runsAcross && spec.fillsWrittenWidth)
        #expect(spec.exposure == [.screenPrompt, .hostedVoice, .onDeviceVoice, .siri])
        let sections = LibrarySection.allCases
        #expect(sections.firstIndex(of: .navigation) == sections.firstIndex(of: .controls).map { $0 + 1 })
    }

    @Test func aListRowIsReadFromWords() throws {
        let read = try #require(Self.read("list row: Alerts [symbol bell, detail Daily, no chevron]"))
        let leaf = try Self.showcase
        #expect(read.kind == .listRow)
        for property in ElementKind.listRow.spec.properties {
            #expect(read.content.value(of: property) == leaf.content.value(of: property), "\(property.key.rawValue)")
        }
        #expect(LookWords.words(for: read) == ["symbol bell", "detail Daily", "no chevron"])
        #expect(read.content[.detail] == .text("Daily"))

        var symbol = LayerNode.standard(.symbol, symbol: "star")
        let before = symbol
        LookWords.look(from: ["symbol bolt"]).apply(to: &symbol)
        #expect(symbol == before)
    }

    /// Kept as given, and written as the canvas draws it.
    @Test func anUnknownSymbolIsKeptAndWritten() throws {
        let read = try #require(Self.read("list row [symbol nope.nope]"))
        #expect(read.content.symbol == "nope.nope")
        let lines = SwiftUICodeGenerator.positionedLeaf(SwiftUICodeGenerator.Leaf(
            node: read, frame: CGRect(x: 20, y: 60, width: 353, height: 44), rotation: nil, tokens: .standard))
        let drawn = SystemSymbol.resolve("nope.nope")
        #expect(lines.contains { $0.contains("Label(\"Notifications\", systemImage: \"\(drawn)\")") }, "\(lines)")
        #expect(!lines.contains { $0.contains("nope.nope") }, "\(lines)")
    }

    @Test func theFormatPanelOffersItsControls() {
        #expect(ElementKind.listRow.spec.properties.compactMap(\.formatControl) == [
            .symbolSearch(label: "Symbol", isOptional: true),
            .textField(label: "Detail"),
            .segmented(label: "Accessory", options: ["Chevron", "None"]),
        ])
    }

    @Test func theSymbolSearchIsTheLibrarys() {
        #expect(SymbolSearch.symbols(matching: "bell").first == "bell")
        #expect(SymbolSearch.symbols(matching: "settings").contains("gearshape"))
        #expect(!SymbolSearch.symbols(matching: "").isEmpty)
    }

    @Test func aListRowGoesThroughA2UI() throws {
        let leaf = try Self.showcase
        let (lines, components) = try Self.exported(leaf)
        let (_, children) = try Self.row(in: components)
        #expect(children.count == 3)
        #expect(children.map { $0["component"] as? String } == ["Icon", "Text", "Text"])
        #expect(children[0]["name"] as? String == "notifications")
        #expect(children[1]["text"] as? String == "Alerts")
        #expect(children[2]["text"] as? String == "Daily")

        var chevron = leaf
        chevron.set(.accessory, to: .text("chevron"))
        let (_, withChevron) = try Self.row(in: try Self.exported(chevron).components)
        #expect(withChevron.count == 4)
        #expect(withChevron.last?["component"] as? String == "Icon")
        #expect(withChevron.last?["name"] as? String == "arrowForward")

        var gears = leaf
        gears.set(.symbol, to: .text("gearshape.2"))
        let (gearLines, gearComponents) = try Self.exported(gears)
        let (_, noIcon) = try Self.row(in: gearComponents)
        #expect(noIcon.first?["component"] as? String == "Text")
        let trustedRoot = try #require(A2UIImporter.importJSON(Data(gearLines.utf8)).screens.first?.root)
        let trusted = try #require(Self.firstLeaf(in: trustedRoot))
        #expect(trusted.kind == .listRow)
        #expect(trusted.content.symbol == "gearshape.2")

        let importedRoot = try #require(A2UIImporter.importJSON(Data(lines.utf8)).screens.first?.root)
        let imported = try #require(Self.firstLeaf(in: importedRoot))
        #expect(imported.kind == .listRow)
        #expect(imported.content == leaf.content)

        let foreignRoot = try #require(A2UIImporter.importJSON(Data(lines.utf8), tokens: .standard, trustsLayerLook: false)
            .screens.first?.root)
        let foreign = try #require(foreignRoot.children.first)
        #expect(foreign.isContainer)
        #expect(foreign.children.map(\.kind) == [.symbol, .text, .text])
        #expect(foreign.children.first?.content.symbol == "bell")
    }

    @Test func siriAddsAListRowWithItsSymbol() {
        let node = AddElementIntent.node(.listRow, text: "Wi-Fi", symbol: "wifi", colour: nil, look: "detail Home", in: nil)
        #expect(node.kind == .listRow)
        #expect(node.content.text == "Wi-Fi")
        #expect(node.content.symbol == "wifi")
        #expect(node.content[.detail] == .text("Home"))
    }
}
