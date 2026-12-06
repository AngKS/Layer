import CoreGraphics
import Foundation

struct ShapeBuckets {
    private static let side: CGFloat = 64
    private static let widest = 64

    private let count: Int
    private var buckets: [Int: [Int]] = [:]
    private var everywhere: [Int] = []

    init(_ shapes: [CGRect]) {
        count = shapes.count
        for (index, shape) in shapes.enumerated() {
            guard let span = Self.span(of: shape), span.x.count * span.y.count <= Self.widest else {
                everywhere.append(index)
                continue
            }
            for x in span.x {
                for y in span.y { buckets[Self.key(x, y), default: []].append(index) }
            }
        }
    }

    func contains(near box: CGRect, where test: (Int) -> Bool) -> Bool {
        guard let span = Self.span(of: box), span.x.count * span.y.count <= count else {
            return (0..<count).contains(where: test)
        }
        if everywhere.contains(where: test) { return true }
        for x in span.x {
            for y in span.y {
                if let near = buckets[Self.key(x, y)], near.contains(where: test) { return true }
            }
        }
        return false
    }

    private static func span(of rect: CGRect) -> (x: ClosedRange<Int>, y: ClosedRange<Int>)? {
        guard !rect.isNull, let minX = bucket(rect.minX), let maxX = bucket(rect.maxX), let minY = bucket(rect.minY),
              let maxY = bucket(rect.maxY) else { return nil }
        return (minX...maxX, minY...maxY)
    }

    private static func bucket(_ value: CGFloat) -> Int? {
        let bucket = (value / side).rounded(.down)
        return bucket.isFinite && abs(bucket) < 1_000_000 ? Int(bucket) : nil
    }

    private static func key(_ x: Int, _ y: Int) -> Int { x << 32 | (y & 0xFFFF_FFFF) }
}
