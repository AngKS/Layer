import CoreGraphics

extension Catalogue {
    static let group = ComponentSpec(
        name: "Group", symbol: "rectangle.3.group", promptName: "group",
        writtenNames: [],
        exposure: [],
        isAskedForOnScreens: false,
        size: .fixed(.zero),
        minimumSize: CGSize(width: 8, height: 8),
        natural: .fixed(.zero),
        hasEffects: false,
        traits: [],
        recipe: Recipe(root: .init(view: .empty), frame: .unwritten)
    )
}
