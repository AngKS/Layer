import CoreGraphics

extension Catalogue {
    /// Sticky notes are notes about a design, not part of one, so they never join a screen.
    static let stickyNote = ComponentSpec(
        name: "Sticky Note", symbol: "note.text", promptName: "stickyNote",
        writtenNames: ["sticky note", "note"],
        exposure: .siri,
        properties: [.text(placeholder: "Note")],
        belongsOnScreens: false,
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 150, height: 150)),
        looseSize: .squareAsDrawn(100...320),
        // Fixed, though §4 lists it with measured words; its words sit 12 in, as the canvas draws them.
        natural: .fixed(CGSize(width: 150, height: 150)), wordsInset: 12,
        tint: Theme.stickyNote,
        fontSize: .points(15), cornerRadius: .points(6),
        textAlignment: .center,
        traits: [.border, .fill, .cornerRadius, .textAlignment],
        library: LibraryEntry(section: .notes, position: 10, variants: [
            LibraryVariant(id: "stickyNote", name: "Sticky Note", keywords: ["note", "comment", "annotation", "post-it"]),
        ]),
        a2ui: .plainText
    )
}
