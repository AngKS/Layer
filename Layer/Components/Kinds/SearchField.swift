import CoreGraphics

extension Catalogue {
    static let searchField = ComponentSpec(
        name: "Search Field", symbol: "magnifyingglass", promptName: "searchField",
        writtenNames: ["search field", "search bar", "search box"],
        exposure: [.screenPrompt, .hostedVoice, .siri],
        modelDescription: "A search field: a grey capsule with a magnifying glass and its prompt.",
        screenRule: "a screen that finds things in a list starts with a search field",
        properties: [.text(placeholder: "Search").described("The prompt it shows until something is typed, such as Search recipes.")],
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 353, height: 36)),
        minimumSize: CGSize(width: 96, height: 28),
        natural: .widthOffered(ideal: 353, height: 36),
        runsAcross: true,
        fillsWrittenWidth: true,
        textColour: .colour(RGBColor(hex: 0x9A9892)), cornerRadius: .ofHeight(0.5),
        traits: [.border, .cornerRadius],
        library: LibraryEntry(section: .inputs, position: 11, variants: [
            LibraryVariant(id: "searchField", name: "Search Field", keywords: ["search", "find", "filter", "input", "field"],
                           properties: [.text: .text("Search")]),
        ]),
        a2ui: A2UIMapping(component: "LayerSearchField", fields: [
            .init(name: "label", source: .property(.text), form: .plain(absent: .string(""))),
        ]),
        recipe: Recipe(
            root: .init(view: .textField(prompt: .property(.text), form: .search), modifiers: [
                .init(.padding(12, acrossOnly: true)),
                .frame,
            ]),
            frame: .init(inferred: .sizeOrFill, positioned: .size))
    )
}
