import CoreGraphics
import Foundation
@testable import Layer
import Testing

private final class BundleMarker {}

private struct Found {
    var fixture: StructureFixture
    var label: String
    var decision: String
    var seconds: Double
}

@Suite("Structure fixtures")
struct StructureFixtureTests {
    private static let fixtures: [StructureFixture] = {
        guard let directory = Bundle(for: BundleMarker.self).resourceURL,
              let loaded = try? StructureBenchmark.load(from: directory)
        else { return [] }
        return loaded
    }()

    private static func run(_ fixtures: [StructureFixture]) -> [Found] {
        fixtures.map { fixture in
            let found = StructureBenchmark.run(fixture)
            return Found(fixture: fixture, label: found.label, decision: found.decision, seconds: found.passSeconds)
        }
    }

    @Test func theStructureFixturesLoaded() throws {
        #expect(Self.fixtures.count == 32)
        #expect(Dictionary(grouping: Self.fixtures, by: \.variant).mapValues(\.count)
            == [.clean: 9, .jittered: 8, .noisy: 7, .nearMiss: 8])
        #expect(Dictionary(grouping: Self.fixtures.filter { $0.variant != .nearMiss }, by: \.label).mapValues(\.count)
            == ["row": 8, "column": 6, "grid": 6, "card": 4])
        let directory = try #require(Bundle(for: BundleMarker.self).resourceURL)
        #expect(try SketchFixtureCorpus.load(from: directory).count == 156)
    }

    @Test func cleanAndJitteredFixturesBecomeTheirStructure() {
        let drawn = Self.run(Self.fixtures.filter { $0.variant == .clean || $0.variant == .jittered })
        #expect(drawn.count == 17)
        let wrong = drawn.filter { $0.label != $0.fixture.label || $0.decision != $0.fixture.expected }
        #expect(wrong.isEmpty, "\(wrong.map { "\($0.fixture.id): \($0.label) \($0.decision)" })")
    }

    @Test func nearMissesNeverGroup() {
        let misses = Self.run(Self.fixtures.filter { $0.variant == .nearMiss })
        #expect(misses.count == 8)
        let grouped = misses.filter { $0.decision != "none" }
        #expect(grouped.isEmpty, "\(grouped.map { "\($0.fixture.id): \($0.label) \($0.decision)" })")
    }

    @Test func noisyFixturesAreNeverTheWrongStructure() {
        let noisy = Self.run(Self.fixtures.filter { $0.variant == .noisy })
        #expect(noisy.count == 7)
        let wrong = noisy.filter { $0.label != $0.fixture.label && $0.label != "none" }
        #expect(wrong.isEmpty, "\(wrong.map { "\($0.fixture.id): \($0.label) \($0.decision)" })")
    }

    private func nearMiss(_ name: String) throws -> StructureFixture {
        try #require(Self.fixtures.first { $0.id == "structure-near_\(name)" })
    }

    private func control(_ name: String, becomes label: String, change: (inout StructureFixture) -> Void) throws {
        let miss = try nearMiss(name)
        #expect(StructureBenchmark.run(miss).decision == "none", "\(name) is none as drawn")
        var changed = miss
        change(&changed)
        let found = StructureBenchmark.run(changed)
        #expect(found.label == label && found.decision != "none", "\(name), the one cause changed back: \(found.label) \(found.decision)")
    }

    @Test func heightsTwoAndAHalfTimesApartGroupWhenTheyAreAlike() throws {
        try control("heights_2_5_apart", becomes: "row") { $0.existing[0].frame[1] = 340; $0.existing[0].frame[3] = 70 }
    }

    @Test func aLockedDividerBetweenTextsGroupsWhenItIsNotLocked() throws {
        try control("locked_divider_between_texts", becomes: "column") { $0.existing[2].locked = false }
    }

    @Test func aColumnEdgeSixPointsOffGroupsWhenItIsNotOff() throws {
        try control("column_edge_6_off", becomes: "column") { $0.existing[0].frame[0] = 28; $0.existing[1].frame[0] = 28 }
    }

    @Test func twoThingsFortyPointsApartGroupWhenTheyAreCloser() throws {
        try control("two_things_40_apart", becomes: "row") { $0.existing[0].frame[0] = 210 }
    }

    @Test func anOutlineHalfOverATextTakesOnlyWhatItEncloses() throws {
        let miss = try nearMiss("outline_half_over_a_text")
        let drawn = StructureBenchmark.place(miss)
        let card = try #require(drawn.content.screens[0].root.children.first { drawn.cards.contains($0.id) })
        #expect(card.kind == .card)
        #expect(card.children.map(\.kind) == [.title, .body])
        #expect(drawn.content.screens[0].root.children.contains { $0.kind == .text })

        var inside = miss
        inside.existing[2].frame[1] = 186
        let whole = StructureBenchmark.place(inside)
        let held = try #require(whole.content.screens[0].root.children.first { whole.cards.contains($0.id) })
        #expect(held.children.map(\.kind) == [.title, .body, .text])
    }

    @Test func printsTheStructureReport() {
        let found = Self.run(Self.fixtures)
        let asExpected = found.filter { $0.fixture.isAsExpected(label: $0.label, decision: $0.decision) }
        let grouped = found.filter { $0.fixture.variant == .nearMiss && $0.decision != "none" }
        let times = found.map(\.seconds).sorted()
        func percentile(_ fraction: Double) -> Double {
            guard !times.isEmpty else { return 0 }
            return times[min(times.count - 1, max(0, Int((Double(times.count) * fraction).rounded(.up)) - 1))]
        }
        print("=== Structure benchmark (Simulator) ===")
        print("structure: \(found.count) fixtures, \(asExpected.count) as expected, near misses grouped \(grouped.count)")
        for kind in ["row", "column", "grid", "card", "none"] {
            let ofKind = found.filter { $0.label == kind }
            print("  found \(kind): \(ofKind.count) (\(ofKind.filter { $0.decision == "apply" }.count) applied, "
                + "\(ofKind.filter { $0.decision == "offer" }.count) offered)")
        }
        print("Pass p50/p95: \(String(format: "%.4f", percentile(0.5) * 1000))ms / \(String(format: "%.4f", percentile(0.95) * 1000))ms")
        #expect(found.count == 32)
        #expect(asExpected.count == 32)
        #expect(grouped.isEmpty)
    }
}
