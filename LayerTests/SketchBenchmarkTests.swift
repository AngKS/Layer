import CoreGraphics
import Foundation
@testable import Layer
import Testing

@Suite("Sketch benchmark (rules)")
struct SketchBenchmarkTests {
    private static let fixtures: [SketchFixture] = {
        let bundle = Bundle(for: BundleMarker.self)
        guard let resourceURL = bundle.resourceURL,
              let loaded = try? SketchFixtureCorpus.load(from: resourceURL)
        else { return [] }
        return loaded
    }()

    @Test func theFixtureCorpusLoaded() {
        #expect(Self.fixtures.count > 100, "expected the generated corpus (156 fixtures as of Step B); got \(Self.fixtures.count)")
    }

    @Test func everyCleanFixtureReadsCorrectly() async {
        let clean = Self.fixtures.filter { $0.variant == .clean }
        let cases = await SketchBenchmarkRunner.runRulesOnly(clean)
        let wrong = cases.filter { $0.observed && $0.finalReading != $0.expected }
        #expect(wrong.isEmpty, "clean fixtures the rules misread: \(wrong.map { "\($0.fixture.id) -> \($0.finalReading)" })")
    }

    @Test func aFinalReadingThatWasntEscalatedIsAlwaysOneOfTheCandidates() async {
        let cases = await SketchBenchmarkRunner.runRulesOnly(Self.fixtures)
        let impossible = cases.filter { $0.observed && !$0.candidates.isEmpty && !$0.candidates.contains($0.finalReading) }
        #expect(impossible.isEmpty, "the rules gave a reading outside the sketch's own candidates: \(impossible.map(\.fixture.id))")
    }

    @Test func printsTheFullBenchmarkReport() async {
        let cases = await SketchBenchmarkRunner.runRulesOnly(Self.fixtures)
        let report = SketchBenchmarkMetrics.report(for: cases)
        print("=== Sketch benchmark: rules only (Simulator) ===")
        print("Total cases: \(report.totalCases)")
        print("Overall accuracy: \(String(format: "%.1f", report.overallAccuracy * 100))%")
        print("Candidate-set recall: \(String(format: "%.1f", report.candidateRecall * 100))%")
        print("Top-3 recall: \(String(format: "%.1f", report.top3Recall * 100))%")
        print("Escalation rate: \(String(format: "%.1f", report.escalationRate * 100))%")
        print("Rules latency p50/p95: \(String(format: "%.4f", report.rulesLatency.p50 * 1000))ms / \(String(format: "%.4f", report.rulesLatency.p95 * 1000))ms")
        print("BENCH sketch accuracy overall=\(String(format: "%.1f", report.overallAccuracy * 100))% candidateRecall=\(String(format: "%.1f", report.candidateRecall * 100))% top3=\(String(format: "%.1f", report.top3Recall * 100))% escalation=\(String(format: "%.1f", report.escalationRate * 100))% cases=\(report.totalCases)")
        if let handwriting = report.handwritingLatency {
            print("Handwriting recognizer latency p50/p95: \(handwriting.p50 * 1000)ms / \(handwriting.p95 * 1000)ms")
        }
        for kind in report.perKind {
            print("  \(kind.label): \(kind.correct)/\(kind.total) (\(String(format: "%.1f", kind.accuracy * 100))%)")
        }
        for (pair, accuracy) in report.pairAccuracy.sorted(by: { $0.key < $1.key }) {
            print("  pair \(pair): \(String(format: "%.1f", accuracy * 100))%")
        }
        for confusion in report.confusions {
            print("  confusion \(confusion.expected) -> \(confusion.got): \(confusion.count)")
        }
        #expect(report.overallAccuracy > 0.6)
    }
}

private final class BundleMarker {}
