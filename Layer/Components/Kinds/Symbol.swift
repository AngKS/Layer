import CoreGraphics

extension Catalogue {
    static let symbol = ComponentSpec(
        name: "Symbol", symbol: "star", promptName: "symbol",
        writtenNames: ["symbol", "icon", "sf symbol"],
        exposure: .everywhere,
        properties: [.symbolName],
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 44, height: 44)),
        minimumSize: CGSize(width: 12, height: 12),
        natural: .fixed(CGSize(width: 44, height: 44)), keepsItsShape: true,
        keepsSketchedPosition: true,
        tint: Theme.inkTint,
        traits: [.fill],
        a2ui: A2UIMapping(component: "LayerSymbol", fields: [
            .init(name: "name", source: .property(.symbol), form: .plain(absent: .string("square.dashed"))),
        ]),
        recipe: Recipe(
            root: .init(view: .image(.systemName(.property(.symbol), fallback: "questionmark.square.dashed")), modifiers: [
                .init(.resizable),
                .init(.scaledToFit),
                .frame,
                .init(.foregroundStyle(.style(.tint)), when: .differsFromKind(.tint)),
            ]),
            frame: .init(inferred: .size, positioned: .size))
    )
}
