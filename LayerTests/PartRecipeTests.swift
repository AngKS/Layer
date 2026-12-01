import CoreGraphics
import Foundation
import Testing
@testable import Layer

/// Parts as recipe view types (plan 4, Task 3): a label, a row of parts each written only when its condition holds, a
/// spacer, a glyph and a tab bar, with secondary and tertiary colours and a line limit, from hand-made recipes.
@Suite struct PartRecipeTests {
    private func lines(_ name: String) -> [String] {
        HandMadeRecipes.lines(HandMadeRecipes.made(name))
    }

    @Test func aRowOfPartsIsWrittenInOrder() {
        #expect(lines("row") == [
            "HStack(spacing: 12) {",
            #"    Label("Notifications", systemImage: "bell")"#,
            "    Spacer()",
            #"    Text("On")"#,
            "        .foregroundStyle(.secondary)",
            "        .lineLimit(1)",
            #"    Image(systemName: "chevron.right")"#,
            "        .font(.footnote)",
            "        .foregroundStyle(.tertiary)",
            "}",
        ])
    }

    @Test func aPartIsWrittenOnlyWhenItsConditionHolds() {
        #expect(lines("row-plain") == [
            "HStack(spacing: 12) {",
            #"    Text("Notifications")"#,
            "    Spacer()",
            "}",
        ])
    }

    @Test func aTabBarLeafIsWrittenAsARowOfItems() {
        let written = lines("bar")
        #expect(written.first == "HStack(spacing: 0) {")
        #expect(written.last == "}")
        let blocks = written.indices.filter { written[$0] == "    VStack(spacing: 2) {" }
        #expect(blocks.count == 3)
        let styles = written.filter { $0.contains(".foregroundStyle(") }
        #expect(styles == ["        .foregroundStyle(.secondary)", "        .foregroundStyle(.tint)",
                           "        .foregroundStyle(.secondary)"])
        #expect(Array(written[1...7]) == [
            "    VStack(spacing: 2) {",
            #"        Image(systemName: "house")"#,
            #"        Text("Home")"#,
            "            .font(.caption2)",
            "    }",
            "        .frame(maxWidth: .infinity)",
            "        .foregroundStyle(.secondary)",
        ])
    }

    @Test func aTabBarIsKnownByItsRoot() {
        #expect(RecipePrinter.isTabBar(Recipe(root: HandMadeRecipes.bar, frame: .unwritten)))
        #expect(!RecipePrinter.isTabBar(Recipe(root: HandMadeRecipes.row, frame: .unwritten)))
        #expect(!RecipePrinter.sizesItself(Recipe(root: HandMadeRecipes.bar, frame: .unwritten), across: true))
        #expect(!RecipePrinter.sizesItself(Recipe(root: HandMadeRecipes.bar, frame: .unwritten), across: false))
        #expect(RecipePrinter.sizesItself(Recipe(root: HandMadeRecipes.row, frame: .unwritten), across: true))
        #expect(!RecipePrinter.sizesItself(Recipe(root: HandMadeRecipes.row, frame: .unwritten), across: false))
    }

    @Test func aConditionReadsTheNode() {
        let row = HandMadeRecipes.made("row"), plain = HandMadeRecipes.made("row-plain")
        func reading(_ made: HandMadeRecipes.Made) -> RecipeReading { RecipeReading(node: made.node, tokens: .standard) }
        #expect(reading(row).holds(.has("note"), at: .canvas))
        #expect(!reading(plain).holds(.has("note"), at: .canvas))
        #expect(reading(row).holds(.equals("end", .text("chevron")), at: .laidOut))
        #expect(!reading(plain).holds(.equals("end", .text("chevron")), at: .laidOut))
    }

    @Test func aRowBindsWhatItsPartsBind() {
        // Its parts' values, and the keys their conditions read.
        #expect(Recipe(root: HandMadeRecipes.row, frame: .unwritten).boundProperties == ["words", "mark", "note", "end"])
        #expect(Recipe(root: HandMadeRecipes.bar, frame: .unwritten).boundProperties == ["tabs", "chosen"])
    }

    /// A name SF Symbols doesn't have is written as the canvas draws it (`SystemSymbol.resolve`), and kept as given.
    @Test func anUnknownSymbolIsWrittenAsDrawn() {
        let drawn = SystemSymbol.resolve("nope.nope")
        #expect(drawn != "nope.nope")
        #expect(lines("unknown-row").contains("    Label(\"Notifications\", systemImage: \"\(drawn)\")"))
        #expect(lines("unknown-bar").contains("        Image(systemName: \"\(drawn)\")"))
        #expect(HandMadeRecipes.made("unknown-row").node.content.others["mark"] == .text("nope.nope"))
    }
}
