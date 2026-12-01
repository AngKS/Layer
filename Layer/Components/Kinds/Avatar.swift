import CoreGraphics

extension Catalogue {
    static let avatar = ComponentSpec(
        name: "Avatar", symbol: "person.crop.circle", promptName: "avatar",
        writtenNames: ["avatar", "profile picture", "profile photo"],
        sketchHint: "a circle about \(SketchConventions.radioPoints + 1) points across or more, usually alone rather than in a column.",
        exposure: .everywhere,
        properties: [.picture],
        // As large as it was drawn, within reason.
        size: .squareAsDrawn(side: 40...160, step: 4),
        staysSquare: true,
        natural: .fixed(CGSize(width: 48, height: 48)), keepsItsShape: true,
        keepsSketchedPosition: true,
        cornerRadius: .ofShorterSide(0.5),
        traits: [.border, .cornerRadius],
        library: LibraryEntry(section: .media, position: 20, variants: [
            LibraryVariant(id: "avatar", name: "Avatar", keywords: ["profile", "user", "person", "photo"]),
        ]),
        a2ui: .picture(variant: "avatar"),
        recipe: Recipe(
            root: .init(view: .image(.asset(name: .name, picture: .property(.imageID), fallback: "avatar",
                                            placeholder: .init(symbol: "person.fill", scale: 0.45))), modifiers: [
                .init(.resizable),
                .init(.scaledToFill),
                .frame,
                .init(.clipShape(cornerRadius: .style(.cornerRadius))),
            ]),
            frame: .init(inferred: .size, positioned: .size))
    )
}
