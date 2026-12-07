import CoreGraphics
import Foundation
@testable import Layer
import Testing

@Suite @MainActor struct ChipsTests {
    @Test func chipsAreReadFromWords() throws {
        let read = try #require(KindRoundTrip.read("filter chips: All / Vegan / Under 20 min [selected Vegan]"))
        #expect(read.kind == .chips)
        #expect(read.content[.options] == .texts(["All", "Vegan", "Under 20 min"]))
        #expect(read.content[.selection] == .number(1))
        let bare = try #require(KindRoundTrip.read("chips"))
        #expect(bare.content.value(of: try #require(ElementKind.chips.spec.property(.options)))
            == .texts(["All", "Popular", "New", "Nearby"]))
    }

    @Test func theyAreWrittenAsCapsuleButtonsThatScroll() throws {
        let code = KindRoundTrip.code(try KindRoundTrip.showcase(.chips))
        #expect(Array(code.prefix(6)) == [
            "ScrollView(.horizontal, showsIndicators: false) {",
            "HStack(spacing: 8) {",
            #"Button("All") {}"#,
            ".buttonStyle(.bordered)",
            ".tint(.secondary)",
            #"Button("Breakfast") {}"#,
        ])
        #expect(code[6] == ".buttonStyle(.borderedProminent)")
        #expect(code.contains(".buttonBorderShape(.capsule)"))
    }

    @Test func theyAreWrittenAsAChoicePickerShownAsChips() throws {
        let (_, components) = try KindRoundTrip.exported(try KindRoundTrip.showcase(.chips))
        let picker = try #require(components.first { $0["component"] as? String == "ChoicePicker" })
        #expect(picker["displayStyle"] as? String == "chips")
        #expect(picker["variant"] as? String == "mutuallyExclusive")
        #expect((picker["options"] as? [[String: String]])?.map { $0["label"] } == ["All", "Breakfast", "Lunch", "Dinner", "Desserts", "Drinks"])
        #expect(picker["value"] as? [String] == ["1"])
    }

    @Test func aForeignChoicePickerShownAsChipsIsReadAsChips() throws {
        let options = #"[{"label":"Any","value":"any"},{"label":"Open now","value":"open"},{"label":"Top rated","value":"top"}]"#
        let table: [(variant: String, chosen: String, selection: Double, diagnosed: Bool)] = [
            ("mutuallyExclusive", #"["open"]"#, 1, false),
            ("multipleSelection", #"["top","any"]"#, 2, true),
        ]
        for row in table {
            let lines = KindRoundTrip.foreign(#"{"id":"it","component":"ChoicePicker","displayStyle":"chips","variant":"\#(row.variant)","options":\#(options),"value":\#(row.chosen)}"#)
            let (chips, diagnostics) = try KindRoundTrip.imported(lines, trusting: false)
            #expect(chips.kind == .chips, Comment(rawValue: row.variant))
            #expect(chips.content[.options] == .texts(["Any", "Open now", "Top rated"]))
            #expect(chips.content[.selection] == .number(row.selection), Comment(rawValue: row.variant))
            #expect(diagnostics.contains { $0.reason == .nearestKind && $0.path == "variant" } == row.diagnosed,
                    "\(diagnostics)")
        }
        let checklist = KindRoundTrip.foreign(#"{"id":"it","component":"ChoicePicker","options":\#(options),"value":[]}"#)
        #expect(try KindRoundTrip.imported(checklist, trusting: false).leaf.kind == .radio)
    }

    @Test func siriAndTheLibraryAddThem() throws {
        let node = AddElementIntent.node(.chips, text: "Day / Week / Month", symbol: nil, colour: nil, look: "selected Week", in: nil)
        #expect(node.kind == .chips)
        #expect(node.content[.options] == .texts(["Day", "Week", "Month"]))
        #expect(node.content[.selection] == .number(1))
        let dropped = try #require(AssetLibrary.element(forComponent: "chips"))
        #expect(dropped.kind == .chips && dropped.frame.size == CGSize(width: 353, height: 32))
    }
}
