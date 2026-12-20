import CoreGraphics
import Foundation

enum NaturalSize {
    static func fontSize(of node: LayerNode) -> CGFloat {
        fontSize(of: node, tokens: .standard)
    }

    static func fontSize(of node: LayerNode, tokens: DesignTokens) -> CGFloat {
        if let size = node.style.fontSize { return size }
        if let textStyle = node.style.textStyle { return textStyle.defaultSize }
        return fontSize(of: node.kind.spec, frame: node.frame, tokens: tokens)
    }

    private static func fontSize(of spec: ComponentSpec, frame: CGRect, tokens: DesignTokens) -> CGFloat {
        if let size = spec.designTextSize { return size.points(in: tokens.textSizes) }
        return ownFontSize(of: spec, frame: frame)
    }

    private static func ownFontSize(of spec: ComponentSpec, frame: CGRect) -> CGFloat {
        switch spec.fontSize {
        case .points(let points): return points
        case .ofHeight(let fraction):
            if case .fixed(let size) = spec.size { return fraction * size.height }
            return fraction * frame.height
        }
    }

    static func isMeasuredDifferently(_ node: LayerNode, with a: DesignTokens, and b: DesignTokens) -> Bool {
        guard node.style.fontSize == nil, node.style.textStyle == nil, let size = node.kind.spec.designTextSize else { return false }
        return size.points(in: a.textSizes) != size.points(in: b.textSizes)
    }

    static func fontWeight(of node: LayerNode) -> FontWeightChoice {
        node.style.fontWeight ?? node.kind.spec.fontWeight
    }

    static func of(_ node: LayerNode, width: CGFloat?, measure: TextMeasure, tokens: DesignTokens = .standard) -> CGSize {
        let spec = node.kind.spec
        switch spec.natural {
        case .measuredText:
            let fontSize = fontSize(of: node, tokens: tokens)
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

    static func takesTheWidthOffered(_ kind: ElementKind) -> Bool {
        kind.spec.natural.takesTheWidthOffered
    }

    static func measuresItsWords(_ kind: ElementKind) -> Bool {
        kind.spec.natural.measuresItsWords
    }

    static func keepsItsShape(_ kind: ElementKind) -> Bool {
        kind.spec.keepsItsShape
    }

    static func defaultSizing(for kind: ElementKind) -> (width: LayerNode.Sizing, height: LayerNode.Sizing) {
        let fills = kind == .card || kind.spec.fillsWrittenWidth
        return (LayerNode.Sizing(fills ? .fill(weight: 1) : .fit), LayerNode.Sizing(.fit))
    }
}
