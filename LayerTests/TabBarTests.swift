import A2UICore
import CoreGraphics
import Foundation
import OrderedJSON
import Testing
@testable import Layer

/// The tab bar (plan 4, Task 9): up to five tabs of a title and a symbol, written as `Home (house) / Search
/// (magnifyingglass)`, edited as rows in the Format panel, `LayerTabBar` made from its properties, and added by Siri and
/// voice.
@Suite @MainActor struct TabBarTests {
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
        get throws { try #require(ComponentShowcase.leaves().first { $0.kind == .tabBar }) }
    }

    private static func items(_ node: LayerNode) -> [PropertyItem] {
        if case .items(let items)? = node.content.value(of: ElementKind.tabBar.spec.property(.items)!) { items } else { [] }
    }

    private static func item(_ title: String, _ symbol: String) -> PropertyItem {
        PropertyItem(title: title, symbol: symbol)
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

    @Test func theTabBarIsAsTheCatalogueSays() {
        let spec = ElementKind.tabBar.spec
        #expect(spec.name == "Tab Bar" && spec.symbol == "rectangle.bottomthird.inset.filled" && spec.promptName == "tabBar")
        #expect(spec.writtenNames == ["tab bar", "tabs", "tab view", "bottom navigation"])
        if case .fixed(let size) = spec.size { #expect(size == CGSize(width: 353, height: 56)) } else { Issue.record("not fixed") }
        #expect(spec.minimumSize == CGSize(width: 120, height: 44))
        #expect(spec.hasFixedHeight)
        #expect(spec.traits == [.fill])
        #expect(spec.properties == [
            PropertySpec.items(default: [Self.item("Home", "house"), Self.item("Search", "magnifyingglass"), Self.item("Profile", "person")],
                               maximum: 5, label: "Tabs", spokenName: "tabs", outline: .words)
                .described("Its tabs, left to right, each a title and an SF Symbol."),
            PropertySpec.selection(into: .items, label: "Selected", spokenName: "selected tab", outline: .selected)
                .described("Which tab is chosen, counted from 0."),
        ])
        #expect(spec.wordsKey == .items)
        #expect(spec.natural == .widthOffered(ideal: 353, height: 56))
        #expect(spec.recipe == Recipe(
            root: .init(view: .tabBar(items: .property(.items), selection: .property(.selection)),
                        modifiers: [.tintIfNotItsKinds, .frame]),
            frame: .init(inferred: .sizeOrFill, positioned: .size)))
        #expect(spec.a2ui?.component == "LayerTabBar")
        #expect(spec.library == LibraryEntry(section: .navigation, position: 20, variants: [
            LibraryVariant(id: "tabBar", name: "Tab Bar", keywords: ["tabs", "tab view", "bottom navigation", "navigation", "dock"]),
        ]))
        #expect(spec.modelDescription
            == "A tab bar: up to five tabs, each a title and an SF Symbol, one chosen. It sits at the bottom of a screen.")
        #expect(!spec.isAskedForOnScreens && spec.runsAcross && spec.fillsWrittenWidth)
        // The full screen prompt is told about it; the compact one isn't.
        #expect(spec.exposure == [.screenPrompt, .hostedVoice, .onDeviceVoice, .siri])
        for name in spec.writtenNames {
            #expect(LookWords.kind(named: name) == .tabBar, Comment(rawValue: name))
        }
    }

    @Test func aTabBarIsReadFromWords() throws {
        let read = try #require(Self.read(
            "tab bar: Feed (newspaper) / Search (magnifyingglass) / Inbox (tray) / Me (person.crop.circle) [selected inbox]"))
        let leaf = try Self.showcase
        #expect(read.kind == .tabBar)
        for property in ElementKind.tabBar.spec.properties {
            #expect(read.content.value(of: property) == leaf.content.value(of: property), "\(property.key.rawValue)")
        }
        #expect(read.writtenWords == "Feed (newspaper) / Search (magnifyingglass) / Inbox (tray) / Me (person.crop.circle)")
        #expect(LookWords.words(for: read) == ["selected Inbox"])

        let guessed = try #require(Self.read("tab bar: Home / Settings / Wallet"))
        #expect(Self.items(guessed) == [Self.item("Home", "house"), Self.item("Settings", "gearshape"), Self.item("Wallet", "circle")])

        let six = try #require(Self.read("tab bar: A / B / C / D / E / F"))
        #expect(Self.items(six).map(\.title) == ["A", "B", "C", "D", "E"])
    }

    @Test func theFormatPanelOffersItsTabs() {
        #expect(ElementKind.tabBar.spec.properties.compactMap(\.formatControl)
            == [.items(label: "Tabs", maximum: 5), .indexMenu(label: "Selected", into: .items)])
        #expect(ListEditing.newItem(after: [Self.item("Home", "house")]) == Self.item("Tab 2", "circle"))
    }

    @Test func layerTabBarIsASchemaMadeFromItsProperties() throws {
        #expect(LayerCatalog.componentNames.contains("LayerTabBar"))
        let validator = PayloadValidator(catalog: LayerCatalog.catalog, config: ValidationConfig(protocolVersion: .v10))
        func component(_ json: String) throws -> [String: OrderedJSON.JSONValue] {
            let value = try JSONDecoder().decode(OrderedJSON.JSONValue.self, from: Data(json.utf8))
            return Dictionary(uniqueKeysWithValues: try #require(value.objectValue).map { ($0.key, $0.value) })
        }
        let good = try component(#"{"id":"t","component":"LayerTabBar","items":[{"title":"Home","symbol":"house"}],"selection":0}"#)
        #expect(throws: Never.self) { try validator.validateComponent(good) }
        let six = (1...6).map { #"{"title":"T\#($0)","symbol":"circle"}"# }.joined(separator: ",")
        let tooMany = try component(#"{"id":"t","component":"LayerTabBar","items":[\#(six)]}"#)
        #expect(throws: (any Error).self) { try validator.validateComponent(tooMany) }
        let untitled = try component(#"{"id":"t","component":"LayerTabBar","items":[{"symbol":"house"}]}"#)
        #expect(throws: (any Error).self) { try validator.validateComponent(untitled) }

        let schema = LayerCatalog.schema(for: .tabBar)
        #expect(schema["description"] as? String == ElementKind.tabBar.spec.modelDescription)
        #expect(schema["required"] as? [String] == ["component"])
    }

    @Test func aTabBarGoesThroughA2UI() throws {
        let leaf = try Self.showcase
        let (lines, components) = try Self.exported(leaf)
        let bar = try #require(components.first { $0["component"] as? String == "LayerTabBar" })
        let items = try #require(bar["items"] as? [[String: String]])
        #expect(items == [["title": "Feed", "symbol": "newspaper"], ["title": "Search", "symbol": "magnifyingglass"],
                          ["title": "Inbox", "symbol": "tray"], ["title": "Me", "symbol": "person.crop.circle"]])
        #expect(bar["selection"] as? Int == 2)

        for trusting in [true, false] {
            let root = try #require(A2UIImporter.importJSON(Data(lines.utf8), tokens: .standard, trustsLayerLook: trusting)
                .screens.first?.root)
            let read = try #require(Self.firstLeaf(in: root))
            #expect(read.kind == .tabBar, "trusting \(trusting)")
            #expect(Self.items(read) == Self.items(leaf), "trusting \(trusting)")
            #expect(read.content[.selection] == .number(2), "trusting \(trusting)")
        }
    }

    @Test func voiceRenamesTheTabsAndKeepsTheirSymbols() throws {
        let (app, _) = VoiceFixture.undoableLogin()
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)
        _ = box.addElement(screen: nil, kind: "tab bar", text: nil, look: nil, relation: nil, target: nil)
        let bar = try #require(app.store.tree.screens.flatMap(\.root.leaves).first { $0.kind == .tabBar })
        _ = box.setText(element: handles.handle(forNode: bar.id), text: "Home / Explore / Me")
        let renamed = try #require(app.store.node(bar.id))
        #expect(Self.items(renamed) == [Self.item("Home", "house"), Self.item("Explore", "safari"), Self.item("Me", "person")])
        #expect(box.failures.isEmpty, "\(box.failures)")
    }

    /// Voice names a tab bar's choice as the tab bar's own, not as the first kind's with a selection (a segmented control).
    @Test func voiceNamesTheChosenTab() throws {
        let (app, _) = VoiceFixture.undoableLogin()
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)
        _ = box.addElement(screen: nil, kind: "tab bar", text: nil, look: nil, relation: nil, target: nil)
        let bar = try #require(app.store.tree.screens.flatMap(\.root.leaves).first { $0.kind == .tabBar })
        let handle = handles.handle(forNode: bar.id)
        box.guardsRepeats = true
        _ = box.styleElement(element: handle, look: "selected Search")
        let again = box.styleElement(element: handle, look: "selected Profile")
        #expect(again.hasPrefix("\(handle)'s selected tab was already changed in this command"), "\(again)")
        #expect(app.store.node(bar.id)?.content[.selection] == .number(1))
    }

    @Test func siriAddsATabBar() {
        let node = AddElementIntent.node(.tabBar, text: "Feed (newspaper) / Me", symbol: nil, colour: nil, look: nil, in: nil)
        #expect(node.kind == .tabBar)
        #expect(Self.items(node) == [Self.item("Feed", "newspaper"), Self.item("Me", "person")])
        #expect(ElementKindChoice(.tabBar) == .tabBar)
        #expect(ElementKindChoice.tabBar.element == .tabBar)
    }
}
