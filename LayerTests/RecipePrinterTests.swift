import CoreGraphics
import Foundation
import Testing
@testable import Layer

/// The printer (plan 2, Task 7): each recipe written as SwiftUI, each modifier only where its condition holds, the
/// writer's frames where the recipe's `.frame` is, and the three writers around it. `RecipeGoldenTests` holds every
/// kind's code to the bytes it was.
@Suite struct RecipePrinterTests {
    private typealias Generator = SwiftUICodeGenerator

    private static func leaf(_ node: LayerNode) -> Generator.Leaf {
        Generator.Leaf(node: node, frame: node.frame, rotation: node.rotation, tokens: .standard)
    }

    @Test func aModifierIsWrittenOnlyWhereItsConditionHolds() {
        let recipe = Recipe(
            root: .init(view: .text(.property(.text), fit: .top), modifiers: [
                .init(.multilineTextAlignment(.style(.textAlignment)), when: .notLeading),
                .init(.padding(12, acrossOnly: false), when: .only([.positioned])),
                .frame,
            ]),
            frame: .init(inferred: .alignedWidth, positioned: .alignedSize))
        let frame = CGRect(x: 0, y: 0, width: 200, height: 40)
        let leading = Self.leaf(.leaf(.text, frame: frame, text: "Hi", textAlignment: .leading))
        let trailing = Self.leaf(.leaf(.text, frame: frame, text: "Hi", textAlignment: .trailing))

        let positioned = RecipePrinter.lines(recipe, for: leading, at: .positioned, frames: [])
        let laidOut = RecipePrinter.lines(recipe, for: leading, at: .laidOut, frames: [])
        #expect(positioned.contains("    .padding(12)"))
        #expect(!laidOut.contains("    .padding(12)"))
        #expect(!positioned.contains { $0.contains(".multilineTextAlignment") })
        #expect(!laidOut.contains { $0.contains(".multilineTextAlignment") })

        for target in [Recipe.Target.positioned, .laidOut] {
            #expect(RecipePrinter.lines(recipe, for: trailing, at: target, frames: []).contains("    .multilineTextAlignment(.trailing)"))
        }
        #expect(laidOut == ["Text(\"Hi\")"])
    }

    @Test func theFramesGoWhereTheRecipeSays() throws {
        let frames = [".frame(width: 10, height: 10)"]
        let frame = CGRect(x: 0, y: 0, width: 200, height: 40)
        let button = Self.leaf(.leaf(.button, frame: frame, text: "Go"))
        let written = RecipePrinter.lines(ElementKind.button.spec.recipe, for: button, at: .laidOut, frames: frames)
        let framed = try #require(written.firstIndex(of: "        .frame(width: 10, height: 10)"))
        let background = try #require(written.firstIndex { $0.contains(".background(") })
        let label = try #require(written.firstIndex(of: "} label: {"))
        #expect(label < framed && framed < background)
        #expect(written.last == "}")

        let symbol = Self.leaf(.leaf(.symbol, frame: frame, symbol: "heart"))
        let drawn = RecipePrinter.lines(ElementKind.symbol.spec.recipe, for: symbol, at: .positioned, frames: frames)
        let fit = try #require(drawn.firstIndex(of: "    .scaledToFit()"))
        #expect(drawn[fit + 1] == "    .frame(width: 10, height: 10)")
    }

    @Test func aButtonWithNoRadiusOfItsOwnIsOutlinedAsACapsule() throws {
        func outline(_ node: LayerNode) throws -> String {
            let written = Generator.laidOutLeaf(Self.leaf(node), frames: [])
            let overlay = try #require(written.firstIndex(of: "    .overlay {"), "\(written)")
            return written[overlay + 1].trimmingCharacters(in: .whitespaces)
        }
        let frame = CGRect(x: 0, y: 0, width: 200, height: 50)
        #expect(try outline(.leaf(.button, frame: frame, text: "Go", borderWidth: 1)) == "Capsule()")
        #expect(try outline(.leaf(.button, frame: frame, text: "Go", cornerRadius: 8, borderWidth: 1))
            == "RoundedRectangle(cornerRadius: 8)")
        let avatar = CGRect(x: 0, y: 0, width: 48, height: 48)
        #expect(try outline(.leaf(.avatar, frame: avatar, borderWidth: 1)) == "Circle()")
    }

    @Test func whatSizesItselfIsAsBefore() {
        let bothWays: Set<ElementKind> = [.title, .body, .text, .toggle, .divider, .progress]
        for kind in ElementKind.allCases {
            let recipe = kind.spec.recipe
            // Plan 4's controls take the width offered too.
            let across: Set<ElementKind> = [.textField, .segmentedControl, .slider, .stepper, .pickerMenu, .listRow]
            #expect(RecipePrinter.sizesItself(recipe, across: true) == (bothWays.contains(kind) || across.contains(kind)),
                    Comment(rawValue: kind.rawValue))
            #expect(RecipePrinter.sizesItself(recipe, across: false) == bothWays.contains(kind), Comment(rawValue: kind.rawValue))
            #expect(RecipePrinter.isWords(recipe) == [.title, .body, .text, .stickyNote].contains(kind),
                    Comment(rawValue: kind.rawValue))
        }
    }

    @MainActor @Test func everyKindIsWrittenAtAnySize() {
        let sizes = [CGSize.zero, CGSize(width: 1, height: 300), CGSize(width: 300, height: 1)]
        let unwritten: Set<ElementKind> = [.drawing, .group, .card]
        let variants = RecipeShowcase.variants()
        #expect(Set(variants.map(\.node.kind)) == Set(ElementKind.allCases))
        for variant in variants {
            for size in sizes {
                var sized = variant
                sized.node.frame.size = size
                for place in RecipeShowcase.writerPlaces {
                    let written = RecipeShowcase.written(sized, in: place)
                    let named = Comment(rawValue: "\(variant.name) at \(size) \(place)")
                    if unwritten.contains(variant.node.kind) {
                        #expect(written.isEmpty, named)
                    } else {
                        #expect(!written.isEmpty, named)
                    }
                }
            }
        }
    }
}
