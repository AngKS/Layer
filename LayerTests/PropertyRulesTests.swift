import CoreGraphics
import Foundation
import Testing
@testable import Layer

// Each property held to its rule (plan 1, Task 4): what a value is kept as, when it is bad, and the validator looping over
// a node's held values by those rules, a fraction kept from none to all whatever kind it is on.

@Suite struct PropertyRulesTests {
    @Test func aFractionIsKeptBetweenNoneAndAll() {
        let progress = PropertySpec.progress
        #expect(progress.kept(.number(5)) == .number(1))
        #expect(progress.kept(.number(-1)) == .number(0))
        #expect(progress.kept(.number(.nan)) == nil)
        #expect(progress.kept(.number(.infinity)) == nil)
        #expect(progress.isBad(.number(1.5)))
        #expect(progress.isBad(.number(.nan)))
        #expect(!progress.isBad(.number(0.4)))
    }

    @Test func aChoiceKeepsOnlyItsWords() {
        #expect(PropertySpec.buttonLook.kept(.text("plain")) == .text("plain"))
        #expect(PropertySpec.buttonLook.kept(.text("glass")) == nil)
        #expect(!PropertySpec.buttonLook.isBad(.text("glass")))
    }

    @Test func aValueOfTheWrongCaseIsNotKept() {
        #expect(PropertySpec.isOn(label: "On").kept(.text("yes")) == nil)
    }

    @Test func aFractionOnAnotherKindIsStillHeldToItsRule() {
        var text = LayerNode.leaf(.text, frame: CGRect(x: 0, y: 0, width: 200, height: 24), text: "Words", value: 5)
        #expect(TreeValidator.check(text, on: nil) == [TreeValidator.Issue(node: text.id, kind: .badGeometry)])
        var fixed = text
        #expect(TreeValidator.fixGenerated(&fixed) == [TreeValidator.Issue(node: text.id, kind: .badGeometry)])
        #expect(fixed.content.value == 1)

        text.content.value = .nan
        _ = TreeValidator.fixGenerated(&text)
        #expect(text.content.value == nil)

        // A bad frame and a bad fraction on one node are one issue, not two.
        var both = LayerNode.leaf(.text, frame: CGRect(x: 0, y: 0, width: -5, height: 24), text: "Words", value: 5)
        #expect(TreeValidator.check(both, on: nil) == [TreeValidator.Issue(node: both.id, kind: .badGeometry)])
        #expect(TreeValidator.fixGenerated(&both) == [TreeValidator.Issue(node: both.id, kind: .badGeometry)])
        #expect(both.content.value == 1 && both.frame.width == 0)
    }

    @Test func aStickyNotesSmallTextIsLeftAsItIs() {
        var note = LayerNode.leaf(.stickyNote, frame: CGRect(x: 0, y: 0, width: 150, height: 150), text: "Note", fontSize: 8)
        #expect(!TreeValidator.check(note, on: nil).contains { $0.kind == .smallText })
        _ = TreeValidator.fixGenerated(&note)
        #expect(note.style.fontSize == 8)
    }
}
