import CoreGraphics

extension Catalogue {
    static let stickyNote = ComponentSpec(
        name: "Sticky Note", symbol: "note.text", promptName: "stickyNote",
        writtenNames: ["sticky note", "note"],
        exposure: .siri,
        properties: [.text(placeholder: "Note")],
        belongsOnScreens: false,
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 150, height: 150)),
        looseSize: .squareAsDrawn(100...320),
        natural: .fixed(CGSize(width: 150, height: 150)), wordsInset: 12,
        tint: Theme.stickyNote,
        fontSize: .points(15), cornerRadius: .points(6),
        textAlignment: .center,
        traits: [.border, .fill, .cornerRadius, .textAlignment],
        library: LibraryEntry(section: .notes, position: 10, variants: [
            LibraryVariant(id: "stickyNote", name: "Sticky Note", keywords: ["note", "comment", "annotation", "post-it"]),
        ]),
        a2ui: .plainText,
        recipe: Recipe(
            root: .init(view: .note(.property(.text)), modifiers: [
                .init(.font(.usual(".body")), when: .only([.positioned])),
                .init(.foregroundStyle(.style(.textColor)), when: .all([.only([.positioned]), .hasOwn(.textColor)])),
                .init(.multilineTextAlignment(.style(.textAlignment)), when: .all([.only([.positioned]), .notLeading])),
                .init(.padding(12, acrossOnly: false), when: .only([.positioned])),
                .frame,
                .init(.background(.style(.tint), cornerRadius: .style(.cornerRadius)), when: .only([.positioned])),
            ]),
            frame: .init(inferred: .none, positioned: .alignedSize))
    )
}
