import CoreGraphics

extension Catalogue {
    /// Sticky notes are notes about a design, not part of one, so they never join a screen.
    static let stickyNote = ComponentSpec(
        name: "Sticky Note", symbol: "note.text", promptName: "stickyNote",
        writtenNames: ["sticky note", "note"],
        properties: [.text(placeholder: "Note")],
        belongsOnScreens: false,
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 150, height: 150)),
        looseSize: .squareAsDrawn(100...320),
        tint: Theme.stickyNote,
        fontSize: .points(15), cornerRadius: .points(6),
        textAlignment: .center,
        traits: [.border, .fill, .cornerRadius, .textAlignment],
        a2ui: .plainText
    )
}
