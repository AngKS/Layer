import CoreGraphics

extension Catalogue {
    static let listRow = ComponentSpec(
        name: "List Row", symbol: "list.bullet.rectangle", promptName: "listRow",
        writtenNames: ["list row", "settings row", "list item", "table row"],
        exposure: [.screenPrompt, .hostedVoice, .onDeviceVoice, .siri],
        modelDescription: "A list row: an optional symbol, its words, an optional detail on the right, and a chevron.",
        screenRule: "settings that open a page of their own are list rows, with their value as detail",
        sample: [.symbol: .text("bell"), .detail: .text("On")],
        properties: [
            PropertySpec(key: .symbol, type: .symbol, defaultValue: nil, placeholder: nil, label: "Symbol", spokenName: "symbol",
                         outline: .named("symbol"))
                .described("Its SF Symbol, leading; none for no symbol."),
            .text(placeholder: "Notifications").described("Its words, such as Notifications."),
            PropertySpec(key: .detail, type: .text, defaultValue: .text(""), placeholder: nil, label: "Detail",
                         spokenName: "detail", outline: .named("detail"))
                .described("Words on its right, in grey, such as On; none for no detail."),
            PropertySpec(key: .accessory, type: .choice(["chevron", "none"]), defaultValue: .text("chevron"), placeholder: nil,
                         label: "Accessory", spokenName: "accessory", outline: .lookWords([
                             ValueWords(value: .text("chevron"), words: ["chevron", "disclosure"]),
                             ValueWords(value: .text("none"), words: ["no chevron", "no accessory"]),
                         ]))
                .described("Whether a chevron ends it: chevron or none."),
        ],
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 353, height: 44)),
        minimumSize: CGSize(width: 120, height: 32),
        natural: .widthOffered(ideal: 353, height: 44),
        runsAcross: true,
        fillsWrittenWidth: true,
        traits: [.border],
        library: LibraryEntry(section: .navigation, position: 10, variants: [
            LibraryVariant(id: "listRow", name: "List Row", keywords: ["settings", "row", "cell", "disclosure", "chevron", "table"],
                           properties: [.text: .text("Notifications"), .symbol: .text("bell")]),
        ]),
        a2ui: A2UIMapping(component: "Row", fields: [
            .init(name: "align", source: .fixed(.string("center"))),
            .init(name: "children", source: .property(.symbol), form: .part(component: "Icon", field: "name")),
            .init(name: "children", source: .property(.text), form: .part(component: "Text", field: "text")),
            .init(name: "children", source: .property(.detail), form: .part(component: "Text", field: "text")),
            .init(name: "children", source: .property(.accessory),
                  form: .part(component: "Icon", field: "name", words: ["chevron": "arrowForward"])),
        ], readsForeign: false, flatComponent: "LayerListRow"),
        recipe: Recipe(
            root: .init(view: .hStack([
                .init(view: .label(title: .property(.text), symbol: .property(.symbol))),
                .init(view: .spacer),
                .init(view: .text(.property(.detail), fit: .top),
                      modifiers: [.init(.foregroundStyle(.role(.secondary))), .init(.lineLimit(1))], when: .has(.detail)),
                .init(view: .glyph(.literal(.text("chevron.right"))),
                      modifiers: [.init(.font(.textStyle(".footnote", at: 13))), .init(.foregroundStyle(.role(.tertiary)))],
                      when: .equals(.accessory, .text("chevron"))),
            ], spacing: 12), modifiers: [
                .ownTextStyle,
                .ownTextColour,
                .frame,
            ]),
            frame: .init(inferred: .sizeOrFill, positioned: .size))
    )
}
