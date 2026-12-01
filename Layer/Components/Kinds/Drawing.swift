import CoreGraphics

extension Catalogue {
    /// Ink kept as it was drawn. It isn't part of a screen's interface, so it stays on the
    /// open canvas and no code is written for it. Its size is whatever its ink covers.
    static let drawing = ComponentSpec(
        name: "Drawing", symbol: "scribble", promptName: "drawing",
        writtenNames: [],
        exposure: .siri,
        belongsOnScreens: false,
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 120, height: 120)),
        minimumSize: CGSize(width: 8, height: 8),
        natural: .asDrawn,
        tint: Theme.inkTint,
        hasEffects: false,
        traits: [],
        recipe: Recipe(root: .init(view: .ink), frame: .unwritten)
    )
}
