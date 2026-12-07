import CoreGraphics
import Foundation

enum BlockParts {
    static let secondary = RGBColor(hex: 0x8E8E93)

    static func container(_ block: BlockSpec, _ values: LayerNode.Content, layout: LayerNode.Layout,
                          children: [LayerNode]) -> LayerNode {
        var node = group(layout, children: children)
        node.source = LayerNode.Source(origin: .template, key: block.mark)
        node.content = values
        return node
    }

    static func card(_ layout: LayerNode.Layout, padding: LayerNode.Padding, children: [LayerNode]) -> LayerNode {
        var node = group(layout, children: children)
        node.kind = .card
        node.padding = padding
        return node
    }

    static func group(_ layout: LayerNode.Layout, children: [LayerNode]) -> LayerNode {
        var node = LayerNode(kind: .group)
        node.layout = layout
        node.source = LayerNode.Source(origin: .template, key: nil)
        node.width = LayerNode.Sizing(.fill(weight: 1))
        node.height = LayerNode.Sizing(.fit)
        node.children = children
        return node
    }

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

    static func text(_ kind: ElementKind, _ words: String, alignment: TextAlignmentChoice,
                     isSecondary: Bool = false) -> LayerNode {
        var node = leaf(kind, words)
        node.style.textAlignment = alignment
        if isSecondary { node.style.textColor = secondary }
        return node
    }

    static func button(_ words: String, look: ButtonLook? = nil) -> LayerNode {
        var node = leaf(.button, words)
        node.content.buttonLook = look
        return node
    }

    static func sized(_ node: LayerNode, _ side: CGFloat) -> LayerNode {
        var node = node
        node.width = LayerNode.Sizing(.fixed)
        node.height = LayerNode.Sizing(.fixed)
        node.frame.size = CGSize(width: side, height: side)
        return node
    }

    static func column(spacing: CGFloat, alignment: LayerNode.CrossAlignment = .start,
                       justify: LayerNode.Justify = .start) -> LayerNode.Layout {
        .stack(LayerNode.Stack(axis: .vertical, spacing: spacing, alignment: alignment, justify: justify))
    }

    static func row(spacing: CGFloat) -> LayerNode.Layout {
        .stack(LayerNode.Stack(axis: .horizontal, spacing: spacing, alignment: .center))
    }

    static func grid(columns: Int, gap: CGFloat, horizontal: LayerNode.Edge3 = .start) -> LayerNode.Layout {
        .grid(LayerNode.Grid(columns: columns, columnSpacing: gap, rowSpacing: gap,
                             alignment: LayerNode.Alignment(horizontal: horizontal, vertical: .start)))
    }

    static func smallStep(_ tokens: DesignTokens) -> CGFloat {
        tokens.spacing(nearest: 8)
    }
}

extension BlockProperty {
    static func count(_ key: PropertyKey, _ range: ClosedRange<Double>, default fallback: Double, label: String,
                      spokenName: String, units: [String], bare: Bool = false, isLive: Bool = true,
                      reads: BlockReading? = nil) -> BlockProperty {
        BlockProperty(spec: .number(key, default: fallback, range: range, step: 1, label: label, spokenName: spokenName,
                                    outline: .notWritten),
                      isLive: isLive, units: units, takesABareNumber: bare, reads: reads)
    }

    static func header(default words: String) -> BlockProperty {
        BlockProperty(spec: PropertySpec(key: .header, type: .text, defaultValue: .text(words), placeholder: nil,
                                         label: "Header", spokenName: "header", outline: .named("header")))
    }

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
    static let columns: PropertyKey = "columns"
    static let count: PropertyKey = "count"
    static let actions: PropertyKey = "actions"
    static let action: PropertyKey = "action"
    static let secondary: PropertyKey = "secondary"
    static let header: PropertyKey = "header"
    static let filters: PropertyKey = "filters"
    static let caption: PropertyKey = "caption"
}
