import CoreGraphics

extension Catalogue {
    static let divider = ComponentSpec(
        name: "Divider", symbol: "minus", promptName: "divider",
        writtenNames: ["divider", "separator", "line", "rule"],
        exposure: .everywhere,
        size: .fixed(CGSize(width: 333, height: 1)),
        minimumSize: CGSize(width: 32, height: 1),
        hasFixedHeight: true,
        natural: .widthOffered(ideal: 1, height: 1),
        runsAcross: true,
        fillsWrittenWidth: true,
        traits: [],
        library: LibraryEntry(section: .controls, position: 50, variants: [
            LibraryVariant(id: "divider", name: "Divider", keywords: ["separator", "line", "rule", "hr"]),
        ]),
        a2ui: A2UIMapping(component: "Divider"),
        recipe: Recipe(
            root: .init(view: .divider, modifiers: [.frame]),
            frame: .init(inferred: .widthOrNone, positioned: .width))
    )
}
