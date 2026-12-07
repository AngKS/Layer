import CoreGraphics
import Foundation
@testable import Layer
import Testing

@MainActor
@Suite struct BlockVoiceTests {
    private static func board() -> (model: AppModel, screen: TreeScreen.ID, box: VoiceToolbox, handles: VoiceHandles) {
        let model = AppModel(document: LayerDocument())
        model.phoneLine = PhoneLine()
        let root = Outline.parse("title: Trips\nbody: Where I've been.", isComplete: true)
        let id = model.store.addLaidOutScreens([TreeScreen(name: "Trips", origin: .zero, scale: 1, deviceID: nil, root: root)])[0]
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: model, handles: handles)
        return (model, id, VoiceToolbox(model: model, handles: handles), handles)
    }

    private static func gallery(on id: TreeScreen.ID, in model: AppModel) throws -> LayerNode {
        func find(_ node: LayerNode) -> LayerNode? {
            node.block != nil ? node : node.children.lazy.compactMap(find).first
        }
        return try #require(model.store.tree.screens.first { $0.id == id }.flatMap { find($0.root) })
    }

    @Test func aHostedModelIsToldEveryBlockAndTheOnDeviceModelItsOne() {
        let (_, _, box, _) = Self.board()
        #expect(VoiceProfile.hostedBlocks == ["image gallery", "profile header", "list section", "stat row", "empty state", "bottom action bar",
                                              "search header", "carousel", "hero section", "feature list"])
        let hosted = AddElementTool(actor: box, blocks: VoiceProfile.hostedBlocks).description
        for block in VoiceProfile.hostedBlocks { #expect(hosted.contains(block), "\(block)") }
        #expect(hosted.contains("2 columns, 8"))
        #expect(AddElementTool(actor: box).description == "Adds one element to a screen, below what is already there.")
        let tools = VoiceTools.all(box, blocks: VoiceProfile.hostedBlocks)
        #expect(tools.compactMap { $0 as? AddElementTool }.first?.blocks == VoiceProfile.hostedBlocks)
        #expect(VoiceTools.compact(box).compactMap { $0 as? AddElementTool }.first?.blocks.isEmpty == true)
    }

    @Test func placingABlockIsOneChangeAndARefusalIsNone() throws {
        let (model, screen, box, handles) = Self.board()
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "image gallery", text: nil, look: nil,
                           relation: nil, target: nil)
        #expect(box.lines.count == 1 && box.failures.isEmpty && !box.lastFailed)
        _ = box.addElement(screen: "S9", kind: "image gallery", text: nil, look: nil, relation: nil, target: nil)
        #expect(box.lines.count == 1 && box.lastFailed)
        #expect(try Self.gallery(on: screen, in: model).children.count == 6)
    }

    @Test func aBlocksLivePropertiesAreSetWithLookWords() throws {
        let (model, screen, box, handles) = Self.board()
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "gallery", text: nil, look: nil, relation: nil,
                           target: nil)
        let gallery = try Self.gallery(on: screen, in: model)
        _ = CanvasPicture.capture(from: model, handles: handles)
        let said = box.styleElement(element: handles.handle(forNode: gallery.id), look: "4 columns, 8")
        #expect(said == "Made the image gallery 4 columns and 8 images.", "\(said)")
        let now = try Self.gallery(on: screen, in: model)
        #expect(now.children.count == 8)
        if case .grid(let grid) = now.resolvedLayout { #expect(grid.columns == 4) } else { Issue.record("not a grid") }

        let plain = box.styleElement(element: handles.handle(forNode: gallery.id), look: "16:9")
        #expect(!plain.hasPrefix("Made the image gallery"), "\(plain)")
    }

    @Test func aBlocksWordsAndOtherLooksAreBothMade() throws {
        let (model, screen, box, handles) = Self.board()
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "gallery", text: nil, look: nil, relation: nil,
                           target: nil)
        let gallery = try Self.gallery(on: screen, in: model)
        _ = CanvasPicture.capture(from: model, handles: handles)
        let handle = handles.handle(forNode: gallery.id)
        let said = box.styleElement(element: handle, look: "blue, 8")
        #expect(said == "Made the image gallery 8 images. Restyled the image gallery.", "\(said)")
        let now = try Self.gallery(on: screen, in: model)
        #expect(now.children.count == 8)
        #expect(now.leaves.allSatisfy { $0.style.tint == ColourWords.named["blue"] })
        #expect(box.failures.isEmpty, "\(box.failures)")

        let left = box.styleElement(element: handle, look: "2 columns, sparkly")
        #expect(left.hasPrefix("Made the image gallery 2 columns."), "\(left)")
        #expect(left.contains("“sparkly”"), "\(left)")
        #expect(box.failures.isEmpty, "\(box.failures)")
    }

    @Test func onlyAWholeNumberIsABareCount() throws {
        let block = Catalogue.imageGallery
        for word in ["0.5", "50%", "100%", "2.5"] {
            #expect(block.values(fromLook: [word]).isEmpty, "\(word)")
        }
        #expect(block.values(fromLook: ["8"]) == [.count: .number(8)])
        #expect(block.values(fromLook: ["3 columns"]) == [.columns: .number(3)])

        let (model, screen, box, handles) = Self.board()
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "gallery", text: nil, look: nil, relation: nil,
                           target: nil)
        let gallery = try Self.gallery(on: screen, in: model)
        _ = CanvasPicture.capture(from: model, handles: handles)
        for word in ["0.5", "50%"] {
            _ = box.styleElement(element: handles.handle(forNode: gallery.id), look: word)
            #expect(try Self.gallery(on: screen, in: model).children.count == 6, "\(word)")
        }
    }

    @Test func voicePlacesTheNewBlocksAndSetsTheirCounts() throws {
        let (model, screen, box, handles) = Self.board()
        for (kind, look) in [("search header", "no filters"), ("carousel", "6 cards"), ("hero section", nil), ("feature list", "4")] {
            _ = box.addElement(screen: handles.handle(forScreen: screen), kind: kind, text: nil, look: look, relation: nil,
                               target: nil)
            #expect(!box.lastFailed, "\(kind)")
        }
        let root = try #require(model.store.tree.screens.first { $0.id == screen }?.root)
        func blocks(_ node: LayerNode) -> [LayerNode] { (node.block != nil ? [node] : []) + node.children.flatMap(blocks) }
        let placed = blocks(root)
        #expect(placed.map(\.block?.id) == ["searchHeader", "carousel", "hero", "featureList"])
        #expect(placed[0].children.map(\.kind) == [.searchField])
        #expect(placed[1].children[1].children.count == 6)
        #expect(placed[3].children.count == 4)

        _ = CanvasPicture.capture(from: model, handles: handles)
        let said = box.styleElement(element: handles.handle(forNode: placed[1].id), look: "3 cards")
        #expect(said == "Made the carousel 3 cards.", "\(said)")
        #expect(model.store.node(placed[1].id)?.children[1].children.count == 3)
    }

    @Test func voiceKnowsABlockByItsName() throws {
        let (model, screen, box, handles) = Self.board()
        _ = box.addElement(screen: handles.handle(forScreen: screen), kind: "stats", text: nil, look: "4", relation: nil,
                           target: nil)
        let row = try Self.gallery(on: screen, in: model)
        #expect(VoiceToolbox.kindNames(of: row).contains("stat row"))
        #expect(row.kindName == "Stat Row")
        let picture = CanvasPicture.capture(from: model, handles: handles)
        #expect(picture.text(.full).contains("stat row x20"))
        #expect(picture.text(.compact).contains(" 4 stats"), "\(picture.text(.compact))")
    }
}
