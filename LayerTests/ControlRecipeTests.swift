import CoreGraphics
import Foundation
import Testing
@testable import Layer

/// Controls as recipe view types (plan 4, Task 2): a segmented and a menu picker, labeled content, a slider and a
/// stepper, written as the native controls from hand-made recipes, with a valid range whatever they hold.
@Suite struct ControlRecipeTests {
    private func lines(_ name: String, frames: [String] = []) -> [String] {
        HandMadeRecipes.lines(HandMadeRecipes.made(name), frames: frames)
    }

    @Test func aSegmentedPickerIsWrittenWithATaggedTextPerSegment() {
        #expect(lines("segmented", frames: [".frame(width: 300, height: 32)"]) == [
            #"Picker("Period", selection: .constant(1)) {"#,
            #"    Text("Day").tag(0)"#,
            #"    Text("Week").tag(1)"#,
            #"    Text("Month").tag(2)"#,
            "}",
            "    .pickerStyle(.segmented)",
            "    .labelsHidden()",
            "    .frame(width: 300, height: 32)",
        ])
    }

    @Test func aMenuPickerIsWrittenInsideLabeledContent() {
        let written = lines("menu")
        #expect(written == [
            #"LabeledContent("Sort by") {"#,
            #"    Picker("Sort by", selection: .constant(0)) {"#,
            #"        Text("Newest").tag(0)"#,
            #"        Text("Oldest").tag(1)"#,
            #"        Text("Price").tag(2)"#,
            "    }",
            "        .pickerStyle(.menu)",
            "        .labelsHidden()",
            "}",
        ])
    }

    @Test func aSliderIsWrittenWithItsRangeAndADecimalValue() {
        #expect(lines("slider") == ["Slider(value: .constant(0.25), in: 0...1)"])
        #expect(lines("slider-stepped") == ["Slider(value: .constant(30.0), in: 0...100, step: 5)"])
    }

    @Test func aStepperIsWrittenWithItsLabelValueAndRange() {
        #expect(lines("stepper") == [#"Stepper("Guests: 2", value: .constant(2), in: 0...10)"#])
        #expect(lines("stepper-halves") == [#"Stepper("Guests: 2.5", value: .constant(2.5), in: 0...10, step: 0.5)"#])
        var whole = HandMadeRecipes.made("stepper-halves")
        whole.node.content.others["level"] = .number(2)
        #expect(HandMadeRecipes.lines(whole) == [#"Stepper("Guests: 2", value: .constant(2.0), in: 0...10, step: 0.5)"#])
    }

    @Test func oddValuesArePrintedAsAValidRange() {
        #expect(lines("odd-slider") == ["Slider(value: .constant(0.0), in: 0...10)"])
        #expect(lines("odd-stepper") == [#"Stepper("Guests: 0", value: .constant(0), in: 0...10)"#])
        let segmented = lines("odd-segmented")
        #expect(segmented.first == #"Picker("Period", selection: .constant(0)) {"#)
        #expect(!segmented.contains { $0.contains("Text(") })
    }

    @Test func wordsAreWrittenAsSwiftLiterals() {
        var made = HandMadeRecipes.made("segmented")
        made.node.content.others["words"] = .texts(["Say \"hi\" \\ 👋"])
        made.node.content.others["chosen"] = .number(0)
        #expect(HandMadeRecipes.lines(made).contains(#"    Text("Say \"hi\" \\ 👋").tag(0)"#))
    }

    @Test func aRecipeBindsWhatItsPartsBind() {
        let menu = Recipe(root: HandMadeRecipes.made("menu").step, frame: .unwritten)
        #expect(menu.boundProperties.isSuperset(of: ["words", "chosen"]))
    }

    @Test func aPickerWithNoWordsIsNamedForItsKind() {
        let step = Recipe.Step(view: .picker(label: .property("nothing"), options: .property("words"),
                                             selection: .property("chosen"), style: .menu))
        var made = HandMadeRecipes.made("menu")
        made.step = step
        #expect(HandMadeRecipes.lines(made).first == #"Picker("Text", selection: .constant(0)) {"#)
    }

    @Test func eachControlSizesItselfAcrossOnly() {
        for made in HandMadeRecipes.controls() {
            let recipe = Recipe(root: made.step, frame: .unwritten)
            #expect(RecipePrinter.sizesItself(recipe, across: true), Comment(rawValue: made.name))
            #expect(!RecipePrinter.sizesItself(recipe, across: false), Comment(rawValue: made.name))
            #expect(!RecipePrinter.isWords(recipe), Comment(rawValue: made.name))
        }
    }
}
