import CoreGraphics
import Foundation
import Testing
@testable import Layer

// Blocks in the Library and the Format panel (spec §11): a Blocks section lists them; dropping one places it with its
// defaults where it lands in a column, centred on a free screen, pinned when it pins itself, or loose off every screen;
// the panel shows a block's live properties, which change it as one run of the panel's changes.

@MainActor
@Suite struct BlockLibraryTests {
    /// A model with a column screen at (100, 0) holding two sections, and a free screen at (700, 0), at zoom 1.
    private static func board() -> (model: AppModel, column: TreeScreen.ID, free: TreeScreen.ID) {
        let model = AppModel(document: LayerDocument())
        model.phoneLine = PhoneLine()
        model.canvasSize = CGSize(width: 600, height: 800)
        model.viewport = Viewport(offset: .zero, scale: 1)
        let root = Outline.parse("title: First\nbody: One\n\ntitle: Second\nbody: Two", isComplete: true)
        let column = TreeScreen(name: "Column", origin: CGPoint(x: 100, y: 0), scale: 1, deviceID: nil, root: root)
        var free = TreeScreen(name: "Free", origin: CGPoint(x: 700, y: 0), scale: 1, deviceID: nil)
        free.root.layout = .free
        let ids = model.store.addLaidOutScreens([column, free])
        return (model, ids[0], ids[1])
    }

    private static func root(_ id: TreeScreen.ID, in model: AppModel) throws -> LayerNode {
        try #require(model.store.tree.screens.first { $0.id == id }?.root)
    }

    // MARK: - The Library

    @Test func theComponentsTabListsTheBlocksLast() throws {
        let components = AssetLibrary.matching("", in: .components)
        let blocks = components.filter { if case .block = $0.content { true } else { false } }
        #expect(blocks.map(\.name) == ["Image Gallery", "Profile Header", "List Section", "Stat Row", "Empty State", "Bottom Action Bar"])
        #expect(blocks.allSatisfy { $0.section == "Blocks" })
        #expect(Array(components.suffix(blocks.count)).map(\.id) == blocks.map(\.id))
        let gallery = try #require(AssetLibrary.asset(id: "block:imageGallery"))
        #expect(gallery.tab == .components)
        #expect(AssetLibrary.matching("gallery", in: .components).first?.id == "block:imageGallery")
        #expect(AssetLibrary.matching("stats", in: .components).first?.id == "block:statRow")
    }

    @Test func aBlockDroppedOnAColumnGoesWhereItLands() throws {
        let (model, column, _) = Self.board()
        let sections = try Self.root(column, in: model).children
        try #require(sections.count == 2)
        let between = (sections[0].frame.maxY + sections[1].frame.minY) / 2
        model.addAsset(try #require(AssetLibrary.asset(id: "block:imageGallery")), at: CGPoint(x: 300, y: between))
        let root = try Self.root(column, in: model)
        #expect(root.children.map { $0.block?.id } == [nil, "imageGallery", nil])
        #expect(root.children[1].frame.width == 353)
        #expect(root.children[1].children.count == 6)
        if case .element(let ref)? = model.selection { #expect(ref.node == root.children[1].id) } else { Issue.record("selected") }
    }

    /// What is hidden above where it lands doesn't move it: it goes after the last shown child above it.
    @Test func aBlockDroppedBelowAHiddenChildGoesWhereItLands() throws {
        let (model, column, _) = Self.board()
        var hidden = LayerNode.standard(.title)
        hidden.isHidden = true
        #expect(model.store.add(hidden, to: .screen(column), at: 0))
        let sections = try Self.root(column, in: model).children.filter { !$0.isHidden }
        try #require(sections.count == 2)
        let between = (sections[0].frame.maxY + sections[1].frame.minY) / 2
        model.addAsset(try #require(AssetLibrary.asset(id: "block:imageGallery")), at: CGPoint(x: 300, y: between))
        let root = try Self.root(column, in: model)
        #expect(root.children.map(\.id) == [hidden.id, sections[0].id, root.children[2].id, sections[1].id])
        #expect(root.children[2].block?.id == "imageGallery")
    }

    @Test func aBottomActionBarDroppedPinsItself() throws {
        let (model, column, _) = Self.board()
        model.addAsset(try #require(AssetLibrary.asset(id: "block:bottomActionBar")), at: CGPoint(x: 300, y: 40))
        let root = try Self.root(column, in: model)
        let bar = try #require(root.children.last)
        #expect(bar.block?.id == "bottomActionBar" && bar.pin == .bottom)
        #expect(bar.frame.maxY > 700)
    }

    @Test func aBlockDroppedOnAFreeScreenGoesAcrossItWhereItLands() throws {
        let (model, _, free) = Self.board()
        model.addAsset(try #require(AssetLibrary.asset(id: "block:statRow")), at: CGPoint(x: 900, y: 400))
        let row = try #require(try Self.root(free, in: model).children.first)
        #expect(row.block?.id == "statRow")
        #expect(row.frame.minX == 20 && row.frame.width == 353)
        #expect(row.frame.minY == 400)
        #expect(row.frame.height > 30)
    }

    @Test func aBlockDroppedOffEveryScreenIsLoose() throws {
        let (model, _, _) = Self.board()
        model.addAsset(try #require(AssetLibrary.asset(id: "block:profileHeader")), at: CGPoint(x: 1400, y: 300))
        let loose = try #require(model.store.tree.canvas.last)
        #expect(loose.block?.id == "profileHeader")
        #expect(loose.children.count == 4)
    }

    // MARK: - The Format panel

    @Test func thePanelShowsABlocksLivePropertiesOnly() {
        func controls(_ node: LayerNode) -> [BlockControl] { node.liveBlockProperties().compactMap(BlockControl.init) }
        #expect(controls(LayerNode.block(Catalogue.imageGallery))
            == [.stepper(label: "Columns", range: 2...4), .stepper(label: "Images", range: 1...24)])
        #expect(controls(LayerNode.block(Catalogue.statRow)) == [.stepper(label: "Stats", range: 2...4)])
        for block in [Catalogue.profileHeader, Catalogue.emptyState, Catalogue.bottomActionBar] {
            #expect(controls(LayerNode.block(block)).isEmpty, "\(block.id)")
        }
        var column = LayerNode.block(Catalogue.imageGallery)
        column.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 8))
        #expect(controls(column).isEmpty)
        #expect(controls(LayerNode.standard(.image)).isEmpty)
    }

    @Test func thePanelsChangeIsTheBlocksAndUndoesAsOne() async throws {
        let (model, column, _) = Self.board()
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.store.undoManager = undo
        model.addBlock("imageGallery", at: CGPoint(x: 300, y: 700))
        let gallery = try #require(try Self.root(column, in: model).children.first { $0.block != nil })
        model.setBlockProperty(.count, to: .number(9), of: gallery.id)
        model.setBlockProperty(.columns, to: .number(4), of: gallery.id)
        await model.waitForAdjustmentPause()
        let now = try #require(model.store.node(gallery.id))
        #expect(now.children.count == 9)
        if case .grid(let grid) = now.resolvedLayout { #expect(grid.columns == 4) } else { Issue.record("a grid") }
        undo.undo()
        #expect(model.store.node(gallery.id)?.children.count == 6)
    }
}
