import CoreGraphics

extension Catalogue {
    /// Written inside `LabeledContent`, its picker's label hidden (plan 4, call 8): outside a `Form` a menu picker shows
    /// only its value, where the canvas draws the label leading.
    static let pickerMenu = ComponentSpec(
        name: "Picker Menu", symbol: "chevron.up.chevron.down", promptName: "pickerMenu",
        writtenNames: ["picker menu", "picker", "menu picker", "dropdown", "pop-up button"],
        exposure: [.screenPrompt, .hostedVoice, .onDeviceVoice, .siri],
        modelDescription: "A menu picker: its words, and one of its options chosen.",
        screenRule: "one choice from a longer list is a picker menu",
        properties: [
            .text(placeholder: "Sort by").described("The words before its choice, such as Sort by."),
            .texts(.options, default: ["Newest", "Oldest", "Price"], maximum: 12, label: "Options", spokenName: "options",
                   outline: .named("options"))
                .described("Its options' words, in the order the menu lists them."),
            .selection(into: .options, label: "Selected", spokenName: "selected option", outline: .selected)
                .described("Which option is chosen, counted from 0."),
        ],
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 353, height: 44)),
        minimumSize: CGSize(width: 120, height: 32),
        natural: .widthOffered(ideal: 353, height: 44),
        runsAcross: true,
        fillsWrittenWidth: true,
        traits: [.border, .fill],
        library: LibraryEntry(section: .inputs, position: 20, variants: [
            LibraryVariant(id: "pickerMenu", name: "Picker Menu",
                           keywords: ["dropdown", "menu", "select", "sort", "popup", "choose"]),
        ]),
        a2ui: A2UIMapping(component: "ChoicePicker", fields: [
            .init(name: "label", source: .property(.text), form: .plain(absent: .string(""))),
            .init(name: "variant", source: .fixed(.string("mutuallyExclusive"))),
            .init(name: "options", source: .property(.options), form: .options),
            .init(name: "value", source: .property(.selection), form: .chosen(in: .options)),
        ], readsForeign: false),
        recipe: Recipe(
            root: .init(view: .labeledContent(label: .property(.text), content: [
                .init(view: .picker(label: .property(.text), options: .property(.options), selection: .property(.selection),
                                    style: .menu), modifiers: [.init(.labelsHidden)]),
            ]), modifiers: [
                .ownTextStyle,
                .ownTextColour,
                .tintIfNotItsKinds,
                .frame,
            ]),
            frame: .init(inferred: .sizeOrFill, positioned: .size))
    )
}
