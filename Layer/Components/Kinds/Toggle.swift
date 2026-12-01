import CoreGraphics

extension Catalogue {
    static let toggle = ComponentSpec(
        name: "Toggle", symbol: "switch.2", promptName: "toggle",
        writtenNames: ["toggle", "switch"],
        sketchHint: "a small pill with a circle (its knob) nearer one end than the middle.",
        exposure: .everywhere,
        properties: [.isOn(label: "On")],
        size: .fixed(CGSize(width: 51, height: 31)),
        natural: .fixed(CGSize(width: 51, height: 31)), keepsItsShape: true,
        keepsSketchedPosition: true,
        traits: [.fill],
        marks: .knob,
        library: LibraryEntry(section: .controls, position: 10, variants: [
            LibraryVariant(id: "toggle", name: "Toggle", keywords: ["switch", "on", "off", "setting"]),
        ]),
        a2ui: .onOff("LayerToggle"),
        recipe: Recipe(
            root: .init(view: .toggle(isOn: .property(.isOn), label: .name), modifiers: [
                .init(.labelsHidden),
                .tintIfNotItsKinds,
                .frame,
            ]),
            frame: .init(inferred: .none, positioned: .size))
    )
}
