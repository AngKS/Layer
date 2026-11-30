import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import Layer

/// What writing a design's code and drawing every kind cost, measured before recipes (plan 2, Task 1) and again at the
/// plan's end. It runs only when `LAYER_BENCHMARK` is set (`TEST_RUNNER_LAYER_BENCHMARK=1` on the `xcodebuild` command
/// line) and prints `BENCH recipes <what> p50=<ms> p95=<ms>` lines.
@MainActor
@Suite("Recipe benchmark", .serialized, .enabled(if: ProcessInfo.processInfo.environment["LAYER_BENCHMARK"] != nil))
struct RecipeBenchmarkTests {
    private static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1e3 + Double(duration.components.attoseconds) / 1e15
    }

    /// `warmUps` untimed runs, then `runs` timed ones, printed as a BENCH line.
    private static func measure(_ name: String, warmUps: Int, runs: Int, _ operation: () -> Void) {
        for _ in 0..<warmUps { operation() }
        var times: [Double] = []
        for _ in 0..<runs {
            let start = ContinuousClock.now
            operation()
            times.append(milliseconds(ContinuousClock.now - start))
        }
        let sorted = times.sorted()
        let p50 = sorted[sorted.count / 2], p95 = sorted[Int((Double(sorted.count) * 0.95).rounded(.up)) - 1]
        print(String(format: "BENCH recipes %@ p50=%.3f p95=%.3f", name, p50, p95))
    }

    @Test func writingALargeDesignsCode() {
        let design = StoreChangeBenchmarkTests.largeDesign(screens: 49)
        var bytes = 0
        Self.measure("code", warmUps: 1, runs: 10) {
            bytes = SwiftUICodeGenerator.files(for: design, settings: CodeSettings()).reduce(0) { $0 + $1.source.count }
        }
        Self.measure("code-exact", warmUps: 1, runs: 10) {
            bytes = SwiftUICodeGenerator.files(for: design, settings: CodeSettings(layout: .absolute)).reduce(0) { $0 + $1.source.count }
        }
        #expect(bytes > 0)
    }

    @Test func drawingEveryKind() throws {
        // The showcase's 15 screen leaves six times over: 90 leaves, fresh ids, in a free group.
        let leaves = PropertyShowcase.leaves().filter { $0.kind != .stickyNote }
        var children: [LayerNode] = []
        for copy in 0..<6 {
            for var leaf in leaves {
                leaf.id = UUID()
                leaf.frame.origin.x += 240 * CGFloat(copy)
                children.append(leaf)
            }
        }
        #expect(children.count == 90)
        let group = LayerNode.container(frame: CGRect(x: 0, y: 0, width: 1500, height: 900), children: children)
        let library = ImageLibrary()
        Self.measure("draw", warmUps: 3, runs: 30) {
            let renderer = ImageRenderer(content: NodeView(node: group).environment(library))
            renderer.scale = 1
            _ = renderer.cgImage
        }
    }
}
