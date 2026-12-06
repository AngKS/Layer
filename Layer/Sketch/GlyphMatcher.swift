import CoreGraphics
import Foundation

struct GlyphExample: Codable, Sendable {
    var glyph: String
    var strokes: [[[Double]]]
}

enum GlyphMatcher {
    static let resamplePoints = 32

    nonisolated(unsafe) static var templatesFileOverride: URL?

    private static func loadTemplates() -> [GlyphExample] {
        let url = templatesFileOverride ?? Bundle.main.url(forResource: "GlyphTemplates", withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url),
              let examples = try? JSONDecoder().decode([GlyphExample].self, from: data)
        else { return [] }
        return examples
    }

    private static let normalizedTemplates: [(glyph: String, cloud: [CGPoint])] = loadTemplates().map {
        (glyph: $0.glyph, cloud: normalize($0.strokes.map { $0.map { CGPoint(x: $0[0], y: $0[1]) } }))
    }

    static func match(_ strokes: [[CGPoint]]) -> (glyph: String, confidence: Double)? {
        match(strokes, against: normalizedTemplates)
    }

    static func match(_ strokes: [[CGPoint]], against templates: [(glyph: String, cloud: [CGPoint])]) -> (glyph: String, confidence: Double)? {
        guard !templates.isEmpty else { return nil }
        let cloud = normalize(strokes)
        guard !cloud.isEmpty else { return nil }
        var best: (glyph: String, distance: Double)?
        for template in templates {
            let distance = cloudDistance(cloud, template.cloud)
            if best == nil || distance < best!.distance {
                best = (template.glyph, distance)
            }
        }
        guard let best else { return nil }
        let confidence = max(0, 1 - best.distance / 0.6)
        return (best.glyph, confidence)
    }

    static func normalize(_ strokes: [[CGPoint]]) -> [CGPoint] {
        let points = strokes.flatMap(\.self)
        guard points.count >= 2 else { return points }
        let resampled = resample(points, to: resamplePoints)
        guard !resampled.isEmpty else { return [] }
        let centroid = resampled.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
            .applying(CGAffineTransform(scaleX: 1 / CGFloat(resampled.count), y: 1 / CGFloat(resampled.count)))
        let centered = resampled.map { CGPoint(x: $0.x - centroid.x, y: $0.y - centroid.y) }
        let bounds = centered.boundingBox
        let scale = max(bounds.width, bounds.height, 1e-6)
        return centered.map { CGPoint(x: $0.x / scale, y: $0.y / scale) }
    }

    private static func resample(_ points: [CGPoint], to count: Int) -> [CGPoint] {
        guard points.count >= 2, count >= 2 else { return points }
        let total = zip(points, points.dropFirst()).reduce(CGFloat(0)) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        guard total > 0 else { return Array(repeating: points[0], count: count) }
        let step = total / CGFloat(count - 1)

        var result: [CGPoint] = [points[0]]
        var current = points[0]
        var index = 0
        var distanceToNext = step

        while result.count < count, index < points.count - 1 {
            let next = points[index + 1]
            let segment = hypot(next.x - current.x, next.y - current.y)
            if segment < distanceToNext {
                distanceToNext -= segment
                current = next
                index += 1
            } else {
                let t = segment > 0 ? distanceToNext / segment : 0
                current = CGPoint(x: current.x + (next.x - current.x) * t, y: current.y + (next.y - current.y) * t)
                result.append(current)
                distanceToNext = step
            }
        }
        while result.count < count { result.append(points.last!) }
        return result
    }

    static func cloudDistance(_ a: [CGPoint], _ b: [CGPoint]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return .infinity }
        let n = a.count
        let step = max(1, Int(pow(Double(n), 0.5)))
        var best = Double.infinity
        var start = 0
        while start < n {
            best = min(best, greedyMatch(a, b, startingAt: start))
            best = min(best, greedyMatch(b, a, startingAt: start))
            start += step
        }
        return best / Double(n)
    }

    private static func greedyMatch(_ from: [CGPoint], _ to: [CGPoint], startingAt start: Int) -> Double {
        let n = from.count
        var matched = [Bool](repeating: false, count: n)
        var sum = 0.0
        var i = start
        var step = 0
        repeat {
            var minDistance = Double.infinity
            var bestIndex = -1
            for j in 0..<n where !matched[j] {
                let d = Double(hypot(from[i].x - to[j].x, from[i].y - to[j].y))
                if d < minDistance { minDistance = d; bestIndex = j }
            }
            guard bestIndex >= 0 else { break }
            matched[bestIndex] = true
            let weight = 1 - Double((i - start + n) % n) / Double(n)
            sum += weight * minDistance
            i = (i + 1) % n
            step += 1
        } while i != start && step < n
        return sum
    }
}
