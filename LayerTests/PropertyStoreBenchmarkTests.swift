import Foundation
import Testing
@testable import Layer

/// What a node's content costs to compare, read, open and save, on the capped large design (49 screens of
/// `StoreChangeBenchmarkTests.largeDesign`, 4,994 nodes), as a baseline for plan 1's keyed store of properties. It runs
/// only when `LAYER_BENCHMARK` is set (`TEST_RUNNER_LAYER_BENCHMARK=1` on the `xcodebuild` command line) and prints a
/// `BENCH properties <op> p50=<ms> p95=<ms>` line for each.
@MainActor
@Suite("Property store benchmark", .serialized, .enabled(if: ProcessInfo.processInfo.environment["LAYER_BENCHMARK"] != nil))
struct PropertyStoreBenchmarkTests {
    private static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1e3 + Double(duration.components.attoseconds) / 1e15
    }

    private static func percentiles(_ times: [Double]) -> (p50: Double, p95: Double) {
        let sorted = times.sorted()
        return (sorted[sorted.count / 2], sorted[Int((Double(sorted.count) * 0.95).rounded(.up)) - 1])
    }

    private static func measure(_ name: String, runs: Int, _ operation: () throws -> Void) rethrows -> (p50: Double, p95: Double) {
        var times: [Double] = []
        for _ in 0..<runs {
            let start = ContinuousClock.now
            try operation()
            times.append(milliseconds(ContinuousClock.now - start))
        }
        let result = percentiles(times)
        print(String(format: "BENCH properties %@ p50=%.3f p95=%.3f", name, result.p50, result.p95))
        return result
    }

    private static func nodes(_ tree: TreeContent) -> [LayerNode] {
        func flatten(_ node: LayerNode) -> [LayerNode] { [node] + node.children.flatMap(flatten) }
        return tree.screens.flatMap { flatten($0.root) } + tree.canvas.flatMap(flatten)
    }

    /// Two copies of the design, each decoded from its encoding: equal, and sharing no storage.
    private static func twoCopies() throws -> (TreeContent, TreeContent) {
        let tree = StoreChangeBenchmarkTests.largeDesign(screens: 49)
        let data = try TreeManifest.encode(tree, fileName: "Large")
        return (try TreeManifest.decode(data).content, try TreeManifest.decode(data).content)
    }

    @Test func nodeEquality() throws {
        let (first, second) = try Self.twoCopies()
        #expect(Self.nodes(first).count == 4_994)
        var equal = false
        let result = Self.measure("equality", runs: 50) { equal = first == second }
        #expect(equal)
        #expect(result.p95.isFinite && result.p95 < 1000)
    }

    @Test func readingEveryText() throws {
        let (copy, _) = try Self.twoCopies()
        let nodes = Self.nodes(copy)
        var total = 0
        let result = Self.measure("text", runs: 50) { total = nodes.reduce(0) { $0 + $1.content.text.utf8.count } }
        #expect(total > 0)
        #expect(result.p95.isFinite && result.p95 < 1000)
    }

    @Test func openingAndSaving() throws {
        let tree = StoreChangeBenchmarkTests.largeDesign(screens: 49)
        let data = try TreeManifest.encode(tree, fileName: "Large")
        _ = try TreeManifest.decode(data)
        _ = try TreeManifest.encode(tree, fileName: "Large")
        let decode = try Self.measure("decode", runs: 10) { _ = try TreeManifest.decode(data) }
        let encode = try Self.measure("encode", runs: 10) { _ = try TreeManifest.encode(tree, fileName: "Large") }
        #expect(decode.p95.isFinite && decode.p95 < 1000)
        #expect(encode.p95.isFinite && encode.p95 < 1000)
    }
}
