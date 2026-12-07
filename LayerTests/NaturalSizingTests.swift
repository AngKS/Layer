import CoreGraphics
import Foundation
@testable import Layer
import Testing

@Suite struct NaturalSizingTests {
    @Test func everyKindSizesAsTheTableSays() {
        let table: [ElementKind: (NaturalSizing, Bool, CGFloat?, DesignTextSize?)] = [
            .title: (.measuredText, false, 0, .title),
            .body: (.measuredText, false, 0, .body),
            .text: (.measuredText, false, 0, .text),
            .stickyNote: (.fixed(CGSize(width: 150, height: 150)), false, 12, nil),
            .button: (.labelPlus(padding: 40, minimumWidth: 44, height: 50), false, nil, nil),
            .textField: (.widthOffered(ideal: 280, height: 48), false, nil, nil),
            .divider: (.widthOffered(ideal: 1, height: 1), false, nil, nil),
            .progress: (.widthOffered(ideal: 333, height: 6), false, nil, nil),
            .image: (.widthOffered(ideal: 333, height: 200), false, nil, nil),
            .symbol: (.fixed(CGSize(width: 44, height: 44)), true, nil, nil),
            .toggle: (.fixed(CGSize(width: 51, height: 31)), true, nil, nil),
            .checkbox: (.fixed(CGSize(width: 24, height: 24)), true, nil, nil),
            .radio: (.fixed(CGSize(width: 24, height: 24)), true, nil, nil),
            .avatar: (.fixed(CGSize(width: 48, height: 48)), true, nil, nil),
            .shape: (.fixed(CGSize(width: 100, height: 100)), false, nil, nil),
            .drawing: (.asDrawn, false, nil, nil),
            .group: (.fixed(.zero), false, nil, nil),
            .card: (.fixed(.zero), false, nil, nil),
            .segmentedControl: (.widthOffered(ideal: 353, height: 32), false, nil, nil),
            .slider: (.widthOffered(ideal: 353, height: 28), false, nil, nil),
            .stepper: (.widthOffered(ideal: 353, height: 32), false, nil, nil),
            .pickerMenu: (.widthOffered(ideal: 353, height: 44), false, nil, nil),
            .listRow: (.widthOffered(ideal: 353, height: 44), false, nil, nil),
            .tabBar: (.widthOffered(ideal: 353, height: 56), false, nil, nil),
            .searchField: (.widthOffered(ideal: 353, height: 36), false, nil, nil),
            .secureField: (.widthOffered(ideal: 280, height: 48), false, nil, nil),
            .textArea: (.widthOffered(ideal: 280, height: 120), false, nil, nil),
            .datePicker: (.widthOffered(ideal: 353, height: 44), false, nil, nil),
            .chips: (.widthOffered(ideal: 353, height: 32), false, nil, nil),
            .video: (.widthOffered(ideal: 333, height: 187), false, nil, nil),
        ]
        #expect(Set(table.keys) == Set(ElementKind.allCases))
        for kind in ElementKind.allCases {
            guard let (natural, keepsItsShape, wordsInset, designTextSize) = table[kind] else { continue }
            let spec = kind.spec
            #expect(spec.natural == natural, Comment(rawValue: kind.rawValue))
            #expect(spec.keepsItsShape == keepsItsShape, Comment(rawValue: kind.rawValue))
            #expect(spec.wordsInset == wordsInset, Comment(rawValue: kind.rawValue))
            #expect(spec.designTextSize == designTextSize, Comment(rawValue: kind.rawValue))
        }
    }

    @Test func aKindTakesTheWidthOfferedByItsSizing() {
        let taking = ElementKind.allCases.filter(\.spec.natural.takesTheWidthOffered)
        #expect(Set(taking) == [
            .title, .body, .text, .textField, .divider, .progress, .image, .segmentedControl, .slider, .stepper, .pickerMenu, .listRow, .tabBar,
            .searchField, .secureField, .textArea, .datePicker, .chips, .video,
        ])
        for kind in ElementKind.allCases {
            #expect(NaturalSize.takesTheWidthOffered(kind) == kind.spec.natural.takesTheWidthOffered, Comment(rawValue: kind.rawValue))
            #expect(NaturalSize.keepsItsShape(kind) == kind.spec.keepsItsShape, Comment(rawValue: kind.rawValue))
        }
    }

    @Test func aKindTakesTheDesignsTextSize() {
        var tokens = DesignTokens.standard
        tokens.textSizes = DesignTokens.TextSizes(title: 34, body: 13, text: 19)
        #expect(NaturalSize.fontSize(of: LayerNode.standard(.title), tokens: tokens) == 34)
        #expect(NaturalSize.fontSize(of: LayerNode.standard(.body), tokens: tokens) == 13)
        #expect(NaturalSize.fontSize(of: LayerNode.standard(.text), tokens: tokens) == 19)
        #expect(NaturalSize.fontSize(of: LayerNode.standard(.button), tokens: tokens) == 17)
        #expect(NaturalSize.isMeasuredDifferently(LayerNode.standard(.title), with: .standard, and: tokens))
        #expect(!NaturalSize.isMeasuredDifferently(LayerNode.standard(.button), with: .standard, and: tokens))
        #expect(DesignTextSize.body.points(in: DesignTokens.TextSizes()) == 15)
    }

    @Test func aButtonIsMeasuredAtItsKindsFont() {
        var button = LayerNode.standard(.button)
        button.style.fontSize = 30
        let measure = TextMeasure.shared
        let label = measure.size(of: button.content.text, fontSize: 17, weight: .semibold, width: nil)
        #expect(NaturalSize.of(button, width: nil, measure: measure).width == label.width + 40)
        #expect(NaturalSize.of(button, width: nil, measure: measure).height == 50)
    }
}
