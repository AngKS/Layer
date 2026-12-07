import CoreGraphics

extension Catalogue {
    static let chips = ComponentSpec(
        name: "Chips", symbol: "line.3.horizontal.decrease.circle", promptName: "chips",
        writtenNames: ["chips", "filter chips", "chip row", "filters", "tags"],
        exposure: [.screenPrompt, .hostedVoice, .siri],
        modelDescription: "A row of capsules, one chosen, that runs past the edge and scrolls.",
        screenRule: "filters or categories over a list or a feed are chips",
        properties: [
            .texts(.options, default: ["All", "Popular", "New", "Nearby"], maximum: 8, label: "Chips", spokenName: "chips",
                   outline: .words)
                .described("Its chips' words, left to right."),
            .selection(into: .options, label: "Selected", spokenName: "selected chip", outline: .selected)
                .described("Which chip is chosen, counted from 0."),
        ],
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 353, height: 32)),
        minimumSize: CGSize(width: 96, height: 24),
        hasFixedHeight: true,
        natural: .widthOffered(ideal: 353, height: 32),
        runsAcross: true,
        fillsWrittenWidth: true,
        fontSize: .points(15),
        traits: [.fill],
        library: LibraryEntry(section: .controls, position: 65, variants: [
            LibraryVariant(id: "chips", name: "Chips", keywords: ["filter", "tags", "categories", "pills", "choose"]),
        ]),
        a2ui: A2UIMapping(component: "ChoicePicker", marks: ["displayStyle": "chips"], fields: [
            .init(name: "label", source: .name, form: .plain(absent: nil)),
            .init(name: "variant", source: .fixed(.string("mutuallyExclusive"))),
            .init(name: "options", source: .property(.options), form: .options),
            .init(name: "value", source: .property(.selection), form: .chosen(in: .options)),
        ]),
        recipe: Recipe(
            root: .init(view: .chips(options: .property(.options), selection: .property(.selection)), modifiers: [
                .tintIfNotItsKinds,
                .frame,
            ]),
            frame: .init(inferred: .sizeOrFill, positioned: .size))
    )
}
