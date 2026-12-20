import CoreGraphics

extension LayerNode {
    var resolvedTint: RGBColor { resolvedTint(tokens: .standard, scheme: .light) }

    func resolvedTint(tokens: DesignTokens, scheme: ColorSchemeChoice) -> RGBColor {
        if let tint = style.tint { return tint }
        if let token = style.tintToken { return tokens.color(token, scheme: scheme) }
        if let surface = style.surfaceToken { return tokens.surface(surface, scheme: scheme) }
        if scheme == .dark, kind.spec.tint == Theme.accent { return tokens.colors.accent.dark }
        return kind.spec.tint
    }

    func resolvedFill(tokens: DesignTokens) -> RGBColor {
        resolvedFill(tokens: tokens, scheme: .light)
    }

    func resolvedFill(tokens: DesignTokens, scheme: ColorSchemeChoice) -> RGBColor {
        if kind == .card {
            if let tint = style.tint { return tint }
            if let token = style.tintToken { return tokens.color(token, scheme: scheme) }
            if let surface = style.surfaceToken { return tokens.surface(surface, scheme: scheme) }
            return tokens.cardFillPair.resolved(scheme)
        }
        return resolvedTint(tokens: tokens, scheme: scheme)
    }

    func resolvedFontSize(tokens: DesignTokens) -> CGFloat {
        NaturalSize.fontSize(of: self, tokens: tokens)
    }

    var resolvedFontWeight: FontWeightChoice { NaturalSize.fontWeight(of: self) }

    var resolvedTextColor: RGBColor { resolvedTextColor(tokens: .standard, scheme: .light) }

    func resolvedTextColor(tokens: DesignTokens, scheme: ColorSchemeChoice) -> RGBColor {
        if let textColor = style.textColor { return textColor }
        if let token = style.textColorToken { return tokens.color(token, scheme: scheme) }
        switch kind.spec.textColour {
        case .colour(let colour):
            if scheme == .dark { return tokens.colors.label.dark }
            return colour
        case .onFill:
            if resolvedButtonLook == .filled { return RGBColor(hex: 0xFFFFFF) }
            return resolvedTint(tokens: tokens, scheme: scheme)
        }
    }

    func resolvedCornerRadius(tokens: DesignTokens) -> CGFloat {
        if let radius = style.cornerRadius { return radius }
        if let token = style.radiusToken { return tokens.radius(token) }
        return kind == .card ? tokens.card.radius : kind.spec.cornerRadius.points(in: frame)
    }

    var resolvedOpacity: Double { (style.opacity ?? 1) * controlState.canvasOpacity }

    var showsSelectedChrome: Bool { controlState == .selected }

    var showsErrorChrome: Bool { controlState == .error }

    var resolvedButtonLook: ButtonLook { content.buttonLook ?? .filled }

    var resolvedValue: Double { min(max(content.value ?? 0.5, 0), 1) }

    var resolvedTextAlignment: TextAlignmentChoice { style.textAlignment ?? kind.spec.textAlignment }

    var resolvedBorderWidth: CGFloat { max(style.borderWidth ?? 0, 0) }
    var resolvedBorderColor: RGBColor { resolvedBorderColor(tokens: .standard, scheme: .light) }

    func resolvedBorderColor(tokens: DesignTokens, scheme: ColorSchemeChoice) -> RGBColor {
        if let borderColor = style.borderColor { return borderColor }
        if let token = style.borderColorToken { return tokens.color(token, scheme: scheme) }
        return scheme == .dark ? tokens.colors.separator.dark : Theme.inkTint
    }

    func laidOutPadding(tokens: DesignTokens) -> Padding {
        if padding != Padding() { return padding }
        guard let token = style.spacingToken else { return padding }
        return Padding(all: tokens.spacing(token))
    }

    func laidOutSpacing(_ spacing: CGFloat, tokens: DesignTokens) -> CGFloat {
        style.spacingToken.map { tokens.spacing($0) } ?? spacing
    }

    var usesDynamicType: Bool { style.fontSize == nil && style.textStyle != nil }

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
