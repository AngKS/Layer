import SwiftUI

enum ZoomStops {
    nonisolated static let percents = [10, 15, 20, 25, 33, 50, 67, 75, 100, 125, 150, 200, 250, 300, 400]
    nonisolated static let menuLevels = [25, 50, 100, 200, 400]
    nonisolated static let pointsPerStop: CGFloat = 16
    nonisolated static let degreesPerStop = 10.0

    nonisolated private static let onStopTolerance = log(1.02)

    nonisolated static func scale(at index: Int) -> CGFloat {
        CGFloat(percents[min(max(index, 0), percents.count - 1)]) / 100
    }

    nonisolated static func nearestIndex(to scale: CGFloat) -> Int {
        guard scale > 0 else { return 0 }
        var best = 0
        var bestDistance = Double.infinity
        for index in percents.indices {
            let distance = abs(log(Double(scale / self.scale(at: index))))
            if distance < bestDistance {
                best = index
                bestDistance = distance
            }
        }
        return best
    }

    nonisolated static func step(from scale: CGFloat, by stops: Int) -> CGFloat {
        guard stops != 0, scale > 0 else { return self.scale(at: nearestIndex(to: scale)) }
        let nearest = nearestIndex(to: scale)
        let ratio = abs(log(Double(scale / self.scale(at: nearest))))
        if ratio <= onStopTolerance { return self.scale(at: nearest + stops) }
        let target: Int
        if stops > 0 {
            let above = percents.indices.first { self.scale(at: $0) > scale } ?? percents.count
            target = above + stops - 1
        } else {
            let below = percents.indices.last { self.scale(at: $0) < scale } ?? -1
            target = below + stops + 1
        }
        return self.scale(at: target)
    }

    nonisolated static func step(from scale: CGFloat, requested: CGFloat?, isGliding: Bool, by stops: Int) -> CGFloat {
        step(from: isGliding ? (requested ?? scale) : scale, by: stops)
    }

    @MainActor
    static func hover(_ scrubber: Scrubber, frame: CGRect, target: () -> Scrubber.Target) {
        if let hovered = scrubber.hovered, hovered.owner == .zoom, hovered.frame == frame { return }
        scrubber.hovered = target()
    }

    nonisolated private static let majorMarks: Set<Int> = {
        #if DEBUG
        ZoomWork.majorSetsBuilt += 1
        #endif
        return Set(menuLevels.compactMap { percents.firstIndex(of: $0) })
    }()

    @MainActor
    static func target(
        frame: CGRect,
        current: @escaping @MainActor () -> CGFloat,
        zoom: @escaping @MainActor (CGFloat) -> Void
    ) -> Scrubber.Target {
        #if DEBUG
        ZoomWork.targetsMade += 1
        #endif
        return Scrubber.Target(
            label: "Zoom",
            unit: "%",
            frame: frame,
            range: 0...CGFloat(percents.count - 1),
            get: { MainActor.assumeIsolated { CGFloat(nearestIndex(to: current())) } },
            set: { index in MainActor.assumeIsolated { zoom(scale(at: Int(index))) } },
            pointsPerStep: pointsPerStop,
            degreesPerStep: degreesPerStop,
            ticksEvery: 1,
            owner: .zoom,
            text: { percents[min(max(Int($0), 0), percents.count - 1)].description + "%" },
            majorMarks: majorMarks
        )
    }
}

#if DEBUG
enum ZoomWork {
    nonisolated(unsafe) static var targetsMade = 0
    nonisolated(unsafe) static var majorSetsBuilt = 0
}
#endif
