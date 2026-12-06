import CoreGraphics
import Foundation
import PencilKit

enum HandwritingRecognizer {
    private static let shared = Reader(recognizer: PKStrokeRecognizer())

    static func recognize(_ strokes: [[CGPoint]]) async -> String? {
        await recognize(strokes, with: shared)
    }

    static func recognize(_ strokes: [[CGPoint]], with reader: Reader) async -> String? {
        guard !strokes.isEmpty else { return nil }
        guard let text = await reader.read(makeDrawing(strokes)) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    actor Reader {
        private let recognizer: any StrokeTextRecognizing
        private var last: Task<String?, Never>?

        init(recognizer: any StrokeTextRecognizing) {
            self.recognizer = recognizer
        }

        func read(_ drawing: PKDrawing) async -> String? {
            let previous = last
            let read = Task { [recognizer] in
                _ = await previous?.value
                await recognizer.updateDrawing(drawing)
                return await recognizer.recognizedText(strokeIDs: nil)
            }
            last = read
            return await read.value
        }
    }

    private static func makeDrawing(_ strokes: [[CGPoint]]) -> PKDrawing {
        let ink = PKInk(.monoline)
        let now = Date()
        let pkStrokes: [PKStroke] = strokes.enumerated().compactMap { index, points in
            guard points.count >= 2 else { return nil }
            let controlPoints = points.enumerated().map { offset, point in
                PKStrokePoint(
                    location: point, timeOffset: Double(offset) * 0.008, size: CGSize(width: 2, height: 2),
                    opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
                )
            }
            let path = PKStrokePath(controlPoints: controlPoints, creationDate: now.addingTimeInterval(Double(index) * 0.001))
            return PKStroke(ink: ink, path: path)
        }
        return PKDrawing(strokes: pkStrokes)
    }
}

protocol StrokeTextRecognizing: Sendable {
    func updateDrawing(_ drawing: PKDrawing) async
    func recognizedText(strokeIDs: Set<UUID>?) async -> String?
}

extension PKStrokeRecognizer: StrokeTextRecognizing {}
