import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Layer

@Suite("The asset library")
struct AssetLibraryTests {
    @Test func macFindsTheIconAndTheWireframes() {
        let groups = AssetLibrary.searchEverywhere("mac")
        #expect(groups.contains { $0.tab == .icons && !$0.assets.isEmpty })
        #expect(groups.contains { $0.tab == .wireframes && !$0.assets.isEmpty })
        #expect(groups.allSatisfy { !$0.assets.isEmpty })
    }

    @Test func groupsAreOrderedByTheirStrongestMatch() {
        // "toggle" is a component by name, and only a term elsewhere.
        #expect(AssetLibrary.searchEverywhere("toggle").first?.tab == .components)
    }

    @Test func aSentenceWithNoMatchOffersAScreen() {
        #expect(AssetLibrary.searchEverywhere("a checkout screen with apple pay and a summary").isEmpty)
        #expect(AssetLibrary.offersGeneration(for: "a checkout screen with apple pay and a summary"))
        #expect(!AssetLibrary.offersGeneration(for: "   "))
    }

    @Test func aSymbolNameIsAMatchNotAScreen() {
        #expect(AssetLibrary.searchEverywhere("cloud.sun.rain").first?.tab == .icons)
        #expect(!AssetLibrary.offersGeneration(for: "cloud.sun.rain"))
    }

    @Test func everyTabHasThingsAndEveryIDLeadsBackToItsAsset() {
        for tab in AssetTab.allCases {
            #expect(!AssetLibrary.matching("", in: tab).isEmpty, "\(tab) is empty")
        }
        #expect(Set(AssetLibrary.all.map(\.id)).count == AssetLibrary.all.count, "two assets share an id")
        for asset in AssetLibrary.all {
            #expect(AssetLibrary.asset(id: asset.id) == asset)
        }
        #expect(AssetLibrary.asset(id: "nothing:at all") == nil)
        #expect(AssetLibrary.asset(id: "Hello there") == nil, "text dropped from another app isn't an asset")
    }

    @Test func everyComponentAndTemplateCanBeMade() {
        for component in AssetLibrary.components {
            #expect(AssetLibrary.element(forComponent: component.id)?.kind == component.kind)
        }
        for template in AssetLibrary.templates {
            #expect((AssetLibrary.template(named: template.name)?.leafCount ?? 0) >= 4, "\(template.name)")
        }
    }

    @Test func searchFindsThingsByWhatTheyAreFor() {
        func names(_ search: String, _ tab: AssetTab) -> [String] { AssetLibrary.matching(search, in: tab).map(\.name) }
        #expect(names("heart fill", .icons) == ["heart.fill"])
        #expect(names("settings", .icons).first == "gearshape", "a gear is what “settings” means")
        #expect(names("delete", .icons).contains("trash"))
        #expect(names("arr", .shapes).contains("Arrow Right"), "a word is found from its start")
        #expect(names("circle", .shapes).first == "Circle")
        #expect(names("search", .components).first == "Search Field")
        #expect(names("login", .wireframes) == ["Sign In"])
        #expect(names("ipad", .wireframes).first == "iPad")
        #expect(names("zzzz", .icons).isEmpty)
        #expect(Set(names("laptop", .wireframes)) == ["MacBook Air 13″", "MacBook Pro 16″", "iMac 24″"])
        #expect(names("imac", .wireframes) == ["iMac 24″"])
    }

    @Test func aSearchGoesToTheTabWithTheStrongestMatch() {
        #expect(AssetLibrary.bestTab(for: "toggle") == .components, "the component, not the settings screen with toggles on it")
        #expect(AssetLibrary.bestTab(for: "tog") == .components, "and so as it is being typed")
        #expect(AssetLibrary.bestTab(for: "star") == .icons)
        #expect(AssetLibrary.bestTab(for: "hexagon") == .shapes)
        #expect(AssetLibrary.bestTab(for: "macbook") == .wireframes)
        #expect(AssetLibrary.bestTab(for: "cloud.sun.rain") == .icons)
        #expect(AssetLibrary.bestTab(for: "zzzz") == nil)
    }

    @Test func anySFSymbolCanBeFoundByItsExactName() {
        let name = "cloud.sun.rain"
        #expect(!SymbolCatalog.categories.flatMap(\.symbols).contains(name), "pick a symbol the catalogue doesn't have")
        #expect(AssetLibrary.matching(name, in: .icons).first?.content == .symbol(name))
        #expect(AssetLibrary.asset(id: "symbol:\(name)")?.name == name)
        #expect(AssetLibrary.customSymbol("not.a.real.symbol.at.all") == nil)
    }

    /// Return in the search field places the best match; with nothing found it writes the
    /// screen the words describe, but not while one is being written already.
    @Test func returnPlacesTheFirstResultWhenThereAreMatches() throws {
        let first = try #require(AssetLibrary.searchEverywhere("toggle").first?.assets.first)
        #expect(AssetLibrary.submitAction(for: "toggle", firstResult: first, canGenerate: true, isGenerating: false) == .place(first))
        // Placing doesn't wait on a generation.
        #expect(AssetLibrary.submitAction(for: "toggle", firstResult: first, canGenerate: true, isGenerating: true) == .place(first))
    }

    @Test func returnGeneratesWhenNothingMatches() {
        let search = "  a checkout page with saved cards "
        #expect(AssetLibrary.searchEverywhere(search).isEmpty)
        #expect(AssetLibrary.submitAction(for: search, firstResult: nil, canGenerate: true, isGenerating: false) == .generate("a checkout page with saved cards"))
        // Where the library can't write a screen, Return does nothing.
        #expect(AssetLibrary.submitAction(for: search, firstResult: nil, canGenerate: false, isGenerating: false) == .nothing)
        // Nor with nothing searched.
        #expect(AssetLibrary.submitAction(for: "   ", firstResult: nil, canGenerate: true, isGenerating: false) == .nothing)
    }

    @Test func returnDoesNothingWhileAScreenIsBeingWritten() {
        #expect(AssetLibrary.submitAction(for: "a checkout page with saved cards", firstResult: nil, canGenerate: true, isGenerating: true) == .nothing)
    }

    @Test func clearingTheSearchReturnsToTheTabThatWasOpen() {
        #expect(AssetLibrary.listing(for: "", openTab: .shapes) == .tab(.shapes))
        // A search lists every tab's finds, whichever tab its best match is in…
        #expect(AssetLibrary.bestTab(for: "mac") != .shapes)
        #expect(AssetLibrary.listing(for: "mac", openTab: .shapes) == .searchResults)
        // …and cleared, or left with only spaces, the tab that was open is back.
        #expect(AssetLibrary.listing(for: "  ", openTab: .shapes) == .tab(.shapes))
    }

    @Test func recentlyUsedThingsLeadAndArentRepeated() throws {
        let suite = "AssetLibraryTests-\(#function)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let star = try #require(AssetLibrary.asset(id: "symbol:star"))
        let button = try #require(AssetLibrary.asset(id: "component:button"))
        AssetLibrary.noteUsed(star, in: defaults)
        AssetLibrary.noteUsed(button, in: defaults)
        AssetLibrary.noteUsed(star, in: defaults)
        #expect(AssetLibrary.recentIDs(from: defaults.string(forKey: AssetLibrary.recentsKey) ?? "") == [star.id, button.id])
    }
}

@Suite("Putting library things on the canvas")
@MainActor
struct AddingAssetsTests {
    private func makeModel() -> AppModel {
        let model = AppModel(document: LayerDocument())
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.store.undoManager = undo
        model.canvasSize = CGSize(width: 1210, height: 834)
        model.viewport = Viewport(offset: .zero, scale: 1)
        return model
    }

    @Test func aDroppedShapeLandsWhereItWasDropped() throws {
        let model = makeModel()
        let arrow = try #require(AssetLibrary.asset(id: "shape:arrowRight:line"))
        model.addAsset(arrow, at: CGPoint(x: 300, y: 200))
        let added = try #require(model.selectedNode)
        #expect(added.ref.host == .canvas)
        #expect(added.node.kind == .shape)
        #expect(added.node.content.shape == .arrowRight)
        #expect(added.node.content.isOn == false, "an outline isn't filled")
        let frame = try #require(model.store.tree.canvas.first.flatMap { model.store.canvasRect(of: $0.id) })
        #expect(abs(frame.midX - 300) <= 1 && abs(frame.midY - 200) <= 1)
    }

    @Test func aComponentDroppedOnAScreenJoinsItInsideItsEdges() throws {
        let model = makeModel()
        let screen = try #require(model.store.addScreen(.iPhone, at: Placement(origin: CGPoint(x: 100, y: 0), scale: 1))).id
        let button = try #require(AssetLibrary.asset(id: "component:button"))
        // Dropped near the screen's right edge: a full-width button can't sit centred there.
        model.addAsset(button, at: CGPoint(x: 470, y: 400))
        let added = try #require(model.selectedNode)
        #expect(added.ref.host == .screen(screen))
        #expect(added.frame.minX >= 0 && added.frame.maxX <= DeviceFrame.iPhone.size.width)
    }

    /// A text, a sticky note, a component, a symbol, a shape or a picture the design has no room for says why, as a
    /// refused screen does, and opens nothing for typing: the text selected before is left as it was, not opened in its
    /// place (plan 6 final review B, M6).
    @Test func aThingRefusedAtTheCapSaysWhyAndOpensNothing() throws {
        let model = makeModel()
        let store = model.store
        let words = LayerNode.leaf(.text, frame: CGRect(x: 20, y: 100, width: 120, height: 24), text: "Hello")
        let screen = store.addFreeScreen([words], name: "Login")
        let room = TreeRules.maximumNodes - store.index.count - 1
        let texts = (0..<room).map { _ in LayerNode.leaf(.text, frame: CGRect(x: 20, y: 100, width: 80, height: 20), text: "Text") }
        store.addFreeScreen(texts, name: "Crowd", origin: CGPoint(x: 3_000, y: 0))
        try #require(store.index.count == TreeRules.maximumNodes)
        let selected = CanvasSelection.element(NodeRef(host: .screen(screen), node: words.id))
        model.selection = selected
        let before = store.tree
        let drawn = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 32)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 32))
        }
        let data = try #require(drawn.pngData())
        let picture = try #require(ImageImport.prepare(data))
        let adds: [(String, () -> Void)] = [
            ("text", { model.addText() }),
            ("sticky note", { model.addStickyNote() }),
            ("component", { model.addAsset(AssetLibrary.asset(id: "component:stickyNote")!) }),
            ("symbol", { model.addSymbol("heart") }),
            ("shape", { model.addAsset(AssetLibrary.asset(id: "shape:arrowRight:line")!) }),
            ("picture", { model.addImage(picture) }),
        ]
        for (name, add) in adds {
            add()
            #expect(model.addNotice == AppModel.designIsFull, "\(name)")
            #expect(!model.isEditingText, "\(name)")
            #expect(model.selection == selected, "\(name)")
            #expect(store.tree == before, "\(name)")
            model.addNotice = nil
            model.isEditingText = false
        }
        #expect(AssetLibrary.asset(id: "component:stickyNote") != nil)
    }

    @Test func aTemplateIsAWholeScreenInOneUndoStep() throws {
        let model = makeModel()
        let settings = try #require(AssetLibrary.asset(id: "template:Settings"))
        model.addAsset(settings, at: CGPoint(x: 600, y: 400))
        let screen = try #require(model.store.tree.screens.first)
        #expect(screen.name == "Settings")
        #expect(screen.root.leaves.contains { $0.kind == .toggle })
        model.store.undoManager?.undo()
        #expect(model.store.tree.screens.isEmpty)
    }

    /// A template comes in on the design's own numbers, as a generated or imported screen does; its thumbnail stays on
    /// the standard ones (final review B-m1).
    @Test func aTemplateTakesTheDesignsTokens() throws {
        let model = makeModel()
        model.store.updateCanvas { $0.tokens.rhythm = [4, 10, 20, 40] }

        model.addTemplate("Settings")

        let root = try #require(model.store.tree.screens.first?.root)
        let tokens = model.store.canvas.tokens
        guard case .stack(let screen) = root.resolvedLayout, case .stack(let section)? = root.children.first?.resolvedLayout else {
            Issue.record("the template is a column of sections")
            return
        }
        #expect(screen.spacing == tokens.spacing(nearest: 24))
        #expect(section.spacing == tokens.spacing(nearest: 12))
        #expect(screen.spacing != DesignTokens.standard.spacing(nearest: 24))
        guard case .stack(let standard)? = AssetLibrary.template(named: "Settings")?.resolvedLayout else {
            Issue.record("the standard template is a column")
            return
        }
        #expect(standard.spacing == 24)
    }

    @Test func aMacFrameHasAMenuBarsWorthOfRoomAtTheTop() throws {
        let model = makeModel()
        let iMac = try #require(AssetLibrary.asset(id: "frame:imac"))
        model.addAsset(iMac)
        let screen = try #require(model.store.tree.screens.last?.id)
        // New frames come in unselected.
        #expect(model.selection == nil)
        #expect(model.store.device(of: screen)?.family == .desktop)
        let frame = try #require(model.store.canvasFrame(ofScreen: screen))
        #expect(frame.height <= 834 - 200, "even an iMac fits in the view")
    }

    @Test func aFrameDroppedOnTheCanvasIsCentredThere() throws {
        let model = makeModel()
        let iPad = try #require(AssetLibrary.asset(id: "frame:ipad"))
        model.addAsset(iPad, at: CGPoint(x: 500, y: 420))
        let frame = try #require(model.store.tree.screens.last.flatMap { model.store.canvasFrame(ofScreen: $0.id) })
        #expect(abs(frame.midX - 500) <= 1 && abs(frame.midY - 420) <= 1)
    }
}

@Suite("Shapes")
struct ShapeTests {
    @Test func aShapeIsSavedAndOpensAgain() throws {
        var element = LayerNode.standard(.shape)
        element.content.shape = .star
        element.content.isOn = false
        let data = try JSONEncoder().encode(element)
        let opened = try JSONDecoder().decode(LayerNode.self, from: data)
        #expect(opened.content.shape == .star)
        #expect(opened.content.isOn == false)
    }

    @Test func everyPolygonStaysInsideItsFrame() {
        for kind in ShapeKind.allCases {
            for point in kind.polygon ?? [] {
                #expect((0...1).contains(point.x) && (0...1).contains(point.y), "\(kind) has \(point)")
            }
        }
    }

    @Test func shapesAreWrittenAsSwiftUI() {
        var circle = LayerNode.standard(.shape)
        circle.content.shape = .ellipse
        circle.frame = CGRect(x: 20, y: 100, width: 80, height: 80)
        var triangle = LayerNode.standard(.shape)
        triangle.content.shape = .triangle
        triangle.content.isOn = false
        triangle.frame = CGRect(x: 20, y: 300, width: 100, height: 100)

        let code = SwiftUICodeGenerator.code(forFreeScreenHolding: [circle, triangle], named: "Shapes")
        let lines = code.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(lines.contains("Ellipse()"))
        #expect(lines.contains(".frame(width: 80, height: 80)"))
        // The outline is drawn inside the frame, half the line's width in from each edge.
        #expect(lines.contains("path.addLines([CGPoint(x: 50, y: 1.5), CGPoint(x: 98.5, y: 98.5), CGPoint(x: 1.5, y: 98.5)])"))
        #expect(lines.contains { $0.hasPrefix(".stroke(") && $0.contains("lineWidth: 3") })
    }

    // MARK: Pinned before the component catalogue's recipes (plan 2, Task 1)

    @Test func theComponentsTabIsAsItWas() {
        let rows = AssetLibrary.components.map { "\($0.id) | \($0.name) | \($0.section) | \($0.keywords.joined(separator: ", ")) | \($0.kind.rawValue)" }
        #expect(rows == [
            "title | Title | Text | heading, header, headline | title",
            "body | Body Text | Text | paragraph, description, copy, subtitle | body",
            "label | Label | Text | text, caption | text",
            "button | Button | Buttons | primary, cta, action, filled | button",
            "button.bordered | Secondary Button | Buttons | bordered, outlined, outline, cancel | button",
            "button.plain | Link Button | Buttons | plain, link, text button, tertiary | button",
            "textField | Text Field | Inputs | input, field, form, email, textbox | textField",
            "searchField | Search Field | Inputs | search, find, input, field | textField",
            "pickerMenu | Picker Menu | Inputs | dropdown, menu, select, sort, popup, choose | pickerMenu",
            "toggle | Toggle | Controls | switch, on, off, setting | toggle",
            "checkbox | Checkbox | Controls | check, tick, box, agree | checkbox",
            "radio | Radio Button | Controls | option, choice, select | radio",
            "progress | Progress Bar | Controls | loading, bar, percent, meter | progress",
            "divider | Divider | Controls | separator, line, rule, hr | divider",
            "segmentedControl | Segmented Control | Controls | segments, switcher, filter, picker | segmentedControl",
            "slider | Slider | Controls | range, volume, brightness, level | slider",
            "stepper | Stepper | Controls | plus, minus, count, quantity, increment | stepper",
            "listRow | List Row | Navigation | settings, row, cell, disclosure, chevron, table | listRow",
            "tabBar | Tab Bar | Navigation | tabs, tab view, bottom navigation, navigation, dock | tabBar",
            "image | Image | Media | photo, picture, hero, banner, placeholder | image",
            "avatar | Avatar | Media | profile, user, person, photo | avatar",
            "stickyNote | Sticky Note | Notes | note, comment, annotation, post-it | stickyNote",
        ])
        #expect(AssetLibrary.matching("", in: .components).map(\.name) == [
            "Title", "Body Text", "Label", "Button", "Secondary Button", "Link Button", "Text Field", "Search Field", "Picker Menu", "Toggle",
            "Checkbox", "Radio Button", "Progress Bar", "Divider", "Segmented Control", "Slider", "Stepper", "List Row", "Tab Bar", "Image", "Avatar", "Sticky Note",
            // The blocks (spec §11), after the kinds.
            "Image Gallery", "Profile Header", "List Section", "Stat Row", "Empty State", "Bottom Action Bar",
        ])
    }

    @Test func everyComponentIsMadeAsBefore() throws {
        // id: kind, text, look, isOn, radius, size.
        let table: [(id: String, kind: ElementKind, text: String, look: ButtonLook?, isOn: Bool, radius: CGFloat?, size: CGSize)] = [
            ("title", .title, "Title", nil, true, nil, CGSize(width: 228, height: 40)),
            ("body", .body, "A short description goes here, a line or two that says what this is.", nil, true, nil,
             CGSize(width: 297, height: 44)),
            ("label", .text, "Label", nil, true, nil, CGSize(width: 200, height: 24)),
            ("button", .button, "Continue", nil, true, nil, CGSize(width: 353, height: 50)),
            ("button.bordered", .button, "Cancel", .bordered, true, nil, CGSize(width: 353, height: 50)),
            ("button.plain", .button, "Learn more", .plain, true, nil, CGSize(width: 353, height: 50)),
            ("textField", .textField, "Email", nil, true, nil, CGSize(width: 333, height: 48)),
            ("searchField", .textField, "Search", nil, true, 24, CGSize(width: 333, height: 48)),
            ("pickerMenu", .pickerMenu, "Sort by", nil, true, nil, CGSize(width: 353, height: 44)),
            ("toggle", .toggle, "", nil, true, nil, CGSize(width: 51, height: 31)),
            ("checkbox", .checkbox, "", nil, true, nil, CGSize(width: 24, height: 24)),
            ("radio", .radio, "", nil, true, nil, CGSize(width: 24, height: 24)),
            ("progress", .progress, "", nil, true, nil, CGSize(width: 333, height: 6)),
            ("divider", .divider, "", nil, true, nil, CGSize(width: 333, height: 1)),
            ("segmentedControl", .segmentedControl, "", nil, true, nil, CGSize(width: 353, height: 32)),
            ("slider", .slider, "", nil, true, nil, CGSize(width: 353, height: 28)),
            ("stepper", .stepper, "Guests", nil, true, nil, CGSize(width: 353, height: 32)),
            ("listRow", .listRow, "Notifications", nil, true, nil, CGSize(width: 353, height: 44)),
            ("tabBar", .tabBar, "", nil, true, nil, CGSize(width: 353, height: 56)),
            ("image", .image, "", nil, true, nil, CGSize(width: 333, height: 120)),
            ("avatar", .avatar, "", nil, true, nil, CGSize(width: 40, height: 40)),
            ("stickyNote", .stickyNote, "Note", nil, true, nil, CGSize(width: 150, height: 150)),
        ]
        #expect(table.map(\.id) == AssetLibrary.components.map(\.id))
        for row in table {
            let node = try #require(AssetLibrary.element(forComponent: row.id), Comment(rawValue: row.id))
            #expect(node.kind == row.kind, Comment(rawValue: row.id))
            #expect(node.content.text == row.text, Comment(rawValue: row.id))
            #expect(node.content.buttonLook == row.look, Comment(rawValue: row.id))
            #expect(node.content.isOn == row.isOn, Comment(rawValue: row.id))
            #expect(node.style.cornerRadius == row.radius, Comment(rawValue: row.id))
            #expect(node.frame.size == row.size, Comment(rawValue: row.id))
        }
    }
}
