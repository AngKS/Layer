import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Layer

// A leaf added to a laid-out container is sized as a generated one (plan 3, Task 9): from the Library, by voice, by
// typed edits and by Siri, a leaf joining a row, column, grid or overlay takes its kind's starting sizing, so an image
// fills a column as the button beside it does; a photo keeps its shape, and a free screen places as before.

@MainActor
@Suite struct AddedLeafTests {
    private static let column = LayerNode.Layout.stack(LayerNode.Stack(axis: .vertical, spacing: 24, alignment: .start))

    private static func generated(_ kind: ElementKind, _ words: String) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.content.text = words
        (node.width, node.height) = NaturalSize.defaultSizing(for: kind)
        return node
    }

    /// A model with a column screen at (100, 0), drawn at full size and added as a generated one is, and a free screen
    /// at (700, 0). The view shows the canvas at zoom 1 from its corner, 600 by 800, so its middle is over the column.
    private static func board(_ children: [LayerNode] = [Self.generated(.title, "Trips")])
        -> (model: AppModel, column: TreeScreen.ID, free: TreeScreen.ID) {
        let model = AppModel(document: LayerDocument())
        model.phoneLine = PhoneLine()
        model.canvasSize = CGSize(width: 600, height: 800)
        model.viewport = Viewport(offset: .zero, scale: 1)
        var column = TreeScreen(name: "Column", origin: CGPoint(x: 100, y: 0), scale: 1, deviceID: nil)
        column.root.layout = Self.column
        column.root.children = children
        var free = TreeScreen(name: "Free", origin: CGPoint(x: 700, y: 0), scale: 1, deviceID: nil)
        free.root.layout = .free
        let ids = model.store.addLaidOutScreens([column, free])
        return (model, ids[0], ids[1])
    }

    private static func root(_ id: TreeScreen.ID, in model: AppModel) -> LayerNode? {
        model.store.tree.screens.first { $0.id == id }?.root
    }

    private static func added(_ kind: ElementKind, on id: TreeScreen.ID, in model: AppModel) throws -> LayerNode {
        try #require(root(id, in: model)?.leaves.last { $0.kind == kind })
    }

    // MARK: - The one way a leaf is made

    @Test func aNewLeafTakesTheSizingAGeneratedOneHas() {
        var column = LayerNode(kind: .group)
        column.layout = Self.column
        var free = LayerNode(kind: .group)
        free.layout = .free
        for kind in ElementKind.allCases where kind.belongsOnScreens && !LayerNode(kind: kind).isContainer {
            let laidOut = LayerNode.standard(kind, in: column)
            let sizing = NaturalSize.defaultSizing(for: kind)
            #expect(laidOut.width == sizing.width && laidOut.height == sizing.height, "\(kind)")
            for parent in [free, nil] as [LayerNode?] {
                let placed = LayerNode.standard(kind, in: parent)
                #expect(placed.width == LayerNode.Sizing(.fixed) && placed.height == LayerNode.Sizing(.fixed), "\(kind)")
                #expect(placed.frame.size == LayerNode.standard(kind).frame.size, "\(kind)")
            }
        }
    }

    // MARK: - The Library

    @Test func theLibraryAddsAFullWidthImageToAColumnScreen() throws {
        let (model, column, free) = Self.board()
        let asset = try #require(AssetLibrary.asset(id: "component:image"))
        model.addAsset(asset, at: CGPoint(x: 300, y: 400))
        let image = try Self.added(.image, on: column, in: model)
        #expect(image.frame.width == 353)
        #expect(image.width.mode == .fill(weight: 1))

        model.addAsset(asset, at: CGPoint(x: 900, y: 400))
        let loose = try Self.added(.image, on: free, in: model)
        #expect(loose.frame.size == CGSize(width: 333, height: 120))
        #expect(loose.width == LayerNode.Sizing(.fixed) && loose.height == LayerNode.Sizing(.fixed))
    }

    // MARK: - Voice

    private static func voice(_ model: AppModel) -> (box: VoiceToolbox, handles: VoiceHandles) {
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: model, handles: handles)
        return (VoiceToolbox(model: model, handles: handles), handles)
    }

    @Test func voiceAddsAsGeneratedToAColumnScreen() throws {
        let (model, column, _) = Self.board()
        let (box, handles) = Self.voice(model)
        let screen = handles.handle(forScreen: column)

        _ = box.addElement(screen: screen, kind: "image", text: nil, look: nil, relation: nil, target: nil)
        #expect(try Self.added(.image, on: column, in: model).frame.width == 353)

        _ = box.addElement(screen: screen, kind: "button", text: "Go", look: "fit", relation: nil, target: nil)
        #expect(try Self.added(.button, on: column, in: model).width.mode == .fit)

        _ = box.addElement(screen: screen, kind: "toggle", text: nil, look: nil, relation: nil, target: nil)
        let toggle = try Self.added(.toggle, on: column, in: model)
        #expect(toggle.width.mode == .fit && toggle.height.mode == .fit)
    }

    @Test func voiceAddsBesideATargetAsGenerated() throws {
        let label = Self.generated(.text, "Wi-Fi")
        var row = LayerNode(kind: .group)
        row.layout = .stack(LayerNode.Stack(axis: .horizontal, spacing: 8, alignment: .center))
        (row.width, row.height) = (LayerNode.Sizing(.fill(weight: 1)), LayerNode.Sizing(.fit))
        row.children = [label]
        let (model, column, _) = Self.board([Self.generated(.title, "Settings"), row])
        let (box, handles) = Self.voice(model)

        _ = box.addElement(screen: handles.handle(forScreen: column), kind: "image", text: nil, look: nil,
                           relation: "right of", target: handles.handle(forNode: label.id))
        let image = try #require(model.store.node(row.id)?.children.first { $0.kind == .image })
        let sizing = NaturalSize.defaultSizing(for: .image)
        #expect(image.width == sizing.width && image.height == sizing.height)
    }

    // MARK: - Siri

    @Test func siriAddsAFullWidthImageToAColumnScreen() throws {
        let (model, column, _) = Self.board()
        let root = try #require(Self.root(column, in: model))
        let node = AddElementIntent.node(.image, text: nil, symbol: nil, colour: nil, look: nil, in: root)
        let ref = try AddElementIntent.add(node, to: .screen(column), in: model, x: nil, y: nil, width: nil, height: nil,
                                           undoManager: nil)
        #expect(model.store.node(ref.node)?.frame.width == 353)

        let narrow = AddElementIntent.node(.image, text: nil, symbol: nil, colour: nil, look: nil, in: root)
        let narrowRef = try AddElementIntent.add(narrow, to: .screen(column), in: model, x: nil, y: nil, width: 200,
                                                 height: nil, undoManager: nil)
        let fixed = try #require(model.store.node(narrowRef.node))
        #expect(fixed.frame.width == 200)
        #expect(fixed.width.mode == .fixed)
    }

    // MARK: - A photo

    @Test func aPictureFromPhotosKeepsItsShape() throws {
        let (model, column, _) = Self.board()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 32), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 32))
        }
        let data = try #require(image.pngData())
        let prepared = try #require(ImageImport.prepare(data))
        let ref = try #require(model.addImage(prepared))
        #expect(ref.host == .screen(column))
        let photo = try #require(model.store.node(ref.node))
        #expect(photo.width == LayerNode.Sizing(.fixed) && photo.height == LayerNode.Sizing(.fixed))
        #expect(photo.frame.size == CGSize(width: 64, height: 32))
    }
}
