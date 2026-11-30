import CoreGraphics

extension Catalogue {
    /// What it is drawn as is the element's own `shape`. Not something a sketch is read
    /// as, nor written in a generated screen: shapes are added from the library.
    static let shape = ComponentSpec(
        name: "Shape", symbol: "square.on.circle", promptName: "shape",
        writtenNames: [],
        exposure: .siri,
        properties: [.shapeKind, .isOn(label: "Filled")],
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 100, height: 100)),
        minimumSize: CGSize(width: 8, height: 8),
        natural: .fixed(CGSize(width: 100, height: 100)),
        keepsSketchedPosition: true,
        cornerRadius: .points(16),
        traits: [.fill],
        a2ui: A2UIMapping(component: "LayerShape", fields: [
            .init(name: "shape", source: .property(.shape), form: .plain(absent: .string("rectangle"))),
            .init(name: "filled", source: .property(.isOn), form: .plain(absent: .bool(true))),
        ]),
        recipe: Recipe(
            root: .init(view: .shape(kind: .property(.shape), filled: .property(.isOn)), modifiers: [.frame]),
            frame: .init(inferred: .size, positioned: .size))
    )
}
