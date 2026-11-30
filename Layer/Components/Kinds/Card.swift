import CoreGraphics

extension Catalogue {
    static let card = ComponentSpec(
        name: "Card", symbol: "rectangle.inset.filled", promptName: "card",
        writtenNames: [],
        isAskedForOnScreens: false,
        size: .fixed(.zero),
        minimumSize: CGSize(width: 8, height: 8),
        tint: DesignTokens.standard.card.fill,
        cornerRadius: .points(DesignTokens.standard.card.radius),
        hasEffects: true,
        traits: [.fill, .cornerRadius, .border]
    )
}
