import CoreGraphics
import Foundation
import Testing
@testable import Layer

// A block's values follow what its container holds, by whatever path it changes (the Layout section, voice's setLayout,
// a delete or a duplicate): a gallery's columns are its grid's, its images and a stat row's stats are what it holds, so
// the Format panel, the canvas picture and the file never tell an old number. Undo takes both back together.

@MainActor
@Suite struct BlockValuesTests {
    private static func board(_ block: BlockSpec) -> (model: AppModel, box: VoiceToolbox, handles: VoiceHandles, id: UUID) {
        let model = AppModel(document: LayerDocument())
        model.phoneLine = PhoneLine()
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.store.undoManager = undo
        var root = Outline.parse("title: Blocks", isComplete: true)
        let placed = LayerNode.block(block)
        root.children.append(placed)
        _ = model.store.addLaidOutScreens([TreeScreen(name: "Blocks", origin: .zero, scale: 1, deviceID: nil, root: root)])
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: model, handles: handles)
        return (model, VoiceToolbox(model: model, handles: handles), handles, placed.id)
    }

    private static func controls(_ node: LayerNode?) -> [String] {
        guard let node, let block = node.block else { return [] }
        return node.liveBlockProperties().map { "\($0.spec.label) \(block.count($0.spec.key, in: node.content))" }
    }

    @Test func aGallerysColumnsFollowItsGridFromTheLayoutSection() async throws {
        let (model, _, _, id) = Self.board(Catalogue.imageGallery)
        // As the Layout section's Columns field sets them.
        model.adjusting {
            model.store.update(id) {
                if case .grid(var grid) = $0.resolvedLayout { grid.columns = 4; $0.layout = .grid(grid) }
            }
        }
        #expect(model.store.node(id)?.content[.columns] == .number(4))
        #expect(Self.controls(model.store.node(id)) == ["Columns 4", "Images 6"])
        let undo = try #require(model.store.undoManager)
        await model.waitForAdjustmentPause()
        undo.undo()
        #expect(model.store.node(id)?.content[.columns] == nil)
        #expect(Self.controls(model.store.node(id)) == ["Columns 3", "Images 6"])
    }

    @Test func aGallerysColumnsFollowVoicesSetLayout() throws {
        let (model, box, handles, id) = Self.board(Catalogue.imageGallery)
        _ = box.setLayout(target: handles.handle(forNode: id), layout: "grid of 2", spacing: nil)
        #expect(Self.controls(model.store.node(id)) == ["Columns 2", "Images 6"])
        let picture = CanvasPicture.capture(from: model, handles: handles).text(.full)
        #expect(picture.contains("2 columns 6 images"), "\(picture)")
    }

    @Test func whatABlockHoldsIsItsCount() throws {
        let (model, box, handles, id) = Self.board(Catalogue.imageGallery)
        let first = try #require(model.store.node(id)?.children.first)
        _ = box.deleteElement(element: handles.handle(forNode: first.id), named: nil)
        #expect(Self.controls(model.store.node(id)) == ["Columns 3", "Images 5"])

        let (rowModel, rowBox, rowHandles, row) = Self.board(Catalogue.statRow)
        let stat = try #require(rowModel.store.node(row)?.children.first)
        _ = rowBox.duplicateElement(element: rowHandles.handle(forNode: stat.id))
        #expect(rowModel.store.node(row)?.children.count == 4)
        #expect(Self.controls(rowModel.store.node(row)) == ["Stats 4"])
        let file = try JSONSerialization.jsonObject(with: JSONEncoder().encode(try #require(rowModel.store.node(row)))) as? [String: Any]
        #expect(file?["count"] as? Double == 4)
    }

    /// Voice names a block's value by its own block: a stat row's count is its stats, not a gallery's images.
    @Test func voiceNamesABlocksValueByItsBlock() throws {
        let (model, box, handles, id) = Self.board(Catalogue.statRow)
        box.guardsRepeats = true
        let handle = handles.handle(forNode: id)
        #expect(box.styleElement(element: handle, look: "4") == "Made the stat row 4 stats.")
        let again = box.styleElement(element: handle, look: "2")
        #expect(again.hasPrefix("\(handle)'s stats was already changed in this command"), "\(again)")
        #expect(model.store.node(id)?.children.count == 4)
    }

    @Test func valuesFollowThatPathOnly() {
        // A column made of a gallery keeps its values: they are hidden, not changed.
        var gallery = LayerNode.block(Catalogue.imageGallery, setting: [.columns: .number(2)])
        gallery.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 8))
        gallery.keepBlockValues()
        #expect(gallery.content[.columns] == .number(2) && gallery.content[.count] == nil)
        // A count past its rule is kept to it.
        var full = LayerNode.block(Catalogue.imageGallery, setting: [.count: .number(24)])
        full.children += [LayerNode.standard(.image), LayerNode.standard(.image)]
        full.keepBlockValues()
        #expect(full.content[.count] == .number(24))
    }
}
