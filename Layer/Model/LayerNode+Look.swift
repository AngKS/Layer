import CoreGraphics

extension LayerNode {
    var resolvedTint: RGBColor { style.tint ?? kind.spec.tint }

    func resolvedFill(tokens: DesignTokens) -> RGBColor {
        kind == .card ? style.tint ?? tokens.card.fill : resolvedTint
    }

    func resolvedFontSize(tokens: DesignTokens) -> CGFloat {
        NaturalSize.fontSize(of: self, tokens: tokens)
    }

    var resolvedFontWeight: FontWeightChoice { NaturalSize.fontWeight(of: self) }

    var resolvedTextColor: RGBColor {
        if let textColor = style.textColor { return textColor }
        return switch kind.spec.textColour {
        case .colour(let colour): colour
        case .onFill: resolvedButtonLook == .filled ? RGBColor(hex: 0xFFFFFF) : resolvedTint
        }
    }

    func resolvedCornerRadius(tokens: DesignTokens) -> CGFloat {
        if let radius = style.cornerRadius { return radius }
        return kind == .card ? tokens.card.radius : kind.spec.cornerRadius.points(in: frame)
    }

    var resolvedOpacity: Double { style.opacity ?? 1 }

    var resolvedButtonLook: ButtonLook { content.buttonLook ?? .filled }

    var resolvedValue: Double { min(max(content.value ?? 0.5, 0), 1) }

    var resolvedTextAlignment: TextAlignmentChoice { style.textAlignment ?? kind.spec.textAlignment }

    var resolvedBorderWidth: CGFloat { max(style.borderWidth ?? 0, 0) }
    var resolvedBorderColor: RGBColor { style.borderColor ?? Theme.inkTint }

    var hasFill: Bool { kind.spec.traits.contains(.fill) }
    var hasCornerRadius: Bool { kind.spec.traits.contains(.cornerRadius) }
    var hasBorder: Bool { kind.spec.traits.contains(.border) }

    var displayName: String {
        guard let name, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return kindName }
        return name
    }

    var kindName: String {
        if let block { return block.name }
        guard kind == .group else { return kind.layerName }
        return switch resolvedLayout {
        case .free: kind.layerName
        case .stack(let stack): stack.axis == .horizontal ? "Row" : "Column"
        case .grid: "Grid"
        case .overlay: "Overlay"
        }
    }
}
