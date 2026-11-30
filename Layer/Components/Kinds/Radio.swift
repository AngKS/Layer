import CoreGraphics

extension Catalogue {
    static let radio = ComponentSpec(
        name: "Radio Button", symbol: "largecircle.fill.circle", promptName: "radioButton",
        writtenNames: ["radio", "radio button", "option"],
        sketchHint: "a tiny circle, under about \(SketchConventions.radioPoints) points across, often with a dot in it, usually one of a column of them.",
        exposure: .everywhere,
        properties: [.isOn(label: "Selected")],
        size: .fixed(CGSize(width: 24, height: 24)),
        minimumSize: CGSize(width: 12, height: 12),
        staysSquare: true,
        natural: .fixed(CGSize(width: 24, height: 24)), keepsItsShape: true,
        keepsSketchedPosition: true,
        cornerRadius: .ofShorterSide(0.5),
        traits: [.fill],
        marks: .mark,
        library: LibraryEntry(section: .controls, position: 30, variants: [
            LibraryVariant(id: "radio", name: "Radio Button", keywords: ["option", "choice", "select"]),
        ]),
        a2ui: .onOff("LayerRadio"),
        recipe: Recipe(
            root: .init(view: .radio(isOn: .property(.isOn)), modifiers: [
                .init(.resizable),
                .init(.scaledToFit),
                .frame,
            ]),
            frame: .init(inferred: .size, positioned: .size))
    )
}
