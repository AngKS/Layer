import CoreGraphics
import Foundation
import Testing
@testable import Layer

// The tab bar's rules (plan 4, Task 10): on its screen's root, pinned and last, one to a screen. A second one asked for is
// refused and the first selected; one a file, a model, an import or a paste brings joins the first up to five tabs. On
// iPhone screens, 393 × 852, the bottom a pinned child sits on is 798.

@MainActor
@Suite struct TabBarRuleTests {
    private static func item(_ title: String, _ symbol: String) -> PropertyItem {
        PropertyItem(title: title, symbol: symbol)
    }

    /// A tab bar of `items`, as generation makes one, at `frame` when given.
    private static func bar(_ items: [PropertyItem], frame: CGRect? = nil, pinned: Bool = false) -> LayerNode {
        var node = LayerNode(kind: .tabBar)
        (node.width, node.height) = NaturalSize.defaultSizing(for: .tabBar)
        if let frame {
            node.frame = frame
            (node.width, node.height) = (LayerNode.Sizing(.fixed), LayerNode.Sizing(.fixed))
        }
        node.set(.items, to: .items(items))
        if pinned { node.pin = .bottom }
        return node
    }

    private static func generated(_ kind: ElementKind, _ words: String = "", pinned: Bool = false) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.content.text = words
        (node.width, node.height) = NaturalSize.defaultSizing(for: kind)
        if pinned { node.pin = .bottom }
        return node
    }

    private static func items(_ node: LayerNode?) -> [PropertyItem] {
        guard let node, case .items(let items)? = node.content.value(of: ElementKind.tabBar.spec.property(.items)!) else { return [] }
        return items
    }

    private static let homeAndSearch = [item("Home", "house"), item("Search", "magnifyingglass")]
    private static let fiveMore = [item("Search", "magnifyingglass"), item("Inbox", "tray"), item("Me", "person"),
                                   item("Saved", "bookmark"), item("Help", "questionmark.circle")]

    private static let column = LayerNode.Layout.stack(LayerNode.Stack(axis: .vertical, spacing: 24, alignment: .start))

    private static func screen(layout: LayerNode.Layout?, _ children: [LayerNode]) -> TreeScreen {
        var screen = TreeScreen(name: "Screen", origin: .zero, scale: 1, deviceID: nil)
        screen.root.layout = layout
        screen.root.children = children
        return screen
    }

    private static func laidOut(_ screen: TreeScreen) -> LayerNode {
        var content = TreeContent()
        content.screens = [screen]
        TreeRules.apply(to: &content, after: nil)
        return content.screens[0].root
    }

    private static func bars(in node: LayerNode) -> [LayerNode] {
        (node.kind == .tabBar ? [node] : []) + node.children.flatMap(bars(in:))
    }

    /// A store holding `screen`, laid out, with an undo history of its own.
    private static func store(_ screen: TreeScreen) -> (store: DesignStore, undo: UndoManager) {
        var content = TreeContent()
        content.screens = [screen]
        TreeRules.apply(to: &content, after: nil)
        let store = DesignStore(content: content)
        let undo = UndoManager()
        undo.groupsByEvent = false
        store.undoManager = undo
        return (store, undo)
    }

    // MARK: - On the root, pinned and last

    @Test func aTabBarIsTheLastPinnedChildOfItsRoot() throws {
        let title = Self.generated(.title, "Feed"), bar = Self.bar(Self.homeAndSearch), pay = Self.generated(.button, "Pay", pinned: true)
        let root = Self.laidOut(Self.screen(layout: Self.column, [title, bar, pay]))
        #expect(root.children.map(\.id) == [title.id, pay.id, bar.id])
        #expect(root.children.suffix(2).allSatisfy { $0.pin == .bottom })
        let laidBar = try #require(root.children.last)
        #expect(laidBar.frame == CGRect(x: 20, y: 742, width: 353, height: 56))
        #expect(try #require(root.children.first { $0.id == pay.id }).frame.maxY == 718)
        var again = root
        #expect(TabBars.keep(&again).isEmpty)
        #expect(again == root)
    }

    @Test func aTabBarInsideACardMovesToTheRoot() throws {
        let text = LayerNode.leaf(.text, frame: CGRect(x: 16, y: 80, width: 200, height: 24), text: "Inside")
        let bar = Self.bar(Self.homeAndSearch, frame: CGRect(x: 0, y: 10, width: 353, height: 56))
        let card = LayerNode.container(.card, frame: CGRect(x: 20, y: 200, width: 353, height: 140), width: .init(.fixed),
                                       height: .init(.fixed), children: [text, bar])
        let root = Self.laidOut(Self.screen(layout: .free, [card]))
        let moved = try #require(root.children.last)
        #expect(moved.id == bar.id)
        #expect(moved.pin == .bottom)
        #expect(moved.frame.origin == CGPoint(x: 20, y: 742))
        let kept = try #require(root.children.first { $0.id == card.id })
        #expect(kept.children.map(\.id) == [text.id])
    }

    @Test func aSecondTabBarIsMergedIntoTheFirst() throws {
        let first = Self.bar(Self.homeAndSearch), second = Self.bar(Self.fiveMore)
        var root = Self.screen(layout: Self.column, [Self.generated(.title, "Hi"), first, second]).root
        #expect(TabBars.keep(&root) == ["Help"])
        let bars = Self.bars(in: root)
        #expect(bars.map(\.id) == [first.id])
        #expect(Self.items(bars.first).map(\.title) == ["Home", "Search", "Inbox", "Me", "Saved"])
        #expect(root.children.last?.id == first.id && root.children.last?.pin == .bottom)

        // Applying the rules again changes nothing.
        var content = TreeContent()
        content.screens = [Self.screen(layout: Self.column, [Self.generated(.title, "Hi"), first, second])]
        TreeRules.apply(to: &content, after: nil)
        let once = content.screens[0].root
        TreeRules.apply(to: &content, after: nil)
        #expect(content.screens[0].root == once)
        var kept = once
        #expect(TabBars.keep(&kept).isEmpty)
        #expect(kept == once)
    }

    @Test func mergingIsReportedOnImport() throws {
        var root = Self.screen(layout: Self.column, [Self.bar(Self.homeAndSearch), Self.bar(Self.fiveMore)]).root
        let issues = TreeValidator.fixGenerated(&root)
        #expect(issues.contains { $0.kind == .tabBarsMerged(dropped: ["Help"]) })
        #expect(Self.bars(in: root).count == 1)

        let five = Self.fiveMore.map { #"{"title":"\#($0.title)","symbol":"\#($0.symbol)"}"# }.joined(separator: ",")
        let json = """
            [{"version":"1.0","createSurface":{"surfaceId":"s","catalogId":"\(LayerCatalog.id)"}},
             {"version":"1.0","updateComponents":{"surfaceId":"s","components":[
               {"id":"root","component":"Column","children":["first","second"]},
               {"id":"first","component":"LayerTabBar","items":[{"title":"Home","symbol":"house"},{"title":"Search","symbol":"magnifyingglass"}]},
               {"id":"second","component":"LayerTabBar","items":[\(five)]}]}}]
            """
        let result = A2UIImporter.importJSON(Data(json.utf8))
        let imported = try #require(result.screens.first?.root)
        #expect(Self.bars(in: imported).count == 1)
        let said = result.diagnostics.filter { $0.reason == .nearestKind }.map(\.message)
        #expect(said.contains("It's a second tab bar, so its tabs join the first. Help didn't fit: a tab bar holds five."), "\(said)")
    }

    // MARK: - Pinned for good

    @Test func aTabBarStaysPinned() throws {
        let (app, _) = VoiceFixture.undoableLogin()
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)
        _ = box.addElement(screen: nil, kind: "tab bar", text: nil, look: nil, relation: nil, target: nil)
        let bar = try #require(app.store.tree.screens[0].root.children.first { $0.kind == .tabBar })
        #expect(bar.pin == .bottom)
        let handle = handles.handle(forNode: bar.id)
        let reply = box.styleElement(element: handle, look: "unpin, blue")
        let after = try #require(app.store.node(bar.id))
        #expect(after.pin == .bottom)
        #expect(after.style.tint == LookWords.look(from: ["blue"]).tint)
        #expect(reply.contains("\(handle) is a tab bar, which always stays pinned to the bottom."), "\(reply)")

        #expect(!Pinning.comesLoose(by: CGSize(width: 0, height: -500), height: 56, staysPinned: true))
        #expect(ElementKind.tabBar.spec.staysPinned)
    }

    @Test func aTabBarOnTheOpenCanvasStaysLoose() {
        var content = TreeContent()
        var bar = Self.bar(Self.homeAndSearch, frame: CGRect(x: 100, y: 120, width: 353, height: 56), pinned: true)
        bar.scale = 0.5
        content.canvas = [bar]
        TreeRules.apply(to: &content, after: nil)
        #expect(content.canvas.first?.pin == nil)
        #expect(content.canvas.first?.frame.origin == CGPoint(x: 100, y: 120))
    }

    // MARK: - One to a screen

    @Test func askingForASecondTabBarSelectsTheFirst() throws {
        let (app, screenID) = VoiceFixture.undoableLogin()
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)
        _ = box.addElement(screen: nil, kind: "tab bar", text: nil, look: nil, relation: nil, target: nil)
        let bar = try #require(app.store.tabBar(on: screenID))
        app.selection = nil
        let reply = box.addElement(screen: nil, kind: "tab bar", text: "Feed / Me", look: nil, relation: nil, target: nil)
        #expect(reply == TabBars.refusal(screen: "S1", bar: handles.handle(forNode: bar.id)))
        #expect(reply == "S1 already has a tab bar, \(handles.handle(forNode: bar.id)); change its items instead.")
        #expect(app.store.tree.screens[0].root.leaves.filter { $0.kind == .tabBar }.map(\.id) == [bar.id])
        #expect(Self.items(app.store.node(bar.id)) == Self.items(bar))
        #expect(app.selection == .element(NodeRef(host: .screen(screenID), node: bar.id)))

        // The Library, over Screen 1.
        let model = AppModel(document: LayerDocument())
        model.canvasSize = CGSize(width: 1210, height: 834)
        model.viewport = Viewport(offset: .zero, scale: 1)
        let screen = try #require(model.store.addScreen(.iPhone, at: Placement(origin: CGPoint(x: 100, y: 0), scale: 1)))
        let asset = try #require(AssetLibrary.asset(id: "component:tabBar"))
        model.addAsset(asset, at: CGPoint(x: 300, y: 400))
        let first = try #require(model.store.tabBar(on: screen.id))
        #expect(first.pin == .bottom)
        model.selection = nil
        model.addNotice = nil
        model.addAsset(asset, at: CGPoint(x: 300, y: 200))
        #expect(model.store.tree.screens[0].root.leaves.filter { $0.kind == .tabBar }.count == 1)
        #expect(model.selection == .element(NodeRef(host: .screen(screen.id), node: first.id)))
        #expect(model.addNotice == "Screen 1 already has a tab bar; change its items instead.")

        // Siri.
        let refused = try #require(AddElementIntent.refusal(adding: .tabBar, to: screen.id, in: model))
        #expect(refused.ref == NodeRef(host: .screen(screen.id), node: first.id))
        #expect(refused.words == "Screen 1 already has a tab bar; change its items instead.")
        // The intent returns the entity of what this points at (`DesignActions.entity(for:in:)`, which needs a saved design).
        #expect(model.store.placed(refused.ref)?.node.kind == .tabBar)
        #expect(AddElementIntent.refusal(adding: .button, to: screen.id, in: model) == nil)
    }

    /// Siri's Duplicate refuses a screen's tab bar in the same words, and changes nothing; a loose bar is copied.
    @Test func siriDuplicateRefusesAScreensTabBar() throws {
        let model = AppModel(document: LayerDocument())
        model.canvasSize = CGSize(width: 1210, height: 834)
        model.viewport = Viewport(offset: .zero, scale: 1)
        let screen = try #require(model.store.addScreen(.iPhone, at: Placement(origin: CGPoint(x: 100, y: 0), scale: 1)))
        model.addAsset(try #require(AssetLibrary.asset(id: "component:tabBar")), at: CGPoint(x: 300, y: 400))
        let bar = try #require(model.store.tabBar(on: screen.id))
        let before = model.store.tree
        let ref = NodeRef(host: .screen(screen.id), node: bar.id)
        do {
            _ = try DuplicateElementIntent.duplicate(ref, in: model, undoManager: nil)
            Issue.record("the screen's tab bar was copied")
        } catch let error as LayerIntentError {
            #expect(String(localized: error.localizedStringResource) == "Screen 1 already has a tab bar; change its items instead.")
        }
        #expect(model.store.tree == before)
    }

    /// A screen's tab bar isn't copied where it is: the copy would join it at once and be gone. Voice and the app refuse
    /// as they refuse a second one asked for, the bar selected; with other things selected, those are copied and it isn't.
    /// A loose bar on the canvas is a draft, and is copied.
    @Test func duplicatingAScreensTabBarIsRefused() throws {
        let (app, screenID) = VoiceFixture.undoableLogin()
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)
        _ = box.addElement(screen: nil, kind: "tab bar", text: nil, look: nil, relation: nil, target: nil)
        let bar = try #require(app.store.tabBar(on: screenID))
        _ = CanvasPicture.capture(from: app, handles: handles)
        app.selection = nil
        let reply = box.duplicateElement(element: handles.handle(forNode: bar.id))
        #expect(reply == TabBars.refusal(screen: "S1", bar: handles.handle(forNode: bar.id)))
        #expect(app.store.tree.screens[0].root.leaves.filter { $0.kind == .tabBar }.map(\.id) == [bar.id])
        #expect(app.selection == .element(NodeRef(host: .screen(screenID), node: bar.id)))

        // The app's Duplicate.
        let model = AppModel(document: LayerDocument())
        model.canvasSize = CGSize(width: 1210, height: 834)
        model.viewport = Viewport(offset: .zero, scale: 1)
        let screen = try #require(model.store.addScreen(.iPhone, at: Placement(origin: CGPoint(x: 100, y: 0), scale: 1)))
        model.addAsset(try #require(AssetLibrary.asset(id: "component:tabBar")), at: CGPoint(x: 300, y: 400))
        let first = try #require(model.store.tabBar(on: screen.id))
        let barRef = NodeRef(host: .screen(screen.id), node: first.id)
        model.selection = .element(barRef)
        model.addNotice = nil
        model.duplicateSelection()
        #expect(model.store.tree.screens[0].root.leaves.filter { $0.kind == .tabBar }.count == 1)
        #expect(model.selection == .element(barRef))
        #expect(model.addNotice == "Screen 1 already has a tab bar; change its items instead.")

        // With a title: the title is copied, the bar isn't, and only what is there is selected.
        let title = LayerNode.standard(.title)
        #expect(model.store.add(title, to: .screen(screen.id)))
        model.selection = CanvasSelection([.element(barRef), .element(NodeRef(host: .screen(screen.id), node: title.id))])
        model.addNotice = nil
        model.duplicateSelection()
        let root = model.store.tree.screens[0].root
        #expect(root.leaves.filter { $0.kind == .tabBar }.count == 1)
        #expect(root.leaves.filter { $0.kind == .title }.count == 2)
        #expect(model.addNotice == "Screen 1 already has a tab bar; change its items instead.")
        if case .element(let copy)? = model.selection {
            #expect(copy.node != title.id && model.store.node(copy.node)?.kind == .title)
        } else {
            Issue.record("the title's copy is selected, not \(String(describing: model.selection))")
        }

        // A loose one.
        var loose = Self.bar(Self.homeAndSearch, frame: CGRect(x: 1500, y: 100, width: 353, height: 56))
        loose.scale = 1
        #expect(model.store.add(loose, to: .canvas))
        model.selection = .element(NodeRef(host: .canvas, node: loose.id))
        model.addNotice = nil
        model.duplicateSelection()
        #expect(model.store.tree.canvas.filter { $0.kind == .tabBar }.count == 2)
        #expect(model.addNotice == nil)
    }

    @Test func aTabBarPastedOntoAScreenWithOneJoinsIt() throws {
        let title = Self.generated(.title, "Feed"), first = Self.bar(Self.homeAndSearch)
        let (store, undo) = Self.store(Self.screen(layout: Self.column, [title, first]))
        let screenID = store.tree.screens[0].id
        let before = store.tree.screens[0].root
        #expect(store.add(Self.bar([Self.item("Inbox", "tray")]), to: .screen(screenID)))
        let bars = Self.bars(in: store.tree.screens[0].root)
        #expect(bars.map(\.id) == [first.id])
        #expect(Self.items(bars.first).map(\.title) == ["Home", "Search", "Inbox"])
        undo.undo()
        #expect(store.tree.screens[0].root == before)
    }

    @Test func groupingATabBarLeavesItOnTheRoot() throws {
        let title = LayerNode.leaf(.title, frame: CGRect(x: 20, y: 80, width: 228, height: 40), text: "Feed")
        let bar = Self.bar(Self.homeAndSearch, frame: CGRect(x: 20, y: 600, width: 353, height: 56))
        let (store, _) = Self.store(Self.screen(layout: .free, [title, bar]))
        let screenID = store.tree.screens[0].id
        let both = try #require(CanvasSelection([title.id, bar.id].map { .element(NodeRef(host: .screen(screenID), node: $0)) }))
        store.group(both)
        let root = store.tree.screens[0].root
        #expect(root.children.map(\.id) == [title.id, bar.id])
        #expect(root.children.last?.pin == .bottom)
        #expect(!root.children.contains { $0.kind == .group })
    }

    // MARK: - A foreign Tabs

    @Test func aForeignTabsGivesItsFirstTabAndATabBar() throws {
        func imported(_ titles: [String]) throws -> (root: LayerNode, said: [String]) {
            let tabs = titles.enumerated().map { #"{"title":"\#($0.element)","child":"tab_\#($0.offset)"}"# }.joined(separator: ",")
            let contents = titles.indices.map { #"{"id":"tab_\#($0)","component":"Text","text":"Tab \#($0)"}"# }.joined(separator: ",")
            let json = """
                [{"version":"1.0","createSurface":{"surfaceId":"s","catalogId":"\(LayerCatalog.basicID)"}},
                 {"version":"1.0","updateComponents":{"surfaceId":"s","components":[
                   {"id":"root","component":"Column","children":["tabs"]},
                   {"id":"tabs","component":"Tabs","tabs":[\(tabs)]},\(contents)]}}]
                """
            let result = A2UIImporter.importJSON(Data(json.utf8))
            let root = try #require(result.screens.first?.root)
            return (root, result.diagnostics.filter { $0.reason == .nearestKind && $0.componentID == "tabs" }.map(\.message))
        }

        let (root, said) = try imported(["Home", "Search"])
        #expect(root.children.map(\.kind) == [.text, .tabBar])
        #expect(root.children.first?.content.text == "Tab 0")
        let bar = try #require(root.children.last)
        #expect(Self.items(bar) == Self.homeAndSearch)
        #expect(bar.content.value(of: ElementKind.tabBar.spec.property(.selection)!) == .number(0))
        #expect(bar.pin == .bottom)
        #expect(said == ["Layer has no tabs, so the first tab's content is imported, with a tab bar of the tabs' titles."])

        let (seven, saidOfSeven) = try imported(["A", "B", "C", "D", "E", "F", "G"])
        #expect(Self.items(seven.children.last).map(\.title) == ["A", "B", "C", "D", "E"])
        #expect(Self.items(seven.children.last).allSatisfy { $0.symbol == "circle" })
        #expect(saidOfSeven == ["Layer has no tabs, so the first tab's content is imported, with a tab bar of the tabs' titles."
            + " A tab bar holds five, so the rest are left out."])
    }
}
