import SwiftUI

struct ElementView: View {
    let node: LayerNode
    let isLaidOut: Bool
    let tokens: DesignTokens
    let scheme: ColorSchemeChoice

    init(node: LayerNode, isLaidOut: Bool = false, tokens: DesignTokens = .standard, scheme: ColorSchemeChoice = .light) {
        self.node = node
        self.isLaidOut = isLaidOut
        self.tokens = tokens
        self.scheme = scheme
    }

    struct TextFit: Equatable {
        var lineLimit: Int?
        var shrinks: Bool
        var vertical: VerticalAlignment
    }

    static func textFit(for kind: ElementKind, isLaidOut: Bool) -> TextFit {
        if case .text(_, let fit) = kind.spec.recipe.root.view { return textFit(fit, isLaidOut: isLaidOut) }
        return textFit(nil, isLaidOut: isLaidOut)
    }

    static func textFit(_ fit: Recipe.TextFit?, isLaidOut: Bool) -> TextFit {
        if isLaidOut { return TextFit(lineLimit: nil, shrinks: false, vertical: .top) }
        return switch fit {
        case .oneShrinkingLine: TextFit(lineLimit: 1, shrinks: true, vertical: .center)
        case .top: TextFit(lineLimit: nil, shrinks: false, vertical: .top)
        case .centred, nil: TextFit(lineLimit: nil, shrinks: false, vertical: .center)
        }
    }

    var textFit: TextFit { Self.textFit(for: node.kind, isLaidOut: isLaidOut) }

    var body: some View {
        let radius = node.resolvedCornerRadius(tokens: tokens)
        RecipeView(step: node.kind.spec.recipe.root, reading: RecipeReading(node: node, tokens: tokens, scheme: scheme), isLaidOut: isLaidOut)
            .overlay {
                if node.hasBorder, node.resolvedBorderWidth > 0 {
                    RoundedRectangle(cornerRadius: node.hasCornerRadius ? radius : 0, style: .continuous)
                        .strokeBorder(node.resolvedBorderColor(tokens: tokens, scheme: scheme).color, lineWidth: node.resolvedBorderWidth)
                }
            }
            .modifier(ElementShadow(isOn: node.style.hasShadow))
            .overlay {
                if node.showsSelectedChrome {
                    RoundedRectangle(cornerRadius: node.hasCornerRadius ? radius : 8, style: .continuous)
                        .strokeBorder(tokens.colors.accent.resolved(scheme).color, lineWidth: 2)
                        .background(tokens.colors.accent.resolved(scheme).color.opacity(0.12),
                                    in: .rect(cornerRadius: node.hasCornerRadius ? radius : 8))
                }
            }
            .overlay {
                if node.showsErrorChrome {
                    RoundedRectangle(cornerRadius: node.hasCornerRadius ? radius : 8, style: .continuous)
                        .strokeBorder(Color.red, lineWidth: 2)
                }
            }
            .opacity(node.resolvedOpacity)
            .allowsHitTesting(node.controlState != .disabled)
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
