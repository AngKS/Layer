import CoreGraphics
import Foundation
@testable import Layer
import PencilKit
import Testing

nonisolated(unsafe) private var lastStrokeDate = Date(timeIntervalSinceReferenceDate: 820_000_000)

private func stroke(from start: CGPoint, to end: CGPoint) -> PKStroke {
    lastStrokeDate = lastStrokeDate.addingTimeInterval(1)
    let points = (0...24).map { step in
        let t = CGFloat(step) / 24
        return PKStrokePoint(
            location: CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t),
            timeOffset: Double(step) * 0.01, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
        )
    }
    return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: lastStrokeDate))
}

private func heavyDrawing(at origin: CGPoint) throws -> LayerNode {
    let strokes = (0..<40).map { index in
        let y = origin.y + CGFloat(index) * 4
        return stroke(from: CGPoint(x: origin.x, y: y), to: CGPoint(x: origin.x + 180, y: y + 20))
    }
    return try #require(LayerNode.drawing(strokes))
}

@MainActor
private func makeStore(_ content: TreeContent) -> (store: DesignStore, undo: UndoManager) {
    let undo = UndoManager()
    undo.groupsByEvent = false
    let store = DesignStore(content: content)
    store.undoManager = undo
    return (store, undo)
}

@Suite("Ink shared across undo")
@MainActor
struct InkHistoryTests {
    @Test func fiftyTitleEditsKeepOneCopyOfHeavyInk() throws {
        var tree = TreeContent()
        let drawing = try heavyDrawing(at: CGPoint(x: 40, y: 40))
        let ink = try #require(drawing.content.ink)
        tree.canvas = [drawing]
        let (store, _) = makeStore(tree)

        for index in 0..<DesignStore.undoLevels {
            store.setTitle("Board \(index)")
        }

        #expect(store.uniqueHistoryInkBlobs == 1)
        #expect(store.uniqueHistoryInkBytes == ink.count)
        #expect(store.tree.canvas.first?.content.ink == ink)
    }

    @Test func identicalInkAllocatedTwiceSharesOneBlobAfterAChange() throws {
        var first = try heavyDrawing(at: CGPoint(x: 40, y: 40))
        var second = try heavyDrawing(at: CGPoint(x: 280, y: 40))
        let bytes = try #require(first.content.ink)
        second.content.ink = Data(bytes)
        #expect(first.content.ink == second.content.ink)
        var tree = TreeContent()
        tree.canvas = [first, second]
        let (store, _) = makeStore(tree)

        store.setTitle("Shared")

        #expect(store.uniqueHistoryInkBlobs == 1)
        #expect(store.uniqueHistoryInkBytes == bytes.count)
        #expect(store.tree.canvas.map(\.content.ink) == [bytes, bytes])
    }

    @Test func undoAndRedoAcrossInkEditsRestoreTheExactStrokes() throws {
        var tree = TreeContent()
        let first = try heavyDrawing(at: CGPoint(x: 40, y: 40))
        tree.canvas = [first]
        let (store, undo) = makeStore(tree)
        let firstInk = try #require(store.tree.canvas.first?.content.ink)
        let firstKeys = store.tree.canvas.first?.canvasStrokes.map(\.key)

        let second = try heavyDrawing(at: CGPoint(x: 40, y: 40))
        store.update(first.id) { $0.content.ink = second.content.ink }
        let secondInk = try #require(store.tree.canvas.first?.content.ink)
        let secondKeys = store.tree.canvas.first?.canvasStrokes.map(\.key)
        #expect(secondInk != firstInk)

        store.setTitle("After ink")
        undo.undo()
        #expect(store.title != "After ink")
        undo.undo()
        #expect(store.tree.canvas.first?.content.ink == firstInk)
        #expect(store.tree.canvas.first?.canvasStrokes.map(\.key) == firstKeys)

        undo.redo()
        #expect(store.tree.canvas.first?.content.ink == secondInk)
        #expect(store.tree.canvas.first?.canvasStrokes.map(\.key) == secondKeys)
        undo.redo()
        #expect(store.title == "After ink")
        #expect(store.tree.canvas.first?.content.ink == secondInk)
    }

    @Test func aSavedDesignKeepsItsInkAfterSharedHistory() throws {
        var tree = TreeContent()
        tree.title = "Ink Board"
        let drawing = try heavyDrawing(at: CGPoint(x: 40, y: 40))
        let ink = try #require(drawing.content.ink)
        tree.canvas = [drawing]
        let (store, undo) = makeStore(tree)
        for index in 0..<DesignStore.undoLevels {
            store.setTitle("Board \(index)")
        }
        undo.undo()
        undo.redo()

        var file = DesignFile(content: store.content)
        file.fileName = "Ink Board"
        let saved = try file.wrapper()
        let reopened = try DesignFile(wrapper: saved)

        #expect(reopened.content.canvas.first?.content.ink == ink)
        #expect(reopened.content == store.content)
        #expect(TreeManifest.version == 4)
    }
}
