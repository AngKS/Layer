import CoreGraphics
import Foundation
@testable import Layer
import Testing

@MainActor
@Suite struct BlockOutlineTests {
    private static func blocks(in node: LayerNode) -> [LayerNode] {
        (node.block != nil ? [node] : []) + node.children.flatMap(blocks)
    }

    private static func grid(_ node: LayerNode) -> LayerNode.Grid? {
        if case .grid(let grid) = node.resolvedLayout { grid } else { nil }
    }

    @Test func aLineNamingABlockOpensItWithItsLooks() throws {
        let root = Outline.parse("image gallery [2 columns, 4]", isComplete: true)
        let gallery = try #require(Self.blocks(in: root).first)
        #expect(gallery.block?.id == "imageGallery")
        #expect(Self.grid(gallery)?.columns == 2 && gallery.children.count == 4)
        #expect(gallery.children.allSatisfy { $0.content[.aspect] == .text("square") })

        for written in ["image gallery", "gallery:", "Photo grid: 3 columns, 6", "image gallery [3 columns, 6]:"] {
            let read = try #require(Self.blocks(in: Outline.parse(written, isComplete: true)).first, "\(written)")
            #expect(Self.grid(read)?.columns == 3 && read.children.count == 6, "\(written)")
        }
    }

    @Test func aBlocksNameIsReadBeforeAKinds() throws {
        let root = Outline.parse("profile header\n\nheader: Settings", isComplete: true)
        #expect(Self.blocks(in: root).map(\.block?.id) == ["profileHeader"])
        #expect(root.leaves.contains { $0.kind == .title && $0.content.text == "Settings" })
    }

    @Test func linesBeneathABlockFillItsSlotsByKindInOrder() throws {
        let root = Outline.parse("""
            profile header:
              title: Emma Carter
              body: UX designer in San Francisco.
              row: button: Follow | button: Message [bordered]
            """, isComplete: true)
        let header = try #require(Self.blocks(in: root).first)
        #expect(header.leaves.map(\.kind) == [.avatar, .title, .body, .button, .button])
        #expect(header.leaves.map(\.content.text) == ["", "Emma Carter", "UX designer in San Francisco.", "Follow", "Message"])
        #expect(header.leaves[2].style.textColor == BlockParts.secondary)
        #expect(header.leaves[1].style.textAlignment == .center)
        #expect(header.leaves[4].content.buttonLook == .bordered)
    }

    @Test func wordsNotGivenKeepThePlaceholdersAndTextFillsAnyWords() throws {
        let made = LayerNode.block(Catalogue.profileHeader)
        let root = Outline.parse("profile header:\n  text: Emma Carter", isComplete: true)
        let header = try #require(Self.blocks(in: root).first)
        #expect(header.leaves[1].content.text == "Emma Carter")
        #expect(header.leaves[2].content.text == made.leaves[2].content.text)
        #expect(header.leaves[3].content.text == "Follow")
    }

    @Test func aLineThatFitsNoSlotGoesAfterTheBlockInTheSameSection() throws {
        let root = Outline.parse("""
            title: Trips
            image gallery [3 columns, 3]:
              image: Lisbon
              toggle: Show all
            text: Last
            """, isComplete: true)
        #expect(root.children.count == 1)
        let section = try #require(root.children.first)
        #expect(section.children.map { $0.block?.id ?? $0.kind.rawValue } == ["title", "imageGallery", "toggle", "text"])
        let gallery = section.children[1]
        #expect(gallery.children.first?.content.text == "Lisbon")
        #expect(gallery.children.count == 3)
    }

    @Test func theNewBlocksTakeTheirWordsFromTheLinesUnderThem() throws {
        let root = Outline.parse("""
            search header [no filters]:
              search field: Search trails

            carousel [2 cards, 16:9]:
              text: Near you
              text: Ridge loop
              body: 6 km
              text: Lake path
              body: 3 km

            hero section:
              title: The Dolomites
              body: Five days, hut to hut.

            feature list [2 features]:
              symbol: map
              text: Offline maps
              body: Download a region before you go.
              symbol: figure.hiking
              text: Route notes
              body: What others found on the way.
            """, isComplete: true)
        let blocks = Self.blocks(in: root)
        #expect(blocks.map(\.block?.id) == ["searchHeader", "carousel", "hero", "featureList"])
        #expect(blocks[0].leaves.map(\.writtenWords) == ["Search trails"])
        #expect(blocks[1].leaves.filter(\.kind.spec.hasWords).map(\.writtenWords) == ["Near you", "Ridge loop", "6 km", "Lake path", "3 km"])
        #expect(blocks[1].leaves.filter { $0.kind == .image }.map { $0.content[.aspect] } == [.text("16:9"), .text("16:9")])
        #expect(blocks[2].leaves.map(\.writtenWords) == ["", "The Dolomites", "Five days, hut to hut."])
        #expect(blocks[3].leaves.map(\.writtenWords) == ["map", "Offline maps", "Download a region before you go.", "figure.hiking",
                                                        "Route notes", "What others found on the way."])
        #expect(root.leaves.count == blocks.map(\.leaves.count).reduce(0, +))
    }

    @Test func aChipsLineUnderABlockGivesItsChips() throws {
        let root = Outline.parse("search header:\n  chips: All / Trails / Huts", isComplete: true)
        let chips = try #require(root.leaves.first { $0.kind == .chips })
        #expect(chips.content.value(of: try #require(ElementKind.chips.spec.property(.options))) == .texts(["All", "Trails", "Huts"]))
    }

    @Test func aBlockWithNoLinesIsValidAndOneThatStandsOnTheScreenIsItsOwnChild() throws {
        let root = Outline.parse("title: Inbox\nempty state [no action]\nbottom action bar", isComplete: true)
        #expect(root.children.count == 3)
        #expect(root.children.map { $0.block?.id } == [nil, "emptyState", "bottomActionBar"])
        #expect(root.children[1].children.count == 3)
        #expect(root.children[2].pin == .bottom)
    }

    @Test func eachBlockIsKeyedApartAndStillMarked() throws {
        let outline = "image gallery\nimage gallery [2 columns]\n\nstat row"
        let root = Outline.parse(outline, isComplete: true)
        let blocks = Self.blocks(in: root)
        #expect(blocks.map(\.block?.id) == ["imageGallery", "imageGallery", "statRow"])
        let keys = blocks.compactMap(\.source?.key)
        #expect(Set(keys).count == 3)
        var all: [String] = []
        func gather(_ node: LayerNode) {
            if let key = node.source?.key, !key.isEmpty { all.append(key) }
            node.children.forEach(gather)
        }
        gather(root)
        #expect(Set(all).count == all.count, "every key its own")
        let first = Outline.parse("image gallery\nimage", isComplete: false)
        #expect(Self.blocks(in: first).first?.source?.key == keys.first)
    }

    @Test func aBottomActionBarsButtonIsTheScreensPrimaryAction() throws {
        let root = Outline.parse("profile header\n\nbottom action bar:\n  button: Book", isComplete: true)
        let buttons = root.leaves.filter { $0.kind == .button }
        #expect(buttons.map(\.content.text) == ["Follow", "Message", "Book"])
        #expect(buttons.map(\.content.buttonLook) == [.plain, .bordered, nil])
    }

    private static func pictured(_ blocks: [LayerNode]) throws -> (picture: CanvasPicture, root: LayerNode) {
        let model = AppModel(document: LayerDocument())
        model.phoneLine = PhoneLine()
        var root = Outline.parse("title: Showcase", isComplete: true)
        root.children += blocks
        let screen = TreeScreen(name: "Blocks", origin: .zero, scale: 1, deviceID: nil, root: root)
        let id = model.store.addLaidOutScreens([screen])[0]
        model.store.update(blocks[0].id) { _ in }
        let laid = try #require(model.store.tree.screens.first { $0.id == id }?.root)
        return (CanvasPicture.capture(from: model, handles: VoiceHandles()), laid)
    }

    private static func outline(_ element: CanvasPicture.Element, indent: String = "") -> [String] {
        let text = element.text.replacingOccurrences(of: "\n", with: " ")
        var line = indent + element.kind
        if element.isContainer {
            if !element.look.isEmpty { line += " [\(element.look.joined(separator: ", "))]" }
            return [line + ":"] + element.children.flatMap { outline($0, indent: indent + "  ") }
        }
        if !text.isEmpty { line += ": \(text)" }
        if !element.look.isEmpty { line += " [\(element.look.joined(separator: ", "))]" }
        return [line]
    }

    @Test func thePictureWritesABlockAsItsOpenerAndLeaves() throws {
        let gallery = LayerNode.block(Catalogue.imageGallery, setting: [.columns: .number(2), .count: .number(4)])
        let (picture, _) = try Self.pictured([gallery])
        let element = try #require(picture.screens.first?.elements.last)
        #expect(element.kind == "image gallery" && element.isContainer)
        #expect(element.look == ["2 columns", "4 images"])
        #expect(element.children.count == 4 && element.children.allSatisfy { $0.kind == "image" })
        let text = picture.text(.full)
        #expect(text.contains("image gallery x20"), "\(text)")
        #expect(text.contains("2 columns 4 images:"), "\(text)")
        #expect(picture.selectionInWords == nil)
    }

    @Test func whatThePictureWritesForABlockReadsBackAsTheSameBlock() throws {
        var header = LayerNode.block(Catalogue.profileHeader)
        header.fillFirstWords("Emma Carter")
        var stats = LayerNode.block(Catalogue.statRow, setting: [.count: .number(4)])
        stats.children[1].children[0].content.text = "9.9k"
        let blocks = [
            LayerNode.block(Catalogue.imageGallery, setting: [.columns: .number(4), .count: .number(5), .aspect: .text("4:3")]),
            header,
            LayerNode.block(Catalogue.profileHeader, setting: [.actions: .bool(false)]),
            stats,
            LayerNode.block(Catalogue.emptyState, setting: [.symbol: .text("magnifyingglass"), .action: .bool(false)]),
            LayerNode.block(Catalogue.bottomActionBar, setting: [.secondary: .bool(true)]),
            LayerNode.block(Catalogue.searchHeader, setting: [.filters: .bool(false)]),
            LayerNode.block(Catalogue.carousel, setting: [.count: .number(3), .aspect: .text("16:9")]),
            LayerNode.block(Catalogue.hero, setting: [.caption: .bool(false)]),
            LayerNode.block(Catalogue.featureList, setting: [.count: .number(5)]),
        ]
        let (picture, laid) = try Self.pictured(blocks)
        let elements = try #require(picture.screens.first?.elements)
        for placed in blocks {
            let shown = try #require(laid.children.first { $0.id == placed.id })
            let element = try #require(elements.first { $0.kind == placed.block?.writtenNames[0] && $0.children.count == shown.leaves.count
                && zip($0.children, shown.leaves).allSatisfy { $0.text == $1.writtenWords }
            })
            let lines = Self.outline(element).joined(separator: "\n")
            let read = try #require(Self.blocks(in: Outline.parse(lines, isComplete: true)).first, "\(lines)")
            #expect(read.block?.id == placed.block?.id, "\(lines)")
            #expect(read.content == placed.content, "\(lines)")
            #expect(read.isUntouched(asMade: placed), "\(lines)")
        }
    }
}
