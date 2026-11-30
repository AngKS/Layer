import CoreGraphics

extension Catalogue {
    static let body = ComponentSpec(
        name: "Body", symbol: "text.alignleft", promptName: "bodyText",
        writtenNames: ["body", "body text", "description", "paragraph", "subtitle", "caption"],
        sketchHint: "a longer squiggle, or a squiggle below a title or an image.",
        exposure: .everywhere, siriName: "Body Text",
        properties: [.text(placeholder: "A short description goes here, a line or two that says what this is.")],
        size: .fixed(CGSize(width: 297, height: 44)),
        natural: .measuredText, wordsInset: 0, designTextSize: .body,
        sketchFit: .words(sizedByHeight: false),
        fillsWrittenWidth: true,
        // The size of iOS's subheadline: large enough to read, and two lines still fit the
        // body's usual 44 points. About 7.5 to 1 against a white screen: softer than the
        // title, still easy to read.
        fontSize: .points(15), textColour: .colour(RGBColor(hex: 0x55544F)),
        textAlignment: .center,
        alignsWithItsContainer: true,
        traits: [.border, .textAlignment],
        minimumFontSize: 11,
        library: LibraryEntry(section: .text, position: 20, variants: [
            LibraryVariant(id: "body", name: "Body Text", keywords: ["paragraph", "description", "copy", "subtitle"]),
        ]),
        a2ui: .plainText,
        recipe: Recipe(
            root: .init(view: .text(.property(.text), fit: .centred), modifiers: [
                .init(.font(.textStyle(".subheadline", at: 15))),
                .ownTextColour,
                // Always said, except at an exact position, where leading goes without saying.
                .init(.multilineTextAlignment(.style(.textAlignment)), when: .any([.only([.inferred, .laidOut]), .notLeading])),
                .frame,
            ]),
            frame: .init(inferred: .widthOrFill, positioned: .alignedSize))
    )
}
