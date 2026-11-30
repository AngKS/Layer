import CoreGraphics
import Foundation
@testable import Layer

/// One leaf of each of plan 4's kinds, each holding values none has by default (plan 4, call 25). `PropertyShowcase` is
/// untouched, so plan 1's goldens keep their bytes. Each kind's task adds its leaf.
enum ComponentShowcase {
    /// Leaf `n`'s frame: (20, 60 + 56 × (n − 1)), 353 wide and `height` tall.
    private static func frame(_ n: Int, height: CGFloat) -> CGRect {
        CGRect(x: 20, y: 60 + 56 * CGFloat(n - 1), width: 353, height: height)
    }

    /// A leaf of `kind`, numbered `n`, at its frame and natural height, fixed both ways.
    private static func leaf(_ n: Int, _ kind: ElementKind, height: CGFloat, name: String? = nil, tint: RGBColor? = nil,
                             _ values: [PropertyKey: PropertyValue]) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.id = PropertyShowcase.id(400 + n)
        node.frame = frame(n, height: height)
        node.name = name
        node.style.tint = tint
        node.width = LayerNode.Sizing(.fixed)
        node.height = LayerNode.Sizing(.fixed)
        // Lists first, so an index is kept within its list.
        for (key, value) in values.sorted(by: { ($0.value.isList ? 0 : 1, $0.key) < ($1.value.isList ? 0 : 1, $1.key) }) {
            node.set(key, to: value)
        }
        return node
    }

    /// The new kinds' leaves, in the catalogue's order.
    static func leaves() -> [LayerNode] {
        [
            leaf(1, .segmentedControl, height: 32, name: "View", [
                .segments: .texts(["List", "Grid", "Map", "Saved"]), .selection: .number(2),
            ]),
            leaf(2, .slider, height: 28, name: "Volume", tint: RGBColor(hex: 0x34C759), [
                .value: .number(30), .minimum: .number(0), .maximum: .number(100), .step: .number(5),
            ]),
            leaf(3, .stepper, height: 32, [
                .text: .text("Nights"), .value: .number(4), .minimum: .number(2), .maximum: .number(14), .step: .number(2),
            ]),
            leaf(4, .pickerMenu, height: 44, tint: RGBColor(hex: 0x007AFF), [
                .text: .text("Sort"), .options: .texts(["Price", "Rating", "Distance"]), .selection: .number(1),
            ]),
            leaf(5, .listRow, height: 44, [
                .symbol: .text("bell"), .text: .text("Alerts"), .detail: .text("Daily"), .accessory: .text("none"),
            ]),
            leaf(6, .tabBar, height: 56, [
                .items: .items([PropertyItem(title: "Feed", symbol: "newspaper"), PropertyItem(title: "Search", symbol: "magnifyingglass"),
                                PropertyItem(title: "Inbox", symbol: "tray"), PropertyItem(title: "Me", symbol: "person.crop.circle")]),
                .selection: .number(2),
            ]),
        ]
    }
}

extension ComponentShowcase {
    /// Two iPhone screens laid out by TreeRules:
    /// - "Components": a column (spacing 16, start) holding `leaves()`, each filling across;
    /// - "Components Free": a free root holding `leaves()` at their frames.
    /// The tab bar is pinned on both, by the rules.
    static func design() -> TreeContent {
        let column = leaves().map { leaf -> LayerNode in
            var node = leaf
            (node.width, node.height) = (LayerNode.Sizing(.fill(weight: 1)), LayerNode.Sizing(.fit))
            return node
        }
        let free = leaves().enumerated().map { index, leaf -> LayerNode in
            var node = leaf
            node.id = PropertyShowcase.id(500 + index + 1)
            return node
        }
        return SwiftUIExportTests.design([(SwiftUIExportTests.stack(.vertical, spacing: 16), column), (.free, free)],
                                         names: ["Components", "Components Free"])
    }
}

private extension PropertyValue {
    var isList: Bool {
        switch self {
        case .texts, .items: true
        default: false
        }
    }
}
