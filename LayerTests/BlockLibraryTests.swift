import CoreGraphics
import Foundation
@testable import Layer
import Testing

@MainActor
@Suite struct BlockLibraryTests {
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

    @Test func theComponentsTabListsTheBlocksLast() throws {
        let components = AssetLibrary.matching("", in: .components)
        let blocks = components.filter { if case .block = $0.content { true } else { false } }
        #expect(blocks.map(\.name) == ["Image Gallery", "Profile Header", "List Section", "Stat Row", "Empty State", "Bottom Action Bar",
                                       "Search Header", "Carousel", "Hero", "Feature List"])
        #expect(blocks.allSatisfy { $0.section == "Blocks" })
        #expect(Array(components.suffix(blocks.count)).map(\.id) == blocks.map(\.id))
        let gallery = try #require(AssetLibrary.asset(id: "block:imageGallery"))
        #expect(gallery.tab == .components)
        #expect(AssetLibrary.matching("gallery", in: .components).first?.id == "block:imageGallery")
        #expect(AssetLibrary.matching("stats", in: .components).first?.id == "block:statRow")
        #expect(AssetLibrary.matching("carousel", in: .components).first?.id == "block:carousel")
        #expect(AssetLibrary.matching("hero", in: .components).contains { $0.id == "block:hero" })
        #expect(AssetLibrary.matching("features", in: .components).first?.id == "block:featureList")
        #expect(AssetLibrary.matching("search header", in: .components).first?.id == "block:searchHeader")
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

    @Test func thePanelShowsABlocksLivePropertiesOnly() {
        func controls(_ node: LayerNode) -> [BlockControl] { node.liveBlockProperties().compactMap(BlockControl.init) }
        #expect(controls(LayerNode.block(Catalogue.imageGallery))
            == [.stepper(label: "Columns", range: 2...4), .stepper(label: "Images", range: 1...24)])
        #expect(controls(LayerNode.block(Catalogue.statRow)) == [.stepper(label: "Stats", range: 2...4)])
        #expect(controls(LayerNode.block(Catalogue.carousel)) == [.stepper(label: "Cards", range: 2...8)])
        #expect(controls(LayerNode.block(Catalogue.featureList)) == [.stepper(label: "Features", range: 2...6)])
        for block in [Catalogue.profileHeader, Catalogue.emptyState, Catalogue.bottomActionBar, Catalogue.searchHeader, Catalogue.hero] {
            #expect(controls(LayerNode.block(block)).isEmpty, "\(block.id)")
        }
        var column = LayerNode.block(Catalogue.imageGallery)
        column.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 8))
        #expect(controls(column).isEmpty)
        #expect(controls(LayerNode.standard(.image)).isEmpty)
    }

    @Test func eachNewBlockDropsFromTheLibraryOntoAColumn() throws {
        for id in ["searchHeader", "carousel", "hero", "featureList"] {
            let (model, column, _) = Self.board()
            model.addAsset(try #require(AssetLibrary.asset(id: "block:\(id)")), at: CGPoint(x: 300, y: 700))
            let placed = try #require(try Self.root(column, in: model).children.first { $0.block != nil }, "\(id)")
            #expect(placed.block?.id == id)
            #expect(placed.frame.width == 353 && placed.frame.height > 30, "\(id): \(placed.frame)")
        }
    }

    @Test func aCarouselsCardsComeAndGoFromThePanelAsOneStep() async throws {
        let (model, column, _) = Self.board()
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.store.undoManager = undo
        model.addBlock("carousel", at: CGPoint(x: 300, y: 700))
        let carousel = try #require(try Self.root(column, in: model).children.first { $0.block != nil })
        model.setBlockProperty(.count, to: .number(6), of: carousel.id)
        await model.waitForAdjustmentPause()
        let row = try #require(model.store.node(carousel.id)?.children[1])
        #expect(row.children.count == 6 && row.children.allSatisfy { $0.kind == .card })
        #expect(row.children[5].frame.minX > 353)
        undo.undo()
        #expect(model.store.node(carousel.id)?.children[1].children.count == 4)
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
