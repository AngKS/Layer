import CoreGraphics

extension Catalogue {
    static let textArea = ComponentSpec(
        name: "Text Area", symbol: "text.page", promptName: "textArea",
        writtenNames: ["text area", "text view", "multiline field", "notes field", "comment box"],
        exposure: [.screenPrompt, .hostedVoice, .siri],
        modelDescription: "A text area: a tall field for a few lines of writing, its prompt at the top.",
        screenRule: "a few lines of writing, such as a note, a message or a review, go in a text area",
        properties: [.text(placeholder: "Notes").described("The prompt it shows until something is typed, such as Notes.")],
        isAskedForOnScreens: false,
        size: .tallAsDrawn(width: 333, height: 120...320, step: 8),
        natural: .widthOffered(ideal: 280, height: 120),
        runsAcross: true,
        fillsWrittenWidth: true,
        fontSize: .points(16), textColour: .colour(RGBColor(hex: 0x9A9892)), cornerRadius: .points(12),
        traits: [.border, .cornerRadius, .textAlignment],
        minimumHeight: 44,
        library: LibraryEntry(section: .inputs, position: 14, variants: [
            LibraryVariant(id: "textArea", name: "Text Area", keywords: ["notes", "message", "comment", "multiline", "textbox"],
                           properties: [.text: .text("Notes")]),
        ]),
        a2ui: A2UIMapping(component: "TextField", variant: "longText", fields: [
            .init(name: "label", source: .property(.text), form: .plain(absent: .string(""))),
            .init(name: "value", source: .fixed(.string(""))),
        ]),
        recipe: Recipe(
            root: .init(view: .textField(prompt: .property(.text), form: .multiline), modifiers: [
                .init(.multilineTextAlignment(.style(.textAlignment)), when: .all([.notLeading, .only([.inferred, .laidOut])])),
                .init(.padding(12, acrossOnly: false)),
                .frame,
            ]),
            frame: .init(inferred: .sizeOrFill, positioned: .size))
    )
}
