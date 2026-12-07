import CoreGraphics
import Foundation
@testable import Layer
import Testing

@MainActor
@Suite struct BlockPlacementTests {
    private static let profile = """
        avatar
        title: Emma Carter
        body: UX designer in San Francisco.
        row: button: Follow | button: Message [bordered]
        """

    private static func board(_ outline: String = Self.profile, free: Bool = false)
        -> (model: AppModel, screen: TreeScreen.ID) {
        let model = AppModel(document: LayerDocument())
        model.phoneLine = PhoneLine()
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.store.undoManager = undo
        var root = Outline.parse(outline, isComplete: true)
        if free {
            root = LayerNode(kind: .group)
            root.layout = .free
            var title = LayerNode.standard(.title)
            title.frame.origin = CGPoint(x: 20, y: 80)
            root.children = [title]
        }
        let screen = TreeScreen(name: "Profile", origin: .zero, scale: 1, deviceID: nil, root: root)
        let id = model.store.addLaidOutScreens([screen])[0]
        return (model, id)
    }

    private static func voice(_ model: AppModel) -> (box: VoiceToolbox, handles: VoiceHandles) {
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: model, handles: handles)
        return (VoiceToolbox(model: model, handles: handles), handles)
    }

    private static func root(_ id: TreeScreen.ID, in model: AppModel) throws -> LayerNode {
        try #require(model.store.tree.screens.first { $0.id == id }?.root)
    }

    private static func blocks(in node: LayerNode) -> [LayerNode] {
        (node.block != nil ? [node] : []) + node.children.flatMap(blocks)
    }

    private static func grid(_ node: LayerNode) -> LayerNode.Grid? {
        if case .grid(let grid) = node.resolvedLayout { grid } else { nil }
    }

    @Test func anImageGalleryBelowTheProfileIsAFullWidthGridOfSquaresInOneCall() throws {
        let (model, screen) = Self.board()
        let (box, handles) = Self.voice(model)
        let bio = try #require(try Self.root(screen, in: model).leaves.first { $0.kind == .body })
        let before = try Self.root(screen, in: model).leaves.count
        let undo = try #require(model.store.undoManager)
        undo.removeAllActions()

        let said = box.addElement(screen: handles.handle(forScreen: screen), kind: "image gallery", text: nil, look: nil,
                                  relation: "below", target: handles.handle(forNode: bio.id))
        #expect(said.hasPrefix("Added an image gallery"), "\(said)")
        #expect(box.lines.count == 1)

        let root = try Self.root(screen, in: model)
        let gallery = try #require(Self.blocks(in: root).first)
        #expect(gallery.block?.id == "imageGallery")
        #expect(Self.grid(gallery)?.columns == 3)
        #expect(gallery.children.count == 6 && gallery.children.allSatisfy { $0.kind == .image })
        #expect(root.leaves.count == before + 6)
        #expect(gallery.frame.width == 353)
        let side = gallery.children[0].frame.width
        #expect(abs(side - (353 - 16) / 3) < 1)
        for image in gallery.children {
            #expect(abs(image.frame.width - side) <= 1 && abs(image.frame.height - image.frame.width) <= 1, "\(image.frame)")
        }
        #expect(abs(gallery.children.map(\.frame.maxX).max()! - gallery.frame.width) <= 0.5)
        #expect(Set(gallery.children.map(\.frame.minY)).count == 2)
        #expect(Set(gallery.children.map(\.frame.minX)).count == 3)
        let section = try #require(root.children.first)
        let bioIndex = try #require(section.children.firstIndex { $0.id == bio.id })
        #expect(section.children.firstIndex { $0.id == gallery.id }.map { $0 > bioIndex } == true)

        undo.undo()
        #expect(Self.blocks(in: try Self.root(screen, in: model)).isEmpty)
        #expect(try Self.root(screen, in: model).leaves.count == before)
        #expect(!undo.canUndo)
    }

    @Test func aBlocksPropertiesComeAsLookWords() throws {
        let (model, screen) = Self.board()
        let (box, handles) = Self.voice(model)
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "gallery", text: nil, look: "2 columns, 8",
                           relation: nil, target: nil)
        let gallery = try #require(Self.blocks(in: try Self.root(screen, in: model)).first)
        #expect(Self.grid(gallery)?.columns == 2 && gallery.children.count == 8)
        #expect(gallery.content[.columns] == .number(2) && gallery.content[.count] == .number(8))
    }

    @Test func aBlockBesideSomethingInARowGoesInTheColumnAfterTheRow() throws {
        let (model, screen) = Self.board()
        let (box, handles) = Self.voice(model)
        let follow = try #require(try Self.root(screen, in: model).leaves.first { $0.kind == .button })
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "stat row", text: nil, look: nil,
                           relation: "below", target: handles.handle(forNode: follow.id))
        let root = try Self.root(screen, in: model)
        let section = try #require(root.children.first)
        #expect(section.children.last?.block?.id == "statRow")
        #expect(section.children.last?.frame.width == 353)
    }

    @Test func aBlockBesideSomethingInABlockGoesBesideTheBlock() throws {
        let (model, screen) = Self.board()
        let (box, handles) = Self.voice(model)
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "list section", text: nil, look: nil,
                           relation: nil, target: nil)
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "stat row", text: nil, look: nil,
                           relation: nil, target: nil)
        _ = CanvasPicture.capture(from: model, handles: handles)
        var root = try Self.root(screen, in: model)
        let privacy = try #require(root.leaves.first { $0.content.text == "Privacy" })
        let followers = try #require(root.leaves.first { $0.content.text == "Followers" })

        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "image gallery", text: nil, look: "2",
                           relation: "below", target: handles.handle(forNode: privacy.id))
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "image gallery", text: nil, look: "4",
                           relation: "below", target: handles.handle(forNode: followers.id))
        #expect(box.failures.isEmpty, "\(box.failures)")
        root = try Self.root(screen, in: model)
        #expect(root.children.compactMap { $0.block?.id } == ["listSection", "imageGallery", "statRow", "imageGallery"])
        let galleries = root.children.filter { $0.block?.id == "imageGallery" }
        #expect(galleries.map(\.children.count) == [2, 4])
        let section = try #require(root.children.first { $0.block?.id == "listSection" })
        #expect(Self.blocks(in: section).count == 1)
        #expect(section.children.last?.children.map(\.kind) == [.listRow, .divider, .listRow, .divider, .listRow])
        let stats = try #require(root.children.first { $0.block?.id == "statRow" })
        #expect(Self.blocks(in: stats).count == 1)
        #expect(stats.children.map(\.children.count) == [2, 2, 2])
    }

    @Test func blocksThatStandOnTheScreenAreItsOwnChildren() throws {
        let (model, screen) = Self.board()
        let (box, handles) = Self.voice(model)
        let bio = try #require(try Self.root(screen, in: model).leaves.first { $0.kind == .body })
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "bottom action bar", text: "Save", look: "secondary",
                           relation: "below", target: handles.handle(forNode: bio.id))
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "empty state", text: nil, look: "no action",
                           relation: "below", target: handles.handle(forNode: bio.id))
        let root = try Self.root(screen, in: model)
        let bar = try #require(root.children.first { $0.block?.id == "bottomActionBar" })
        #expect(bar.pin == .bottom)
        #expect(bar.children.map(\.content.buttonLook) == [nil, .plain])
        #expect(bar.leaves.first?.content.text == "Save")
        let empty = try #require(root.children.first { $0.block?.id == "emptyState" })
        #expect(empty.pin == nil && empty.children.count == 3)
        let section = try #require(root.children.first)
        #expect(empty.frame.minY > section.frame.maxY)
        #expect(empty.frame.maxY + 24 >= bar.frame.minY - 1)
        #expect(empty.frame.height > 200)
    }

    @Test func aBlockOnAFreeScreenGoesBelowWhatIsThereAcrossTheScreen() throws {
        let (model, screen) = Self.board(free: true)
        let (box, handles) = Self.voice(model)
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "profile header", text: nil, look: "no actions",
                           relation: nil, target: nil)
        let root = try Self.root(screen, in: model)
        let header = try #require(Self.blocks(in: root).first)
        #expect(header.frame.minX == 20 && header.frame.width == 353)
        #expect(header.frame.minY >= 120)
        #expect(header.frame.height > 88)
        #expect(header.children.count == 3)
    }

    @Test func anUnknownKindStillRefusesWithTheKindsAndBlocks() {
        let (model, screen) = Self.board()
        let (box, handles) = Self.voice(model)
        let said = box.addElement(screen: handles.handle(forScreen: screen), kind: "spaceship", text: nil, look: nil,
                                  relation: nil, target: nil)
        #expect(said.hasPrefix("I can't add “spaceship”."))
        #expect(said.contains("image gallery"))
    }

    private static func set(_ node: inout LayerNode, _ key: PropertyKey, to value: PropertyValue) -> Bool {
        node.setBlockProperty(key, to: value)
    }

    @Test func aGallerysColumnsChangeItsGrid() throws {
        var gallery = LayerNode.block(Catalogue.imageGallery)
        #expect(Self.set(&gallery, .columns, to: .number(2)))
        #expect(Self.grid(gallery)?.columns == 2 && gallery.children.count == 6)
        #expect(gallery.content[.columns] == .number(2))
        #expect(!Self.set(&gallery, .aspect, to: .text("4:3")), "not live")
    }

    @Test func aGallerysCountAddsAndRemovesAtTheEndKeepingWhatWasChanged() throws {
        var gallery = LayerNode.block(Catalogue.imageGallery)
        let first = gallery.children.map(\.id)
        #expect(Self.set(&gallery, .count, to: .number(8)))
        #expect(gallery.children.count == 8 && Array(gallery.children.prefix(6).map(\.id)) == first)

        gallery.children[7].content.imageID = UUID()
        gallery.children[4].name = "Kept"
        let changed = [gallery.children[7].id, gallery.children[4].id]
        #expect(Self.set(&gallery, .count, to: .number(4)))
        #expect(gallery.children.count == 4)
        #expect(Set(changed).isSubset(of: Set(gallery.children.map(\.id))))
        #expect(gallery.content[.count] == .number(4))

        for index in gallery.children.indices { gallery.children[index].style.hasShadow = true }
        gallery.children[0].style.hasShadow = false
        #expect(Self.set(&gallery, .count, to: .number(1)))
        #expect(gallery.children.count == 3)
        #expect(gallery.content[.count] == .number(3))
    }

    @Test func aCarouselsCountAddsAndRemovesCardsAtTheEndKeepingWhatWasChanged() throws {
        var carousel = LayerNode.block(Catalogue.carousel, setting: [.header: .text("Picks")])
        let first = carousel.children[1].children.map(\.id)
        #expect(Self.set(&carousel, .count, to: .number(6)))
        #expect(carousel.children[0].writtenWords == "Picks")
        #expect(carousel.children[1].children.count == 6 && Array(carousel.children[1].children.prefix(4).map(\.id)) == first)
        #expect(carousel.children[1].children.allSatisfy { $0.kind == .card && $0.frame.width == 220 })

        carousel.children[1].children[5].children[1].content.text = "Kept"
        let kept = carousel.children[1].children[5].id
        #expect(Self.set(&carousel, .count, to: .number(2)))
        #expect(carousel.children[1].children.map(\.id) == [first[0], kept])
        #expect(carousel.children[1].children.last?.children[1].writtenWords == "Kept")
        #expect(carousel.children[1].children.count == 2 && carousel.content[.count] == .number(2))
        #expect(!Self.set(&carousel, .aspect, to: .text("square")), "not live")
    }

    @Test func aFeatureListsCountAddsAndRemovesRowsAtTheEnd() throws {
        var list = LayerNode.block(Catalogue.featureList)
        let first = list.children.map(\.id)
        #expect(Self.set(&list, .count, to: .number(5)))
        #expect(list.children.count == 5 && Array(list.children.prefix(3).map(\.id)) == first)
        #expect(list.children[4].leaves.map(\.writtenWords) == ["bell", "Gentle reminders", "A nudge at the time you choose."])
        list.children[1].children[0].content.symbol = "star"
        #expect(Self.set(&list, .count, to: .number(2)))
        #expect(list.children.map(\.id) == Array(first.prefix(2)))
        #expect(list.children[1].children[0].content.symbol == "star")
    }

    @Test func aLayoutSetByHandStaysWhenAnotherPropertyChanges() throws {
        let byHand = LayerNode.Alignment(horizontal: .end, vertical: .center)
        var gallery = LayerNode.block(Catalogue.imageGallery)
        gallery.layout = .grid(LayerNode.Grid(columns: 4, columnSpacing: 12, rowSpacing: 20, alignment: byHand))
        #expect(Self.set(&gallery, .count, to: .number(8)))
        #expect(gallery.children.count == 8)
        #expect(Self.grid(gallery) == LayerNode.Grid(columns: 4, columnSpacing: 12, rowSpacing: 20, alignment: byHand))
        #expect(Self.set(&gallery, .columns, to: .number(2)))
        #expect(Self.grid(gallery) == LayerNode.Grid(columns: 2, columnSpacing: 12, rowSpacing: 20, alignment: byHand))
        var row = LayerNode.block(Catalogue.statRow)
        row.layout = .grid(LayerNode.Grid(columns: 3, columnSpacing: 24, rowSpacing: 4, alignment: byHand))
        #expect(Self.set(&row, .count, to: .number(4)))
        #expect(Self.grid(row) == LayerNode.Grid(columns: 4, columnSpacing: 24, rowSpacing: 4, alignment: byHand))
    }

    @Test func aStatRowsCountIsItsColumns() throws {
        var row = LayerNode.block(Catalogue.statRow)
        #expect(Self.set(&row, .count, to: .number(4)))
        #expect(Self.grid(row)?.columns == 4 && row.children.count == 4)
        #expect(row.children[3].leaves.map(\.content.text) == ["56", "Likes"])
        #expect(Self.set(&row, .count, to: .number(2)))
        #expect(Self.grid(row)?.columns == 2 && row.children.count == 2)
    }

    @Test func liveChangesNoLongerApplyOnceTheLayoutIsNoLongerTheBlocks() {
        var gallery = LayerNode.block(Catalogue.imageGallery)
        #expect(gallery.liveBlockProperties().map(\.spec.key) == [.columns, .count])
        gallery.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 8))
        #expect(gallery.liveBlockProperties().isEmpty)
        #expect(!Self.set(&gallery, .count, to: .number(2)))
        #expect(gallery.children.count == 6)
        #expect(LayerNode.block(Catalogue.profileHeader).liveBlockProperties().isEmpty)
    }

    @Test func aLiveChangeOnTheCanvasIsOneStepThatLaysOut() throws {
        let (model, screen) = Self.board()
        let (box, handles) = Self.voice(model)
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "image gallery", text: nil, look: nil,
                           relation: nil, target: nil)
        let gallery = try #require(Self.blocks(in: try Self.root(screen, in: model)).first)
        let undo = try #require(model.store.undoManager)
        undo.removeAllActions()
        #expect(model.store.setBlockProperty(.columns, to: .number(4), of: gallery.id))
        let now = try #require(model.store.node(gallery.id))
        #expect(Self.grid(now)?.columns == 4)
        #expect(abs(now.children[0].frame.width - (353 - 24) / 4) < 1)
        undo.undo()
        #expect(model.store.node(gallery.id).flatMap(Self.grid)?.columns == 3)
        #expect(!undo.canUndo)
    }

    @Test func ungroupingABlockLeavesOrdinaryNodesAndNoMark() throws {
        let (model, screen) = Self.board()
        let (box, handles) = Self.voice(model)
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "image gallery", text: nil, look: nil,
                           relation: nil, target: nil)
        let gallery = try #require(Self.blocks(in: try Self.root(screen, in: model)).first)
        model.selection = .element(NodeRef(host: .screen(screen), node: gallery.id))
        model.ungroupSelection()
        let root = try Self.root(screen, in: model)
        #expect(Self.blocks(in: root).isEmpty)
        #expect(root.leaves.filter { $0.kind == .image }.count == 6)
    }
}
