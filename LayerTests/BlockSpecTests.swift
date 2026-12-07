import CoreGraphics
import Foundation
@testable import Layer
import Testing

@Suite struct BlockSpecTests {
    private static func leaves(_ node: LayerNode) -> [LayerNode] {
        node.isContainer ? node.children.flatMap(leaves) : [node]
    }

    private static func grid(_ node: LayerNode) -> LayerNode.Grid? {
        if case .grid(let grid) = node.resolvedLayout { grid } else { nil }
    }

    private static func stack(_ node: LayerNode) -> LayerNode.Stack? {
        if case .stack(let stack) = node.resolvedLayout { stack } else { nil }
    }

    @Test func theBlocksAreListedOnceEach() {
        #expect(Catalogue.blocks.map(\.id) == ["imageGallery", "profileHeader", "listSection", "statRow", "emptyState", "bottomActionBar",
                                               "searchHeader", "carousel", "hero", "featureList"])
        let names = Catalogue.blocks.flatMap(\.writtenNames)
        #expect(Set(names).count == names.count)
        let kindNames = Set(ElementKind.allCases.flatMap(\.spec.writtenNames))
        #expect(Set(names).isDisjoint(with: kindNames))
        for block in Catalogue.blocks {
            #expect(Catalogue.block(named: block.writtenNames[0]).map(\.id) == block.id)
            #expect(Catalogue.block(named: " \(block.writtenNames[0].uppercased()) ").map(\.id) == block.id)
            #expect(!block.modelDescription.isEmpty, "\(block.id)")
            #expect(block.library.section == .blocks, "\(block.id)")
            #expect(!block.exposure.contains(.siri), "\(block.id)")
        }
    }

    @Test func eachBlockIsToldWhereItWasDecided() {
        #expect(Catalogue.blocks(exposedTo: .hostedVoice).count == 10)
        #expect(Catalogue.blocks(exposedTo: .screenPrompt).count == 10)
        #expect(Catalogue.blocks(exposedTo: .onDeviceVoice).map(\.id) == ["imageGallery"])
        #expect(Catalogue.blocks(exposedTo: .compactScreenPrompt).map(\.id) == ["imageGallery", "profileHeader", "emptyState"])
        #expect(Catalogue.blocks(exposedTo: .siri).isEmpty)
    }

    @Test func aMarkNamesItsBlockAloneOrAsAPathsLastStep() {
        #expect(Catalogue.block(markedBy: "block.imageGallery")?.id == "imageGallery")
        #expect(Catalogue.block(markedBy: "group:1/block.statRow:0")?.id == "statRow")
        #expect(Catalogue.block(markedBy: "n_12~1ab/block.emptyState")?.id == "emptyState")
        #expect(Catalogue.block(markedBy: "block.spaceship") == nil)
        #expect(Catalogue.block(markedBy: "group:0/title:0") == nil)
        #expect(Catalogue.block(markedBy: "block.imageGallery/image:0") == nil)
    }

    @Test func aBlocksPropertiesAreKeysTheFileReads() {
        for block in Catalogue.blocks {
            for property in block.properties {
                #expect(Catalogue.propertyTypes[property.spec.key]?.storage == property.spec.type.storage,
                        "\(block.id) \(property.spec.key.rawValue)")
            }
        }
        #expect(Set(Catalogue.propertyTypes.keys.map(\.rawValue)).isDisjoint(with: LayerNode.ownKeys))
    }

    @Test func everyTemplateIsAMarkedContainerOfOrdinaryCatalogueKinds() {
        for block in Catalogue.blocks {
            let placed = LayerNode.block(block)
            #expect(placed.isContainer, "\(block.id)")
            #expect(placed.source == LayerNode.Source(origin: .template, key: "block.\(block.id)"), "\(block.id)")
            #expect(placed.block?.id == block.id, "\(block.id)")
            #expect(placed.width.mode == .fill(weight: 1), "\(block.id)")
            #expect(placed.content == LayerNode.Content(), "\(block.id): defaults are held as nothing")
            for leaf in Self.leaves(placed) {
                #expect(leaf.kind.belongsOnScreens && !leaf.isContainer, "\(block.id) \(leaf.kind)")
                #expect(!leaf.isLocked && !leaf.isHidden, "\(block.id) \(leaf.kind)")
                #expect(leaf.block == nil)
            }
            #expect(!Self.leaves(placed).isEmpty, "\(block.id)")
        }
    }

    @Test func theGalleryIsAGridOfSquareImages() throws {
        let gallery = LayerNode.block(Catalogue.imageGallery)
        let grid = try #require(Self.grid(gallery))
        #expect(grid.columns == 3 && grid.columnSpacing == 8 && grid.rowSpacing == 8)
        #expect(gallery.children.count == 6)
        for image in gallery.children {
            #expect(image.kind == .image)
            #expect(image.content[.aspect] == .text("square"))
            #expect(image.width.mode == .fill(weight: 1))
        }

        let wide = LayerNode.block(Catalogue.imageGallery, setting: [.columns: .number(2), .count: .number(8)])
        #expect(Self.grid(wide)?.columns == 2 && wide.children.count == 8)
        #expect(wide.content[.columns] == .number(2) && wide.content[.count] == .number(8))

        let kept = LayerNode.block(Catalogue.imageGallery, setting: [.columns: .number(9), .count: .number(0)])
        #expect(Self.grid(kept)?.columns == 4 && kept.children.count == 1)

        let fourThree = LayerNode.block(Catalogue.imageGallery, setting: [.aspect: .text("4:3")])
        #expect(fourThree.children.allSatisfy { $0.content[.aspect] == .text("4:3") })
        #expect(fourThree.content[.aspect] == .text("4:3"))
    }

    @Test func theGallerysGapsAreTheDesignsSmallStep() throws {
        var tokens = DesignTokens.standard
        tokens.rhythm = [6, 10, 20]
        let gallery = LayerNode.block(Catalogue.imageGallery, tokens: tokens)
        let grid = try #require(Self.grid(gallery))
        #expect(grid.columnSpacing == 6 && grid.rowSpacing == 6)
    }

    @Test func theProfileHeaderIsACentredColumn() throws {
        let header = LayerNode.block(Catalogue.profileHeader)
        let column = try #require(Self.stack(header))
        #expect(column.axis == .vertical && column.alignment == .center)
        #expect(header.children.map(\.kind) == [.avatar, .title, .body, .group])
        let avatar = header.children[0]
        #expect(avatar.frame.size == CGSize(width: 88, height: 88) && avatar.width.mode == .fixed && avatar.height.mode == .fixed)
        #expect(header.children[1].style.textAlignment == .center)
        #expect(header.children[2].style.textAlignment == .center && header.children[2].style.textColor == BlockParts.secondary)
        let buttons = header.children[3]
        #expect(Self.stack(buttons)?.axis == .horizontal)
        #expect(buttons.children.map(\.kind) == [.button, .button])
        #expect(buttons.children.map(\.content.buttonLook) == [nil, .bordered])

        let plain = LayerNode.block(Catalogue.profileHeader, setting: [.actions: .bool(false)])
        #expect(plain.children.map(\.kind) == [.avatar, .title, .body])
        #expect(plain.content[.actions] == .bool(false))
    }

    @Test func theStatRowIsAGridOfCentredFigures() throws {
        let row = LayerNode.block(Catalogue.statRow)
        let grid = try #require(Self.grid(row))
        #expect(grid.columns == 3 && row.children.count == 3)
        for stat in row.children {
            #expect(Self.stack(stat)?.alignment == .center)
            #expect(stat.children.map(\.kind) == [.text, .body])
            #expect(stat.children[0].style.fontWeight == .bold)
            #expect(stat.children[1].style.textColor == BlockParts.secondary)
            #expect(stat.children.allSatisfy { $0.style.textAlignment == .center })
        }
        let four = LayerNode.block(Catalogue.statRow, setting: [.count: .number(4)])
        #expect(Self.grid(four)?.columns == 4 && four.children.count == 4)
        let one = LayerNode.block(Catalogue.statRow, setting: [.count: .number(1)])
        #expect(one.children.count == 2)
    }

    @Test func theEmptyStateTakesTheRoomLeftWithItsContentsInTheMiddle() throws {
        let empty = LayerNode.block(Catalogue.emptyState)
        let column = try #require(Self.stack(empty))
        #expect(column.alignment == .center && column.justify == .center)
        #expect(empty.height.mode == .fill(weight: 1))
        #expect(empty.children.map(\.kind) == [.symbol, .title, .body, .button])
        let symbol = empty.children[0]
        #expect(symbol.content.symbol == "tray" && symbol.frame.size == CGSize(width: 56, height: 56))
        #expect(symbol.style.tint == BlockParts.secondary)
        #expect(Catalogue.emptyState.standsOnTheScreen)

        let search = LayerNode.block(Catalogue.emptyState, setting: [.symbol: .text("magnifyingglass"), .action: .bool(false)])
        #expect(search.children.map(\.kind) == [.symbol, .title, .body])
        #expect(search.children[0].content.symbol == "magnifyingglass")
    }

    @Test func theBottomActionBarPinsItself() {
        let bar = LayerNode.block(Catalogue.bottomActionBar)
        #expect(bar.pin == .bottom)
        #expect(bar.children.map(\.kind) == [.button])
        #expect(bar.children[0].width.mode == .fill(weight: 1) && bar.children[0].content.buttonLook == nil)
        #expect(Catalogue.bottomActionBar.standsOnTheScreen)

        let two = LayerNode.block(Catalogue.bottomActionBar, setting: [.secondary: .bool(true)])
        #expect(two.children.map(\.content.buttonLook) == [nil, .plain])
    }

    @Test func theSearchHeaderIsASearchFieldOverChips() throws {
        let header = LayerNode.block(Catalogue.searchHeader)
        let column = try #require(Self.stack(header))
        #expect(column.axis == .vertical && column.alignment == .fill)
        #expect(header.children.map(\.kind) == [.searchField, .chips])
        #expect(header.children.allSatisfy { $0.width.mode == .fill(weight: 1) })
        #expect(header.children[0].writtenWords == "Search")

        let plain = LayerNode.block(Catalogue.searchHeader, setting: [.filters: .bool(false)])
        #expect(plain.children.map(\.kind) == [.searchField])
        #expect(plain.content[.filters] == .bool(false))
    }

    @Test func theCarouselIsAHeaderOverAScrollingRowOfCards() throws {
        let carousel = LayerNode.block(Catalogue.carousel)
        #expect(Self.stack(carousel)?.axis == .vertical)
        #expect(carousel.children.map(\.kind) == [.text, .group])
        #expect(carousel.children[0].writtenWords == "Featured" && carousel.children[0].style.fontWeight == .semibold)
        let row = try #require(Self.stack(carousel.children[1]))
        #expect(row.axis == .horizontal && row.scrolls)
        let cards = carousel.children[1].children
        #expect(cards.count == 4 && cards.allSatisfy { $0.kind == .card })
        for card in cards {
            #expect(card.width.mode == .fixed && card.frame.width == 220 && card.height.mode == .fit)
            #expect(card.children.map(\.kind) == [.image, .text, .body])
            #expect(card.children[0].content[.aspect] == .text("4:3") && card.children[0].width.mode == .fill(weight: 1))
            #expect(card.children[1].style.fontWeight == .semibold)
            #expect(card.children[2].style.textColor == BlockParts.secondary)
        }
        #expect(Set(cards.map { $0.children[1].writtenWords }).count == 4)

        let set = LayerNode.block(Catalogue.carousel, setting: [.header: .text("New in"), .count: .number(8), .aspect: .text("3:4")])
        #expect(set.children[0].writtenWords == "New in")
        #expect(set.children[1].children.count == 8)
        #expect(set.children[1].leaves.filter { $0.kind == .image }.allSatisfy { $0.content[.aspect] == .text("3:4") })
        #expect(LayerNode.block(Catalogue.carousel, setting: [.count: .number(1)]).children[1].children.count == 2)
    }

    @Test func aCarouselShowsACardAndAHalfOnAPhone() throws {
        let root = TreeRules.laidOut(Outline.parse("carousel", isComplete: true), deviceID: "iphone", settings: CanvasSettings(),
                                     previous: nil)
        let carousel = try #require(root.children.first { $0.block != nil })
        let row = carousel.children[1]
        let shown = row.frame.width
        let cards = row.children.map(\.frame)
        #expect(cards[0].maxX < shown && cards[1].minX < shown && cards[1].maxX > shown)
        let seen = (shown - cards[1].minX) / cards[1].width
        #expect(seen > 0.4 && seen < 0.7, "\(seen) of the second card shows")
        #expect(TreeValidator.check(root, on: .iPhone).isEmpty)
    }

    @Test func theHeroIsWhiteWordsOverTheBottomOfItsImage() throws {
        let hero = LayerNode.block(Catalogue.hero)
        #expect(hero.resolvedLayout == .overlay(LayerNode.Alignment(horizontal: .start, vertical: .end)))
        #expect(hero.children.map(\.kind) == [.image, .group])
        let image = hero.children[0]
        #expect(image.content[.aspect] == .text("4:3") && image.width.mode == .fill(weight: 1))
        let words = hero.children[1]
        #expect(words.children.map(\.kind) == [.title, .body])
        #expect(words.children.allSatisfy { $0.style.textColor == RGBColor(hex: 0xFFFFFF) })
        #expect(words.padding == LayerNode.Padding(all: 16))

        let bare = LayerNode.block(Catalogue.hero, setting: [.caption: .bool(false)])
        #expect(bare.children[1].children.map(\.kind) == [.title])

        let root = TreeRules.laidOut(Outline.parse("hero section", isComplete: true), deviceID: "iphone", settings: CanvasSettings(),
                                     previous: nil)
        let placed = try #require(root.children.first { $0.block != nil })
        #expect(abs(placed.children[0].frame.height - placed.frame.width * 3 / 4) < 1)
        #expect(placed.frame.height == placed.children[0].frame.height)
        #expect(placed.children[1].frame.maxY == placed.frame.height && placed.children[1].frame.minX == 0)
    }

    @Test func theFeatureListIsAColumnOfTintedSymbolsBesideWords() throws {
        let list = LayerNode.block(Catalogue.featureList)
        #expect(Self.stack(list)?.axis == .vertical)
        #expect(list.children.count == 3)
        for row in list.children {
            #expect(Self.stack(row)?.axis == .horizontal)
            #expect(row.children.map(\.kind) == [.symbol, .group])
            let symbol = row.children[0]
            #expect(symbol.frame.size == CGSize(width: 28, height: 28) && symbol.style.tint == Theme.accent)
            #expect(row.children[1].children.map(\.kind) == [.text, .body])
            #expect(row.children[1].children[0].style.fontWeight == .semibold)
            #expect(row.children[1].children[1].style.textColor == BlockParts.secondary)
        }
        #expect(LayerNode.block(Catalogue.featureList, setting: [.count: .number(6)]).children.count == 6)
        #expect(LayerNode.block(Catalogue.featureList, setting: [.count: .number(9)]).children.count == 6)
    }

    @Test func lookWordsSetABlocksProperties() {
        let gallery = Catalogue.imageGallery
        #expect(gallery.values(fromLook: ["3 columns", "6"]) == [.columns: .number(3), .count: .number(6)])
        #expect(gallery.values(fromLook: ["2 columns", " 8 photos", "4:3"])
            == [.columns: .number(2), .count: .number(8), .aspect: .text("4:3")])
        #expect(gallery.values(fromLook: ["9 columns"]) == [.columns: .number(4)])
        #expect(gallery.values(fromLook: ["bold", "blue", "two"]).isEmpty)
        #expect(Catalogue.profileHeader.values(fromLook: ["no actions"]) == [.actions: .bool(false)])
        #expect(Catalogue.statRow.values(fromLook: ["4"]) == [.count: .number(4)])
        #expect(Catalogue.emptyState.values(fromLook: ["symbol magnifyingglass", "no button"])
            == [.symbol: .text("magnifyingglass"), .action: .bool(false)])
        #expect(Catalogue.bottomActionBar.values(fromLook: ["secondary"]) == [.secondary: .bool(true)])
        #expect(Catalogue.searchHeader.values(fromLook: ["no filters"]) == [.filters: .bool(false)])
        #expect(Catalogue.carousel.values(fromLook: ["5 cards", "header Trending", "16:9"])
            == [.count: .number(5), .header: .text("Trending"), .aspect: .text("16:9")])
        #expect(Catalogue.hero.values(fromLook: ["without caption"]) == [.caption: .bool(false)])
        #expect(Catalogue.featureList.values(fromLook: ["4"]) == [.count: .number(4)])
    }

    @Test func aBlocksLookWordsGiveItsValuesBack() {
        for block in Catalogue.blocks {
            let placed = LayerNode.block(block)
            let words = block.lookWords(for: placed.content)
            #expect(words.count == block.liveProperties.count, "\(block.id): \(words)")
        }
        let gallery = LayerNode.block(Catalogue.imageGallery, setting: [.columns: .number(2), .count: .number(8),
                                                                       .aspect: .text("16:9")])
        let words = Catalogue.imageGallery.lookWords(for: gallery.content)
        #expect(words == ["2 columns", "8 images", "16:9"])
        #expect(LayerNode.block(Catalogue.imageGallery, setting: Catalogue.imageGallery.values(fromLook: words)).content
            == gallery.content)
        let empty = LayerNode.block(Catalogue.emptyState, setting: [.symbol: .text("bell"), .action: .bool(false)])
        #expect(Catalogue.emptyState.lookWords(for: empty.content) == ["symbol bell", "no action"])
    }

    @Test func aPlacedBlockIsWrittenAndReadBackWithItsMarkAndProperties() throws {
        let gallery = LayerNode.block(Catalogue.imageGallery, setting: [.columns: .number(4), .count: .number(3)])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(gallery)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["columns"] as? Double == 4 && object["count"] as? Double == 3)
        #expect(object["aspect"] == nil)
        let read = try JSONDecoder().decode(LayerNode.self, from: data)
        #expect(read == gallery)
        #expect(read.block?.id == "imageGallery")
    }
}
