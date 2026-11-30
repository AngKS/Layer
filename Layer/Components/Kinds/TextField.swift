import CoreGraphics

extension Catalogue {
    static let textField = ComponentSpec(
        name: "Text Field", symbol: "character.cursor.ibeam", promptName: "textField",
        writtenNames: ["text field", "textfield", "field", "input", "search field", "email field", "password field"],
        sketchHint: "a wide box with squarish or slightly rounded corners. Often stacked with other text fields in the upper or middle part of a screen.",
        exposure: .everywhere, purposeNames: ["search field", "email field", "password field"],
        properties: [.text(placeholder: "Placeholder")],
        size: .fixed(CGSize(width: 333, height: 48)),
        natural: .widthOffered(ideal: 280, height: 48),
        runsAcross: true,
        sketchFit: .box(narrowest: 120),
        fillsWrittenWidth: true,
        fontSize: .points(16), textColour: .colour(RGBColor(hex: 0x9A9892)), cornerRadius: .points(12),
        traits: [.border, .cornerRadius, .textAlignment],
        minimumHeight: 44,
        library: LibraryEntry(section: .inputs, position: 10, variants: [
            LibraryVariant(id: "textField", name: "Text Field", keywords: ["input", "field", "form", "email", "textbox"],
                           properties: [.text: .text("Email")]),
            LibraryVariant(id: "searchField", name: "Search Field", keywords: ["search", "find", "input", "field"],
                           properties: [.text: .text("Search")], cornerRadius: 24),
        ]),
        a2ui: A2UIMapping(component: "TextField", fields: [
            .init(name: "label", source: .property(.text), form: .plain(absent: .string(""))),
            .init(name: "value", source: .fixed(.string(""))),
        ]),
        recipe: Recipe(
            root: .init(view: .textField(prompt: .property(.text)), modifiers: [
                .init(.multilineTextAlignment(.style(.textAlignment)), when: .all([.notLeading, .only([.inferred, .laidOut])])),
                .init(.padding(16, acrossOnly: true)),
                .frame,
            ]),
            frame: .init(inferred: .sizeOrFill, positioned: .size))
    )
}
