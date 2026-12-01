import CoreGraphics
import Foundation
import SwiftUI
@testable import Layer

/// Recipes made by hand, for the view types no kind uses yet (plan 4, Tasks 2 and 3): each bound to keys no kind
/// declares, on a `.text` node holding each value in `others`, tinted #FF0000. A key no spec declares reads what is held,
/// with no default, so they need no kind.
enum HandMadeRecipes {
    struct Made {
        var name: String
        var step: Recipe.Step
        var node: LayerNode
        var size: CGSize
    }

    static let tint = RGBColor(hex: 0xFF0000)

    /// A `.text` node `size` big at the origin, holding `values` in `others`.
    static func node(_ values: [PropertyKey: PropertyValue], size: CGSize) -> LayerNode {
        var node = LayerNode(kind: .text)
        node.frame = CGRect(origin: .zero, size: size)
        node.style.tint = tint
        for (key, value) in values { node.content.others[key] = value }
        return node
    }

    /// `.property(key)`.
    static func bound(_ key: PropertyKey) -> Recipe.Value { .property(key) }

    static func picker(_ label: String, _ form: Recipe.PickerForm, modifiers: [Recipe.Modified]) -> Recipe.Step {
        Recipe.Step(view: .picker(label: .literal(.text(label)), options: bound("words"), selection: bound("chosen"),
                                  style: form), modifiers: modifiers)
    }

    static let slider = Recipe.Step(view: .slider(value: bound("level"), minimum: bound("low"), maximum: bound("high"),
                                                  step: bound("every")))
    static let stepper = Recipe.Step(view: .stepper(label: .literal(.text("Guests")), value: bound("level"),
                                                    minimum: bound("low"), maximum: bound("high"), step: bound("every")))

    /// The plan's table: the segmented and menu pickers, the slider and stepper, and the odd values in each.
    static func controls() -> [Made] {
        let segmented = picker("Period", .segmented, modifiers: [.init(.labelsHidden), .frame])
        let menu = Recipe.Step(view: .labeledContent(label: .literal(.text("Sort by")), content: [
            picker("Sort by", .menu, modifiers: [.init(.labelsHidden)]),
        ]))
        let odd: [PropertyKey: PropertyValue] = [
            "low": .number(10), "high": .number(0), "level": .number(.nan), "every": .number(-1), "chosen": .number(9),
            "words": .texts([]),
        ]
        let wide = CGSize(width: 300, height: 32)
        return [
            Made(name: "segmented", step: segmented,
                 node: node(["words": .texts(["Day", "Week", "Month"]), "chosen": .number(1)], size: wide), size: wide),
            Made(name: "menu", step: menu,
                 node: node(["words": .texts(["Newest", "Oldest", "Price"]), "chosen": .number(0)],
                            size: CGSize(width: 300, height: 44)), size: CGSize(width: 300, height: 44)),
            Made(name: "slider", step: slider,
                 node: node(["level": .number(0.25), "low": .number(0), "high": .number(1)],
                            size: CGSize(width: 300, height: 28)), size: CGSize(width: 300, height: 28)),
            Made(name: "slider-stepped", step: slider,
                 node: node(["level": .number(30), "low": .number(0), "high": .number(100), "every": .number(5)],
                            size: CGSize(width: 300, height: 28)), size: CGSize(width: 300, height: 28)),
            Made(name: "stepper", step: stepper,
                 node: node(["level": .number(2), "low": .number(0), "high": .number(10)], size: wide), size: wide),
            Made(name: "stepper-halves", step: stepper,
                 node: node(["level": .number(2.5), "low": .number(0), "high": .number(10), "every": .number(0.5)],
                            size: wide), size: wide),
            Made(name: "odd-slider", step: slider, node: node(odd, size: wide), size: wide),
            Made(name: "odd-stepper", step: stepper, node: node(odd, size: wide), size: wide),
            Made(name: "odd-segmented", step: segmented, node: node(odd, size: wide), size: wide),
        ]
    }

    /// A list row's parts: its label, a spacer, its detail when it has one, and a chevron when its accessory says so.
    static let row = Recipe.Step(view: .hStack([
        Recipe.Step(view: .label(title: bound("words"), symbol: bound("mark"))),
        Recipe.Step(view: .spacer),
        Recipe.Step(view: .text(bound("note"), fit: .top),
                    modifiers: [.init(.foregroundStyle(.role(.secondary))), .init(.lineLimit(1))], when: .has("note")),
        Recipe.Step(view: .glyph(.literal(.text("chevron.right"))),
                    modifiers: [.init(.font(.textStyle(".footnote", at: 13))), .init(.foregroundStyle(.role(.tertiary)))],
                    when: .equals("end", .text("chevron"))),
    ], spacing: 12))

    static let bar = Recipe.Step(view: .tabBar(items: bound("tabs"), selection: bound("chosen")))

    static let tabs: [PropertyItem] = [
        PropertyItem(title: "Home", symbol: "house"), PropertyItem(title: "Search", symbol: "magnifyingglass"),
        PropertyItem(title: "Profile", symbol: "person"),
    ]

    /// The plan's second table: a row of parts with and without its detail and chevron, a tab bar, long words in small
    /// frames, and symbols SF Symbols doesn't have.
    static func parts() -> [Made] {
        let rowSize = CGSize(width: 300, height: 44), barSize = CGSize(width: 300, height: 56)
        let long = String(repeating: "Wordy", count: 8)
        let longDetail = String(repeating: "Detail", count: 5)
        let full: [PropertyKey: PropertyValue] = [
            "words": .text("Notifications"), "mark": .text("bell"), "note": .text("On"), "end": .text("chevron"),
        ]
        var unknownRow = full
        unknownRow["mark"] = .text("nope.nope")
        var unknownTabs = tabs
        unknownTabs[2].symbol = "nope.nope"
        let segmented = picker("Period", .segmented, modifiers: [.init(.labelsHidden), .frame])
        return [
            Made(name: "row", step: row, node: node(full, size: rowSize), size: rowSize),
            Made(name: "row-plain", step: row, node: node(["words": .text("Notifications")], size: rowSize), size: rowSize),
            Made(name: "bar", step: bar, node: node(["tabs": .items(tabs), "chosen": .number(1)], size: barSize), size: barSize),
            Made(name: "long-row", step: row,
                 node: node(["words": .text(long), "mark": .text("bell"), "note": .text(longDetail), "end": .text("chevron")],
                            size: CGSize(width: 100, height: 44)), size: CGSize(width: 100, height: 44)),
            Made(name: "long-bar", step: bar,
                 node: node(["tabs": .items(Array(repeating: PropertyItem(title: "Notifications", symbol: "bell"), count: 5)),
                             "chosen": .number(0)], size: CGSize(width: 120, height: 56)),
                 size: CGSize(width: 120, height: 56)),
            Made(name: "long-segmented", step: segmented,
                 node: node(["words": .texts([long, "Week"]), "chosen": .number(0)], size: CGSize(width: 100, height: 32)),
                 size: CGSize(width: 100, height: 32)),
            Made(name: "unknown-row", step: row, node: node(unknownRow, size: rowSize), size: rowSize),
            Made(name: "unknown-bar", step: bar,
                 node: node(["tabs": .items(unknownTabs), "chosen": .number(1)], size: barSize), size: barSize),
        ]
    }

    static func made(_ name: String) -> Made {
        (controls() + parts()).first { $0.name == name }!
    }

    /// Its lines from the printer, at `.laidOut`, with `frames` where its `.frame` is.
    static func lines(_ made: Made, frames: [String] = []) -> [String] {
        let leaf = SwiftUICodeGenerator.Leaf(node: made.node, frame: CGRect(origin: .zero, size: made.size), rotation: nil,
                                             tokens: .standard)
        return RecipePrinter.lines(Recipe(root: made.step, frame: .unwritten), for: leaf, at: .laidOut, frames: frames)
    }

    /// Drawn as the canvas draws a laid-out leaf, framed to `size` (its own, unless given).
    @MainActor static func view(_ made: Made, size: CGSize? = nil) -> some View {
        let size = size ?? made.size
        var node = made.node
        node.frame.size = size
        return RecipeView(step: made.step, reading: RecipeReading(node: node, tokens: .standard), isLaidOut: true)
            .frame(width: size.width, height: size.height)
    }

    /// Every made recipe, controls and parts, as a file of views for the typecheck: `HandMadeRecipe<n>`, each body the
    /// printer's lines.
    static func viewTypesFile() -> String {
        var lines = ["import SwiftUI", ""]
        for (index, made) in (controls() + parts()).enumerated() {
            lines.append("// \(made.name)")
            lines.append("struct HandMadeRecipe\(index + 1): View {")
            lines.append("    var body: some View {")
            lines += Self.lines(made).map { "        " + $0 }
            lines.append("    }")
            lines.append("}")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
