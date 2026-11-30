import SwiftUI

/// One node's own look, drawn to fill whatever frame it is given: its kind's recipe (`RecipeView`), with the border,
/// shadow and opacity any leaf can have round it. A leaf, or a card's fill. What a container holds is drawn by
/// `NodeView`.
struct ElementView: View {
    let node: LayerNode
    /// Its parent lays it out: text is drawn whole and top-aligned, never shrunk (My call 18).
    let isLaidOut: Bool
    /// For a card with no fill or radius of its own, and text with no size of its own.
    let tokens: DesignTokens

    init(node: LayerNode, isLaidOut: Bool = false, tokens: DesignTokens = .standard) {
        self.node = node
        self.isLaidOut = isLaidOut
        self.tokens = tokens
    }

    struct TextFit: Equatable {
        var lineLimit: Int?
        var shrinks: Bool
        var vertical: VerticalAlignment
    }

    /// Laid out: no line limit, no shrinking, top-aligned. Otherwise as the kind's recipe fits its words.
    static func textFit(for kind: ElementKind, isLaidOut: Bool) -> TextFit {
        if case .text(_, let fit) = kind.spec.recipe.root.view { return textFit(fit, isLaidOut: isLaidOut) }
        return textFit(nil, isLaidOut: isLaidOut)
    }

    /// Laid out: no line limit, no shrinking, top-aligned. Otherwise a title's one line that shrinks, centred; a text's
    /// lines from the top; and any other words centred.
    static func textFit(_ fit: Recipe.TextFit?, isLaidOut: Bool) -> TextFit {
        if isLaidOut { return TextFit(lineLimit: nil, shrinks: false, vertical: .top) }
        return switch fit {
        case .oneShrinkingLine: TextFit(lineLimit: 1, shrinks: true, vertical: .center)
        case .top: TextFit(lineLimit: nil, shrinks: false, vertical: .top)
        case .centred, nil: TextFit(lineLimit: nil, shrinks: false, vertical: .center)
        }
    }

    /// How its text is fitted to its frame: `textFit(for:isLaidOut:)` for its kind.
    var textFit: TextFit { Self.textFit(for: node.kind, isLaidOut: isLaidOut) }

    var body: some View {
        let radius = node.resolvedCornerRadius(tokens: tokens)
        // The recipe is read here, when the node's view is built, never per frame.
        RecipeView(step: node.kind.spec.recipe.root, reading: RecipeReading(node: node, tokens: tokens), isLaidOut: isLaidOut)
            .overlay {
                if node.hasBorder, node.resolvedBorderWidth > 0 {
                    RoundedRectangle(cornerRadius: node.hasCornerRadius ? radius : 0, style: .continuous)
                        .strokeBorder(node.resolvedBorderColor.color, lineWidth: node.resolvedBorderWidth)
                }
            }
            .modifier(ElementShadow(isOn: node.style.hasShadow))
            .opacity(node.resolvedOpacity)
    }
}

extension FontWeightChoice {
    var fontWeight: Font.Weight {
        switch self {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        }
    }
}

/// An element's own shadow, there only when it has one: shadows are redrawn on every frame
/// of a zoom or pan, so elements without one shouldn't pay for an empty one.
private struct ElementShadow: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.shadow(color: .black.opacity(0.18), radius: 10, y: 5)
        } else {
            content
        }
    }
}
