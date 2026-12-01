import CoreGraphics
import Foundation

/// What every block's template builds with: its marked container, ordinary leaves as a generated screen makes them,
/// and the few looks blocks share. Plain values, so templates build on macOS too.
enum BlockParts {
    /// The grey of secondary words and symbols: a bio, a stat's label, an empty state's symbol.
    static let secondary = RGBColor(hex: 0x8E8E93)

    /// The container `block` places for `values`: a group laid out by `layout`, as wide as it is offered and as tall
    /// as what it holds, marked as the block and holding the values.
    static func container(_ block: BlockSpec, _ values: LayerNode.Content, layout: LayerNode.Layout,
                          children: [LayerNode]) -> LayerNode {
        var node = group(layout, children: children)
        node.source = LayerNode.Source(origin: .template, key: block.mark)
        node.content = values
        return node
    }

    /// A card inside a block (a list section's): laid out by `layout`, padded by `padding`, as wide as it is offered
    /// and as tall as what it holds.
    static func card(_ layout: LayerNode.Layout, padding: LayerNode.Padding, children: [LayerNode]) -> LayerNode {
        var node = group(layout, children: children)
        node.kind = .card
        node.padding = padding
        return node
    }

    /// A group inside a block (a row of buttons, a stat): laid out by `layout`, as wide as it is offered, as tall as
    /// what it holds.
    static func group(_ layout: LayerNode.Layout, children: [LayerNode]) -> LayerNode {
        var node = LayerNode(kind: .group)
        node.layout = layout
        node.source = LayerNode.Source(origin: .template, key: nil)
        node.width = LayerNode.Sizing(.fill(weight: 1))
        node.height = LayerNode.Sizing(.fit)
        node.children = children
        return node
    }

    /// A leaf of `kind` as a generated screen makes it (`NaturalSize.defaultSizing`), its words property holding
    /// `words`, or its placeholder when there are none.
    static func leaf(_ kind: ElementKind, _ words: String = "") -> LayerNode {
        var node = LayerNode(kind: kind)
        node.source = LayerNode.Source(origin: .template, key: nil)
        (node.width, node.height) = NaturalSize.defaultSizing(for: kind)
        let key = kind.spec.wordsKey
        if !words.isEmpty {
            node.content[key] = .text(words)
        } else if let placeholder = kind.spec.property(key)?.placeholder {
            node.content[key] = placeholder
        }
        return node
    }

    /// Text of `kind` aligned `alignment`, in the secondary grey when `isSecondary`.
    static func text(_ kind: ElementKind, _ words: String, alignment: TextAlignmentChoice,
                     isSecondary: Bool = false) -> LayerNode {
        var node = leaf(kind, words)
        node.style.textAlignment = alignment
        if isSecondary { node.style.textColor = secondary }
        return node
    }

    /// A button: filled unless `look` says otherwise.
    static func button(_ words: String, look: ButtonLook? = nil) -> LayerNode {
        var node = leaf(.button, words)
        node.content.buttonLook = look
        return node
    }

    /// `node` held at `side` points square, whatever it is offered.
    static func sized(_ node: LayerNode, _ side: CGFloat) -> LayerNode {
        var node = node
        node.width = LayerNode.Sizing(.fixed)
        node.height = LayerNode.Sizing(.fixed)
        node.frame.size = CGSize(width: side, height: side)
        return node
    }

    /// A column `spacing` apart, its children aligned `alignment`.
    static func column(spacing: CGFloat, alignment: LayerNode.CrossAlignment = .start,
                       justify: LayerNode.Justify = .start) -> LayerNode.Layout {
        .stack(LayerNode.Stack(axis: .vertical, spacing: spacing, alignment: alignment, justify: justify))
    }

    /// A row `spacing` apart, its children centred across it.
    static func row(spacing: CGFloat) -> LayerNode.Layout {
        .stack(LayerNode.Stack(axis: .horizontal, spacing: spacing, alignment: .center))
    }

    /// A grid of `columns` equal columns, `gap` apart each way, each child at its cell's top, aligned `horizontal`.
    static func grid(columns: Int, gap: CGFloat, horizontal: LayerNode.Edge3 = .start) -> LayerNode.Layout {
        .grid(LayerNode.Grid(columns: columns, columnSpacing: gap, rowSpacing: gap,
                             alignment: LayerNode.Alignment(horizontal: horizontal, vertical: .start)))
    }

    /// The design's small rhythm step, the gap inside a block: 8 with Layer's tokens.
    static func smallStep(_ tokens: DesignTokens) -> CGFloat {
        tokens.spacing(nearest: 8)
    }
}

extension BlockProperty {
    /// A whole number from `range`, `fallback` when none is held, written `<n> <units.first>`, following what `reads`
    /// names in its container when it is given.
    static func count(_ key: PropertyKey, _ range: ClosedRange<Double>, default fallback: Double, label: String,
                      spokenName: String, units: [String], bare: Bool = false, isLive: Bool = true,
                      reads: BlockReading? = nil) -> BlockProperty {
        BlockProperty(spec: .number(key, default: fallback, range: range, step: 1, label: label, spokenName: spokenName,
                                    outline: .notWritten),
                      isLive: isLive, units: units, takesABareNumber: bare, reads: reads)
    }

    /// On or off, `fallback` when none is held, set by `on` and `off` words (the first of each is the one written).
    static func toggle(_ key: PropertyKey, default fallback: Bool, label: String, spokenName: String,
                       on: [String], off: [String]) -> BlockProperty {
        BlockProperty(spec: PropertySpec(key: key, type: .bool, defaultValue: .bool(fallback), placeholder: nil, label: label,
                                         spokenName: spokenName, outline: .lookWords([
                                             ValueWords(value: .bool(true), words: on),
                                             ValueWords(value: .bool(false), words: off),
                                         ])))
    }
}

extension PropertyKey {
    /// A block's number of columns.
    static let columns: PropertyKey = "columns"
    /// How many a block repeats: a gallery's images, a stat row's stats.
    static let count: PropertyKey = "count"
    /// Whether a profile header has its buttons.
    static let actions: PropertyKey = "actions"
    /// Whether an empty state has its button.
    static let action: PropertyKey = "action"
    /// Whether a bottom action bar has a second, plain button.
    static let secondary: PropertyKey = "secondary"
    /// A list section's header words.
    static let header: PropertyKey = "header"
}
