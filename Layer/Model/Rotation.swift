import CoreGraphics
import Foundation

enum Rotation {
    static func normalized(_ degrees: Double) -> Double {
        guard degrees.isFinite else { return 0 }
        let wrapped = degrees.truncatingRemainder(dividingBy: 360)
        let kept = wrapped < 0 ? wrapped + 360 : wrapped
        return kept >= 360 ? 0 : kept
    }

    static func shown(_ degrees: Double) -> Double {
        normalized(degrees.rounded())
    }

    static func kept(_ degrees: Double) -> Double? {
        let kept = normalized(degrees)
        return kept < 0.0001 || kept > 360 - 0.0001 ? nil : kept
    }

    static func snapped(_ degrees: Double, every step: Double = 45, within tolerance: Double = 4) -> (degrees: Double, isSnapped: Bool) {
        let angle = normalized(degrees)
        let nearest = (angle / step).rounded() * step
        if abs(angle - nearest) <= tolerance {
            return (normalized(nearest), true)
        }
        return (angle, false)
    }

    static func shortestTurn(from: Double, to: Double) -> Double {
        let turn = normalized(to - from)
        return turn > 180 ? turn - 360 : turn
    }
}

extension Viewport {
    func viewShape(for canvas: TurnedRect) -> TurnedRect {
        TurnedRect(rect: viewRect(for: canvas.rect), degrees: canvas.degrees)
    }
}

