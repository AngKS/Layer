import CoreGraphics
import Foundation

struct ScoredReading: Sendable, Equatable {
    var reading: SketchReading
    var score: Double
}

func smoothGate(_ value: Double, softness: Double) -> Double {
    guard softness > 0 else { return value >= 0 ? 1 : 0 }
    return 1 / (1 + exp(-value / softness))
}

func smoothRange(_ value: Double, range: ClosedRange<Double>, softness: Double) -> Double {
    let distance: Double
    if value < range.lowerBound {
        distance = range.lowerBound - value
    } else if value > range.upperBound {
        distance = value - range.upperBound
    } else {
        return 1
    }
    let scaled = distance / max(softness, 1e-6)
    return exp(-scaled * scaled)
}
private func smoothRange(_ value: Double, range: ClosedRange<CGFloat>, softness: Double) -> Double {
    smoothRange(value, range: Double(range.lowerBound)...Double(range.upperBound), softness: softness)
}

extension SketchRequest {
    var scoredReadings: [ScoredReading] {
        if case .scratch = observation.form { return [ScoredReading(reading: .scratchOut, score: 1)] }
        switch placement {
        case .openCanvas:
            let bounds = observation.bounds
            switch observation.form {
            case .enclosure(_, .none) where bounds.height >= bounds.width * SketchConventions.tallRatio && bounds.height >= 160:
                return [ScoredReading(reading: .screen, score: 1)]
            case .enclosure where min(bounds.width, bounds.height) >= SketchConventions.noteSide:
                return [ScoredReading(reading: .element(.stickyNote), score: 1)]
            case .wave, .stackedLines:
                return bounds.width >= max(bounds.height, 40) ? [ScoredReading(reading: .element(.text), score: 1)] : []
            default:
                return recognizedText != nil ? [ScoredReading(reading: .element(.text), score: 1)] : []
            }
        case .onScreen(let local, let existing, let size):
            return Self.onScreenScoredReadings(
                form: observation.form, local: local, existing: existing, size: size, strokes: strokes, recognizedText: recognizedText
            )
        }
    }

    private static func onScreenScoredReadings(
        form: SketchObservation.Form, local: CGRect, existing: [ExistingElement], size: CGSize, strokes: [[CGPoint]], recognizedText: String?
    ) -> [ScoredReading] {
        switch form {
        case .enclosure(let roundness, let inner):
            if local.width / max(local.height, 1) >= SketchConventions.progressRatio, local.height <= SketchConventions.progressHeight {
                return [ScoredReading(reading: .element(.progress), score: 1)]
            }
            if local.width / size.width < SketchConventions.smallFraction {
                return smallControlScoredReadings(local: local, size: size, roundness: roundness, inner: inner)
            }
            if inner == .cross {
                return [ScoredReading(reading: .element(.image), score: 1)]
            }
            let readings = bigEnclosureScoredReadings(ratio: Double(local.width / max(local.height, 1)), roundness: roundness)
            return withCardReading(to: readings, local: local, existing: existing)
        case .stackedLines:
            return [ScoredReading(reading: .element(.body), score: 1)]
        case .line:
            return [ScoredReading(reading: .element(.divider), score: 1)]
        case .wave, .scribble:
            guard local.width >= local.height else { return [] }
            let squiggle = squiggleScoredReadings(local: local, existing: existing, size: size, recognizedText: recognizedText)
            guard recognizedText == nil else { return squiggle }
            return glyphRescuedSmallControl(local: local, size: size, strokes: strokes, otherwise: squiggle)
        case .scratch:
            return [ScoredReading(reading: .scratchOut, score: 1)]
        }
    }

    private static func glyphRescuedSmallControl(
        local: CGRect, size: CGSize, strokes: [[CGPoint]], otherwise squiggle: [ScoredReading]
    ) -> [ScoredReading] {
        guard local.width / size.width < SketchConventions.smallFraction, max(local.width, local.height) <= 60,
              let match = GlyphMatcher.match(strokes), match.confidence > 0.5
        else { return squiggle }
        let rescued: [ScoredReading]
        switch match.glyph {
        case "circle", "dot":
            rescued = smallControlScoredReadings(local: local, size: size, roundness: 1, inner: .none)
        case "square":
            rescued = smallControlScoredReadings(local: local, size: size, roundness: 0.2, inner: .none)
        default:
            return squiggle
        }
        let weighted = rescued.map { ScoredReading(reading: $0.reading, score: $0.score * match.confidence) }
        return (weighted + squiggle).sorted { $0.score > $1.score }
    }

    private static func withCardReading(to readings: [ScoredReading], local: CGRect, existing: [ExistingElement]) -> [ScoredReading] {
        let enclosed = existing.filter { element in
            let area = element.frame.width * element.frame.height
            guard area > 0 else { return false }
            let inside = element.frame.intersection(local)
            return !inside.isNull && Double(inside.width * inside.height / area) >= StructureConventions.enclosedShare
        }.count
        switch enclosed {
        case 0:
            return readings
        case 1:
            return (readings + [ScoredReading(reading: .element(.card), score: SketchConventions.cardAroundOne)])
                .sorted { $0.score > $1.score }
        default:
            let others = readings.map { ScoredReading(reading: $0.reading, score: $0.score * SketchConventions.cardElsewhere) }
            return ([ScoredReading(reading: .element(.card), score: SketchConventions.cardAroundSeveral)] + others)
                .sorted { $0.score > $1.score }
        }
    }

    private static func bigEnclosureScoredReadings(ratio: Double, roundness: Double) -> [ScoredReading] {
        let wideBand = SketchConventions.wideBand
        let wideSoftness = Double(wideBand.upperBound - wideBand.lowerBound) / 4
        let imageLean = smoothGate(Double(SketchConventions.wideRatio) - ratio, softness: wideSoftness)

        let pillBand = SketchConventions.pillBand
        let pillSoftness = (pillBand.upperBound - pillBand.lowerBound) / 4
        let buttonLean = smoothGate(roundness - SketchConventions.pillRoundness, softness: pillSoftness)

        var out: [ScoredReading] = []
        if ratio <= Double(wideBand.upperBound) {
            out.append(.init(reading: .element(.image), score: imageLean))
        }
        if ratio >= Double(wideBand.lowerBound) {
            if roundness >= pillBand.lowerBound {
                out.append(.init(reading: .element(.button), score: (1 - imageLean) * buttonLean))
            }
            if roundness <= pillBand.upperBound {
                out.append(.init(reading: .element(.textField), score: (1 - imageLean) * (1 - buttonLean)))
            }
        }
        return out.sorted { $0.score > $1.score }
    }

    private static func smallControlScoredReadings(
        local: CGRect, size: CGSize, roundness: Double, inner: SketchObservation.InnerMark
    ) -> [ScoredReading] {
        let ratio = Double(local.width / max(local.height, 1))
        let fraction = Double(local.width / size.width)

        let tiny = smoothGate(Double(SketchConventions.tinyFraction) - fraction, softness: 0.02)
        let squarish = smoothRange(ratio, range: SketchConventions.roundRatio, softness: 0.1)
        let round = smoothGate(roundness - SketchConventions.circleRoundness, softness: 0.1)
        let toggleShaped = smoothRange(ratio, range: SketchConventions.toggleRatio, softness: 0.15)
        let toggleRound = smoothGate(roundness - SketchConventions.pillRoundness, softness: 0.1)
        let radioByItself = smoothGate(Double(SketchConventions.radioFraction) - fraction, softness: 0.012)
        let withinImageWidth = smoothGate(Double(SketchConventions.wideBand.upperBound) - ratio, softness: 0.3)

        let hasCross = inner == .cross
        let dotOrDefault = inner == .dot ? 1.0 : (inner == .none ? radioByItself : 0)
        let radioClaim = tiny * dotOrDefault * round

        var scores: [ElementKind: Double] = [:]
        scores[.image] = hasCross ? round : (1 - toggleShaped) * withinImageWidth * (1 - squarish)
        scores[.checkbox] = tiny * squarish * (1 - round) * (1 - radioClaim)
        scores[.radio] = hasCross ? 0 : tiny * squarish * round * dotOrDefault
        scores[.avatar] = hasCross ? 0 : squarish * round * (1 - radioClaim)
        scores[.toggle] = toggleShaped * toggleRound
        scores[.textField] = hasCross ? 0 : (1 - toggleShaped) * (1 - squarish) * (1 - withinImageWidth * 0.6)

        return scores.compactMap { kind, score in score > 0.02 ? ScoredReading(reading: .element(kind), score: score) : nil }
            .sorted { $0.score > $1.score }
    }

    private static func squiggleScoredReadings(local: CGRect, existing: [ExistingElement], size: CGSize, recognizedText: String?) -> [ScoredReading] {
        let widthFraction = Double(local.width / size.width)
        let shortBand = SketchConventions.shortBand
        let softness = Double(shortBand.upperBound - shortBand.lowerBound) / 4
        let ratio = Double(local.width / max(local.height, 1))
        let squiggleShape = recognizedText != nil ? 1 : smoothGate(ratio - 1.8, softness: 0.35)

        guard widthFraction <= Double(shortBand.upperBound) + softness * 2 else {
            return [ScoredReading(reading: .element(.body), score: squiggleShape)]
        }
        var titleLean = smoothGate(Double(SketchConventions.shortFraction) - widthFraction, softness: softness)
        let hasTitle = existing.contains { $0.kind == .title }
        if hasTitle {
            titleLean *= 0.15
        } else if local.midY > size.height * 0.4 {
            titleLean *= 0.5
        }
        return [
            ScoredReading(reading: .element(.title), score: titleLean * squiggleShape),
            ScoredReading(reading: .element(.body), score: (1 - titleLean) * squiggleShape),
        ].sorted { $0.score > $1.score }
    }
}
