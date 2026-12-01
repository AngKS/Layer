import CoreGraphics

extension Catalogue {
    static let title = ComponentSpec(
        name: "Title", symbol: "textformat", promptName: "title",
        writtenNames: ["title", "heading", "header", "headline", "large title"],
        sketchHint: "a short squiggle near the top. A screen has one title.",
        exposure: .everywhere,
        properties: [.text(placeholder: "Title")],
        size: .fixed(CGSize(width: 228, height: 40)),
        natural: .measuredText, wordsInset: 0, designTextSize: .title,
        // Bigger scribbles are bigger titles: Title 2, Title, or Large Title.
        sketchFit: .words(sizedByHeight: true),
        // A title's text grows and shrinks with its box.
        fontSize: .ofHeight(0.7), fontWeight: .bold, textColour: .colour(RGBColor(hex: 0x000000)),
        textAlignment: .center,
        alignsWithItsContainer: true,
        traits: [.border, .textAlignment],
        minimumFontSize: 11,
        library: LibraryEntry(section: .text, position: 10, variants: [
            LibraryVariant(id: "title", name: "Title", keywords: ["heading", "header", "headline"]),
        ]),
        a2ui: A2UIMapping(component: "Text", fields: [.init(name: "text", source: .property(.text), form: .prefixed("# "))]),
        recipe: Recipe(
            root: .init(view: .text(.property(.text), fit: .oneShrinkingLine), modifiers: [
                .init(.font(.titleStyles)),
                .ownTextColour,
                // Inferred, its alignment is its frame's (`Frame.Inferred.title`).
                .init(.multilineTextAlignment(.style(.textAlignment)), when: .all([.notLeading, .only([.positioned, .laidOut])])),
                .frame,
            ]),
            frame: .init(inferred: .title, positioned: .alignedSize))
    )
}
