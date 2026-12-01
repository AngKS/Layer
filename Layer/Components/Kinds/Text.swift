import CoreGraphics

extension Catalogue {
    static let text = ComponentSpec(
        name: "Text", symbol: "character.textbox", promptName: "text",
        writtenNames: ["text", "label"],
        exposure: .everywhere,
        properties: [.text(placeholder: "Text")],
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 200, height: 24)),
        looseSize: .wideAsDrawn(80...600),
        natural: .measuredText, wordsInset: 0, designTextSize: .text,
        alignsWithItsContainer: true,
        traits: [.border, .textAlignment],
        minimumFontSize: 11,
        library: LibraryEntry(section: .text, position: 30, variants: [
            LibraryVariant(id: "label", name: "Label", keywords: ["text", "caption"], properties: [.text: .text("Label")]),
        ]),
        a2ui: .plainText,
        recipe: Recipe(
            root: .init(view: .text(.property(.text), fit: .top), modifiers: [
                .init(.font(.textStyle(".body", at: 17))),
                .ownTextColour,
                .init(.multilineTextAlignment(.style(.textAlignment)), when: .notLeading),
                .frame,
            ]),
            frame: .init(inferred: .alignedWidth, positioned: .alignedSize))
    )
}
