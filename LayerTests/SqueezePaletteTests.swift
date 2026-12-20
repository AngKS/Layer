import CoreGraphics
import Foundation
@testable import Layer
import Testing

@MainActor
struct SqueezePaletteTests {
    @Test func squeezeTogglesThePaletteWhenTalkIsOff() {
        let model = AppModel(document: LayerDocument())
        model.squeezesToTalk = false
        model.tool = .select
        let router = model.squeezeRouter
        #expect(router.hearsSqueezes)
        router.began(at: CGPoint(x: 200, y: 180), azimuth: nil, roll: nil)
        #expect(router.taker == .palette)
        #expect(model.squeezePaletteAt == CGPoint(x: 200, y: 180))
        router.ended()
        #expect(router.taker == nil)
        #expect(model.squeezePaletteAt == CGPoint(x: 200, y: 180))
        router.began(at: CGPoint(x: 200, y: 180), azimuth: nil, roll: nil)
        #expect(model.squeezePaletteAt == nil)
        router.ended()
    }

    @Test func pickingAToolFromThePaletteSwitchesTools() {
        let model = AppModel(document: LayerDocument())
        model.takeSqueezePick(.select)
        #expect(model.tool == .select)
        model.squeezePaletteAt = CGPoint(x: 10, y: 10)
        model.takeSqueezePick(.hand)
        #expect(model.tool == .hand)
        #expect(model.squeezePaletteAt == nil)
        model.takeSqueezePick(.magicPen)
        #expect(model.tool == .draw)
        #expect(model.drawsWithMagicPen)
        model.takeSqueezePick(.sketch)
        #expect(model.tool == .draw)
        #expect(!model.drawsWithMagicPen)
        model.takeSqueezePick(.color(Theme.accent))
        #expect(model.inkColor == Theme.accent)
        #expect(!model.drawsWithMagicPen)
    }

    @Test func drawingSqueezeOpensThePaletteEvenWhenTalkIsOn() {
        let model = AppModel(document: LayerDocument())
        model.squeezesToTalk = true
        model.tool = .draw
        let router = model.squeezeRouter
        router.began(at: CGPoint(x: 90, y: 90), azimuth: nil, roll: nil)
        #expect(router.taker == .palette)
        #expect(model.squeezePaletteAt != nil)
        router.ended()
    }

    @Test func liningUpSeveralNodesIsOneUndoStep() throws {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let model = AppModel(document: LayerDocument())
        model.store.undoManager = undo
        let a = LayerNode.leaf(.text, frame: CGRect(x: 20, y: 40, width: 60, height: 20), text: "A", tint: Theme.accent)
        let b = LayerNode.leaf(.text, frame: CGRect(x: 80, y: 90, width: 60, height: 20), text: "B", tint: Theme.accent)
        let c = LayerNode.leaf(.text, frame: CGRect(x: 160, y: 140, width: 60, height: 20), text: "C", tint: Theme.accent)
        model.store.addFreeScreen([a, b, c], origin: .zero, scale: 1)
        undo.removeAllActions()
        model.selection = CanvasSelection([a.id, b.id, c.id].compactMap(model.store.ref(of:)).map(CanvasSelection.element))
        #expect(model.canLineUpSelection(.left))
        #expect(model.canLineUpSelection(.horizontal))
        model.lineUpSelection(.left)
        #expect(model.store.node(b.id)?.frame.minX == 20)
        #expect(model.store.node(c.id)?.frame.minX == 20)
        undo.undo()
        #expect(model.store.node(b.id)?.frame.minX == 80)
        #expect(model.store.node(c.id)?.frame.minX == 160)
        #expect(!undo.canUndo)
        model.lineUpSelection(.horizontal)
        #expect(model.store.node(b.id)?.frame.minX != 80)
        undo.undo()
        #expect(model.store.node(b.id)?.frame.minX == 80)
    }
}
