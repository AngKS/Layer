import CoreGraphics
@testable import Layer
import PencilKit
import UIKit
import XCTest

@MainActor
final class DesignIndexerPerformanceTests: XCTestCase {
    func testManyChangesInARowAreCheapToSchedule() {
        let model = AppModel(document: LayerDocument())
        model.fileURL = URL(fileURLWithPath: "/tmp/\(UUID().uuidString).layer")
        defer { model.close() }

        measure {
            for _ in 0..<3000 {
                DesignIndexer.designChanged(model)
            }
        }
    }
}

@MainActor
final class DesignFilePerformanceTests: XCTestCase {
    private func heavyDrawing(strokeCount: Int = 60) -> PKDrawing {
        let strokes = (0..<strokeCount).map { index in
            let rect = CGRect(x: CGFloat(index % 10) * 40, y: CGFloat(index / 10) * 60, width: 320, height: 40)
            let points = SketchSamples.wave(rect, humps: 6).enumerated().map { offset, point in
                PKStrokePoint(
                    location: point,
                    timeOffset: Double(offset) * 0.008,
                    size: CGSize(width: 2, height: 2),
                    opacity: 1,
                    force: 1,
                    azimuth: 0,
                    altitude: .pi / 2
                )
            }
            let path = PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: Double(index)))
            return PKStroke(ink: PKInk(.monoline, color: .black), path: path)
        }
        return PKDrawing(strokes: strokes)
    }

    func testSavingAgainAfterAnUnrelatedChangeLeavesTheInkAlone() throws {
        var file = DesignFile(drawing: heavyDrawing())
        var saved = try file.wrapper()

        measure {
            do {
                for index in 0..<30 {
                    file.content.title = "Board \(index)"
                    saved = try file.wrapper(replacing: saved)
                }
            } catch {
                XCTFail("saving failed: \(error)")
            }
        }
    }
}

@MainActor
final class InkCanvasPerformanceTests: XCTestCase {
    private func stroke(_ points: [CGPoint], key: Double) -> PKStroke {
        let controlPoints = points.enumerated().map { index, point in
            PKStrokePoint(
                location: point,
                timeOffset: Double(index) * 0.008,
                size: CGSize(width: 2, height: 2),
                opacity: 1,
                force: 1,
                azimuth: 0,
                altitude: .pi / 2
            )
        }
        let path = PKStrokePath(controlPoints: controlPoints, creationDate: Date(timeIntervalSinceReferenceDate: key))
        return PKStroke(ink: PKInk(.monoline, color: .black), path: path)
    }

    func testDrawingOneStrokeDoesNotRedoTheStrokesAlreadyOnTheCanvas() {
        let model = AppModel(document: LayerDocument())
        let coordinator = InkCanvas.Coordinator(model: model)

        let finished = (0..<15).map { index in
            stroke(SketchSamples.wave(CGRect(x: 0, y: CGFloat(index) * 50, width: 320, height: 30), humps: 5), key: Double(index))
        }
        let growingPoints = SketchSamples.wave(CGRect(x: 0, y: 900, width: 320, height: 30), humps: 5)
        XCTAssertGreaterThan(growingPoints.count, 50, "the stroke needs enough points to make the workout worth measuring")

        coordinator.sketchCanvas.drawing = PKDrawing(strokes: finished)
        coordinator.canvasViewDrawingDidChange(coordinator.sketchCanvas)

        measure {
            for count in 2...growingPoints.count {
                let growing = stroke(Array(growingPoints.prefix(count)), key: 1000)
                coordinator.sketchCanvas.drawing = PKDrawing(strokes: finished + [growing])
                coordinator.canvasViewDrawingDidChange(coordinator.sketchCanvas)
            }
        }
    }
}

@MainActor
final class InkBoardPerformanceTests: XCTestCase {
    private func strokes(_ count: Int, at origin: CGPoint, firstKey: Double) -> [PKStroke] {
        (0..<count).map { index in
            let rect = CGRect(x: origin.x + CGFloat(index % 5) * 30, y: origin.y + CGFloat(index / 5) * 12, width: 160, height: 10)
            let points = SketchSamples.wave(rect, humps: 4).enumerated().map { offset, point in
                PKStrokePoint(
                    location: point,
                    timeOffset: Double(offset) * 0.008,
                    size: CGSize(width: 2, height: 2),
                    opacity: 1,
                    force: 1,
                    azimuth: 0,
                    altitude: .pi / 2
                )
            }
            let path = PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: firstKey + Double(index)))
            return PKStroke(ink: PKInk(.pen, color: .black), path: path)
        }
    }

    private func board() -> TreeContent {
        var content = TreeContent()
        for index in 0..<30 {
            let origin = CGPoint(x: CGFloat(index % 6) * 400, y: CGFloat(index / 6) * 400)
            var drawing = LayerNode.drawing(strokes(40, at: origin, firstKey: Double(index) * 1000))!
            drawing.scale = 1
            content.canvas.append(drawing)
        }
        return content
    }

    func testDraggingOneDrawingAmongManyRedoesOnlyThatOne() {
        var content = board()
        var sync = DrawingSync()
        var shown = sync.strokes(showing: content, on: []) ?? []

        measure {
            for _ in 0..<30 {
                content.changeNode(on: .canvas, at: [0]) { $0.frame.origin.x += 2 }
                shown = sync.strokes(showing: content, on: shown) ?? shown
            }
        }
    }

    func testCountingTheStrokesOfASelectedDrawingEveryFrame() {
        let drawing = LayerNode.drawing(strokes(400, at: .zero, firstKey: 0))!
        var total = 0
        measure {
            for _ in 0..<120 { total += drawing.content.ink.flatMap { DecodedInk.drawing(drawing.id, ink: $0) }?.strokes.count ?? 0 }
        }
        XCTAssertEqual(total % 400, 0)
    }

    func testHoveringOverABusyBoard() {
        let model = AppModel(document: LayerDocument())
        let coordinator = InkCanvas.Coordinator(model: model)
        let content = board()
        model.store.apply { $0 = content }
        coordinator.showDrawings()
        XCTAssertEqual(coordinator.documentCanvas.drawing.strokes.count, 1200)

        measure {
            for step in 0..<120 {
                _ = coordinator.drawing(at: CGPoint(x: 2300 + CGFloat(step), y: 1900), tolerance: 8)
            }
        }
    }

    func testAddingAStrokeToABigDrawing() {
        let model = AppModel(document: LayerDocument())
        let coordinator = InkCanvas.Coordinator(model: model)
        let first = strokes(400, at: .zero, firstKey: 0)
        coordinator.documentCanvas.drawing = PKDrawing(strokes: first)
        coordinator.canvasViewDrawingDidChange(coordinator.documentCanvas)
        var added = first
        var key = 10_000.0

        measure {
            for _ in 0..<10 {
                key += 1
                added += strokes(1, at: CGPoint(x: 20, y: 20), firstKey: key)
                coordinator.documentCanvas.drawing = PKDrawing(strokes: added)
                coordinator.canvasViewDrawingDidChange(coordinator.documentCanvas)
            }
        }
    }
}

@MainActor
final class LibrarySearchPerformanceTests: XCTestCase {
    static let typed = ["s", "se", "set", "sett", "setti", "settin", "setting", "settings", "settings ", "settings s",
                        "settings sc", "settings scr", "settings scre", "settings scree", "settings screen",
                        "m", "ma", "mac", "h", "he", "hea", "heart", "cloud.sun.rain", "t", "to", "tog", "toggle",
                        "a", "ar", "arr", "arro", "arrow", "checkout flow with coupons"]

    func testOneSearchEachKeystroke() {
        measure {
            for search in Self.typed { _ = AssetLibrary.searchEverywhere(search) }
        }
    }
}
