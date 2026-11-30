import CoreGraphics
import Foundation

/// How big each kind of leaf is when nothing else decides, and what sizing a new node of a
/// kind starts with. The layout engine asks here for every `.fit` leaf.
enum NaturalSize {
    /// `fontSize(of:tokens:)` with Layer's own tokens.
    static func fontSize(of node: LayerNode) -> CGFloat {
        fontSize(of: node, tokens: .standard)
    }

    /// The node's own font size, else the design's text size its kind is measured at, else its kind's: the one rule
    /// text is measured and drawn by (F5).
    static func fontSize(of node: LayerNode, tokens: DesignTokens) -> CGFloat {
        if let size = node.style.fontSize { return size }
        return fontSize(of: node.kind.spec, frame: node.frame, tokens: tokens)
    }

    /// The design's text size `spec` is measured at, else its own.
    private static func fontSize(of spec: ComponentSpec, frame: CGRect, tokens: DesignTokens) -> CGFloat {
        if let size = spec.designTextSize { return size.points(in: tokens.textSizes) }
        return ownFontSize(of: spec, frame: frame)
    }

    /// The kind's own font size, whatever the node and the design say.
    private static func ownFontSize(of spec: ComponentSpec, frame: CGRect) -> CGFloat {
        switch spec.fontSize {
        case .points(let points): return points
        case .ofHeight(let fraction):
            // The kind's standard height, not the node's: a title is 0.7 x 40 = 28 wherever it sits.
            if case .fixed(let size) = spec.size { return fraction * size.height }
            return fraction * frame.height
        }
    }

    /// Whether `node`'s text is measured at another size with `a` than with `b`: a kind measured at one of the
    /// design's text sizes (`ComponentSpec.designTextSize`), with no size of its own, when the two give it different
    /// sizes. Only their text sizes lay anything out.
    static func isMeasuredDifferently(_ node: LayerNode, with a: DesignTokens, and b: DesignTokens) -> Bool {
        guard node.style.fontSize == nil, let size = node.kind.spec.designTextSize else { return false }
        return size.points(in: a.textSizes) != size.points(in: b.textSizes)
    }

    static func fontWeight(of node: LayerNode) -> FontWeightChoice {
        node.style.fontWeight ?? node.kind.spec.fontWeight
    }

    /// A leaf's natural size for an offered width (nil = ideal), its text at the size `tokens` give it, as its kind's
    /// entry says (`ComponentSpec.natural`). Not for containers.
    static func of(_ node: LayerNode, width: CGFloat?, measure: TextMeasure, tokens: DesignTokens = .standard) -> CGSize {
        let spec = node.kind.spec
        switch spec.natural {
        case .measuredText:
            let fontSize = node.style.fontSize ?? fontSize(of: spec, frame: node.frame, tokens: tokens)
            return measure.size(of: node.content.text, fontSize: fontSize, weight: node.style.fontWeight ?? spec.fontWeight,
                                width: width)
        case .labelPlus(let padding, let minimumWidth, let height):
            let label = measure.size(
                of: node.content.text, fontSize: ownFontSize(of: spec, frame: node.frame), weight: spec.fontWeight, width: nil)
            return CGSize(width: max(label.width + padding, minimumWidth), height: height)
        case .widthOffered(let ideal, let height):
            return CGSize(width: width ?? ideal, height: height)
        case .fixed(let size):
            return size
        case .asDrawn:
            return node.frame.size
        }
    }

    /// Whether a leaf's natural width is (up to) the width offered it: text wraps to it, and a
    /// text field, divider, progress bar or image spans it. Every other leaf is one width whatever
    /// it is offered.
    static func takesTheWidthOffered(_ kind: ElementKind) -> Bool {
        kind.spec.natural.takesTheWidthOffered
    }

    /// Whether a kind keeps its natural size when a row or column stretches its children across
    /// (Ruling M3): a toggle, checkbox, radio button, avatar or symbol drawn any other size is
    /// drawn wrong, so it stays at its size, at the stack's start edge.
    static func keepsItsShape(_ kind: ElementKind) -> Bool {
        kind.spec.keepsItsShape
    }

    /// The sizing a generated or imported node of this kind starts with.
    static func defaultSizing(for kind: ElementKind) -> (width: LayerNode.Sizing, height: LayerNode.Sizing) {
        let fills = kind == .card || kind.spec.fillsWrittenWidth
        return (LayerNode.Sizing(fills ? .fill(weight: 1) : .fit), LayerNode.Sizing(.fit))
    }
}
