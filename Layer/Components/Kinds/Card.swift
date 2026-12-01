import CoreGraphics

extension Catalogue {
    static let card = ComponentSpec(
        name: "Card", symbol: "rectangle.inset.filled", promptName: "card",
        writtenNames: [],
        // Made, never added: no one is told about it.
        exposure: [],
        isAskedForOnScreens: false,
        size: .fixed(.zero),
        minimumSize: CGSize(width: 8, height: 8),
        natural: .fixed(.zero),
        tint: DesignTokens.standard.card.fill,
        cornerRadius: .points(DesignTokens.standard.card.radius),
        hasEffects: true,
        traits: [.fill, .cornerRadius, .border],
        recipe: Recipe(root: .init(view: .panel(fill: .style(.fill))), frame: .unwritten)
    )
}
