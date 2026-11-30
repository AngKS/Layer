import CoreGraphics

extension Catalogue {
    static let progress = ComponentSpec(
        name: "Progress Bar", symbol: "progress.indicator", promptName: "progressBar",
        writtenNames: ["progress", "progress bar", "progress view", "loading bar"],
        sketchHint: "a long, very thin outline, often partly shaded in.",
        exposure: .everywhere,
        properties: [.progress],
        size: .fixed(CGSize(width: 333, height: 6)),
        minimumSize: CGSize(width: 32, height: 1),
        natural: .widthOffered(ideal: 333, height: 6),
        runsAcross: true,
        sketchFit: .box(narrowest: 60),
        fillsWrittenWidth: true,
        cornerRadius: .ofShorterSide(0.5),
        traits: [.border, .fill, .cornerRadius],
        marks: .shading,
        library: LibraryEntry(section: .controls, position: 40, variants: [
            LibraryVariant(id: "progress", name: "Progress Bar", keywords: ["loading", "bar", "percent", "meter"]),
        ]),
        a2ui: A2UIMapping(component: "LayerProgress", fields: [.init(name: "value", source: .property(.value), form: .fraction)]),
        recipe: Recipe(
            root: .init(view: .progress(.property(.value)), modifiers: [
                .tintIfNotItsKinds,
                .frame,
            ]),
            frame: .init(inferred: .widthOrNone, positioned: .width))
    )
}
