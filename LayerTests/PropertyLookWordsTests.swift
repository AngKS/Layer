import Foundation
import Testing
@testable import Layer

// Look words on properties (plan 1, Task 5): each property's words come from the catalogue, set it only on a kind that
// has it, and are written back from a node in its kind's order; voice names a changed property by its spoken name.

@Suite struct PropertyLookWordsTests {
    /// `kind`'s standard node with `word` applied as a look.
    private static func applying(_ word: String, to node: LayerNode) -> LayerNode {
        var node = node
        LookWords.look(from: [word]).apply(to: &node)
        return node
    }

    /// `kind`'s standard node, starting from the opposite of what each word sets, so a word that sets nothing fails.
    private static func starting(_ kind: ElementKind, isOn: Bool? = nil, buttonLook: ButtonLook? = nil,
                                 value: Double? = nil) -> LayerNode {
        var node = LayerNode.standard(kind)
        if let isOn { node.content.isOn = isOn }
        if let buttonLook { node.content.buttonLook = buttonLook }
        if let value { node.content.value = value }
        return node
    }

    @Test func everyLookWordSetsWhatItSetBefore() {
        let bools: [ElementKind] = [.toggle, .checkbox, .radio, .shape]
        for kind in bools {
            for word in ["on", "checked", "ticked", "selected"] {
                let node = Self.applying(word, to: Self.starting(kind, isOn: false))
                #expect(node.content.isOn == true, "\(word) on a \(kind)")
            }
            for word in ["off", "unchecked", "unticked", "unselected"] {
                let node = Self.applying(word, to: Self.starting(kind, isOn: true))
                #expect(node.content.isOn == false, "\(word) on a \(kind)")
            }
        }
        let looks: [(words: [String], look: ButtonLook, from: ButtonLook)] = [
            (["filled", "solid", "primary"], .filled, .plain),
            (["bordered", "outlined", "secondary"], .bordered, .plain),
            (["plain", "borderless", "link", "text only"], .plain, .filled),
        ]
        for (words, look, from) in looks {
            for word in words {
                let node = Self.applying(word, to: Self.starting(.button, buttonLook: from))
                #expect(node.content.buttonLook == look, "\(word) on a button")
            }
        }
        #expect(Self.applying("40%", to: Self.starting(.progress, value: 0.9)).content.value == 0.4)
    }

    @Test func aPercentageIsKeptBetweenNoneAndAll() {
        #expect(Self.applying("140%", to: Self.starting(.progress, value: 0.5)).content.value == 1)
        #expect(Self.applying("-5%", to: Self.starting(.progress, value: 0.5)).content.value == 0)
    }

    @Test func aLookWordLeavesAKindWithoutThePropertyAlone() {
        let text = LayerNode.standard(.text)
        #expect(Self.applying("off", to: text) == text)
        let button = LayerNode.standard(.button)
        #expect(Self.applying("40%", to: button) == button)
        let toggle = LayerNode.standard(.toggle)
        #expect(Self.applying("bordered", to: toggle) == toggle)
    }

    @Test func theWordsComeFromTheCatalogue() {
        // Plan 4's list row adds chevron, disclosure, no chevron and no accessory; plan 3's image aspect adds seven.
        #expect(LookWords.propertyWordTable.count == 29)
        #expect(LookWords.percentKeys == [.value])
    }

    @Test func aNodesPropertiesAreWrittenAsLookWords() {
        #expect(LookWords.words(for: Self.starting(.toggle, isOn: false)) == ["off"])
        #expect(LookWords.words(for: Self.starting(.toggle, isOn: true)) == ["on"])

        var button = LayerNode.standard(.button)
        button.content.buttonLook = nil
        #expect(LookWords.words(for: button) == [])
        #expect(LookWords.words(for: Self.starting(.button, buttonLook: .filled)) == [])
        #expect(LookWords.words(for: Self.starting(.button, buttonLook: .bordered)) == ["bordered"])

        var progress = LayerNode.standard(.progress)
        progress.content.value = nil
        #expect(LookWords.words(for: progress) == ["50%"])
        #expect(LookWords.words(for: Self.starting(.progress, value: 0.254)) == ["25%"])
        #expect(LookWords.words(for: Self.starting(.progress, value: .nan)) == ["0%"])

        #expect(LookWords.words(for: Self.starting(.shape, isOn: false)) == ["off"])
        #expect(LookWords.words(for: LayerNode.standard(.text)) == [])
    }

    @Test @MainActor func voiceSaysAChangedPropertyAsBefore() {
        let said = VoiceToolbox.words(for: [
            .look(.property(.buttonLook)), .look(.hasShadow), .look(.property(.isOn)), .look(.alignment),
            .look(.property(.value)),
        ])
        #expect(said == ["text alignment", "on or off setting", "value", "button style", "shadow"])
    }

    /// Pattern values are set bounds first, the lower before the upper, then each list before a choice that points into
    /// it, whatever their keys: `options A / B, selected B` chooses B however the keys sort (call 7).
    @Test func aListIsSetBeforeTheChoiceInIt() {
        let zones = PropertySpec.texts("zones", default: ["North"], maximum: 4, label: "Zones", spokenName: "zones",
                                       outline: .named("zones"))
        let chosen = PropertySpec.selection(into: "zones", label: "Selected", spokenName: "selected zone", outline: .selected)
        let low = PropertySpec.number(.minimum, default: 0, step: 1, label: "Minimum", spokenName: "range",
                                      outline: .from(to: .maximum))
        let high = PropertySpec.number(.maximum, default: 10, step: 1, label: "Maximum", spokenName: "range", outline: .to)
        let value = PropertySpec.number(.value, default: 2, step: 1, label: "Value", spokenName: "value", outline: .named("value"))
        #expect(Look.patternOrder([.selection, "zones"], among: [chosen, zones]) == ["zones", .selection])
        #expect(Look.patternOrder([.value, .selection, .maximum, "zones", .minimum], among: [value, chosen, high, zones, low])
            == [.minimum, .maximum, "zones", .selection, .value])

        var picker = LayerNode.standard(.pickerMenu)
        LookWords.look(from: ["selected C", "options A / B / C"]).apply(to: &picker)
        #expect(picker.content[.selection] == .number(2))
    }
}
