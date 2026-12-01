import CoreGraphics

extension Catalogue {
    /// Several things kept together. Never sketched, written or asked for: it is made by
    /// grouping. Its size is the box round its members, worked out as they change; where it
    /// can go is decided by them. It shows no words, has no fill and no code of its own.
    static let group = ComponentSpec(
        name: "Group", symbol: "rectangle.3.group", promptName: "group",
        writtenNames: [],
        // Made, never added: no one is told about it.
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
