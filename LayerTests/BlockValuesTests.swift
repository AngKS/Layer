import CoreGraphics
import Foundation
@testable import Layer
import Testing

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

    @Test func aGallerysColumnsHideWhileItsGridIsOutsideThem() throws {
        let (model, _, _, id) = Self.board(Catalogue.imageGallery)
        func columns(_ count: Int) {
            model.store.update(id) {
                if case .grid(var grid) = $0.resolvedLayout { grid.columns = count; $0.layout = .grid(grid) }
            }
        }
        columns(5)
        #expect(Self.controls(model.store.node(id)) == ["Images 6"])
        #expect(!model.store.setBlockProperty(.columns, to: .number(3), of: id))
        columns(1)
        #expect(Self.controls(model.store.node(id)) == ["Images 6"])
        columns(2)
        #expect(Self.controls(model.store.node(id)) == ["Columns 2", "Images 6"])
    }

    @Test func aStatRowsColumnsFollowItsCount() throws {
        let (model, box, handles, id) = Self.board(Catalogue.statRow)
        func columns() -> Int? {
            if case .grid(let grid)? = model.store.node(id)?.resolvedLayout { grid.columns } else { nil }
        }
        let stat = try #require(model.store.node(id)?.children.first)
        _ = box.duplicateElement(element: handles.handle(forNode: stat.id))
        #expect(Self.controls(model.store.node(id)) == ["Stats 4"])
        #expect(columns() == 4)
        _ = CanvasPicture.capture(from: model, handles: handles)
        for _ in 0..<2 {
            let last = try #require(model.store.node(id)?.children.last)
            _ = box.deleteElement(element: handles.handle(forNode: last.id), named: nil)
        }
        #expect(Self.controls(model.store.node(id)) == ["Stats 2"])
        #expect(columns() == 2)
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

    @Test func keepingValuesWritesNothingWhereNothingChanged() throws {
        func column(_ children: [LayerNode], kind: ElementKind = .group) -> LayerNode {
            var node = LayerNode(kind: kind)
            node.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 8))
            node.children = children
            return node
        }
        let card = column([column([LayerNode.standard(.title), LayerNode.standard(.body)])], kind: .card)
        var root = column([card, LayerNode.block(Catalogue.statRow), LayerNode.standard(.body)])
        let before = root
        root.keepBlockValuesInside()
        #expect(root.children.isShared(with: before.children))

        var screen = TreeScreen(name: "Shared", origin: .zero, scale: 1, deviceID: nil)
        screen.root = before
        var kept = TreeContent()
        kept.screens = [screen]
        TreeRules.apply(to: &kept, after: nil)
        var edited = kept
        edited.screens[0].root.children[2].content.text = "Changed"
        TreeRules.apply(to: &edited, after: kept, kept: kept)
        let now = edited.screens[0].root.children, was = kept.screens[0].root.children
        #expect(now[2].content.text == "Changed")
        #expect(now[0].children.isShared(with: was[0].children), "the card's")
        #expect(now[0].children[0].children.isShared(with: was[0].children[0].children), "the column in the card's")
        #expect(now[1].children.isShared(with: was[1].children), "the stat row's")
    }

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
        var gallery = LayerNode.block(Catalogue.imageGallery, setting: [.columns: .number(2)])
        gallery.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 8))
        gallery.keepBlockValues()
        #expect(gallery.content[.columns] == .number(2) && gallery.content[.count] == nil)
        var full = LayerNode.block(Catalogue.imageGallery, setting: [.count: .number(24)])
        full.children += [LayerNode.standard(.image), LayerNode.standard(.image)]
        full.keepBlockValues()
        #expect(full.content[.count] == .number(24))
    }
}
