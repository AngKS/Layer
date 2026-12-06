import CoreGraphics

extension Catalogue {
    static let segmentedControl = ComponentSpec(
        name: "Segmented Control", symbol: "rectangle.split.3x1.fill", promptName: "segmentedControl",
        writtenNames: ["segmented control", "segmented picker", "segments", "segment control"],
        exposure: [.screenPrompt, .hostedVoice, .onDeviceVoice, .siri],
        modelDescription: "A segmented control: two to five segments, one chosen.",
        screenRule: "a switch between two to five views of one thing is a segmented control",
        properties: [
            .texts(.segments, default: ["Day", "Week", "Month"], maximum: 5, label: "Segments", spokenName: "segments",
                   outline: .words)
                .described("Its segments' words, left to right."),
            .selection(into: .segments, label: "Selected", spokenName: "selected segment", outline: .selected)
                .described("Which segment is chosen, counted from 0."),
        ],
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 353, height: 32)),
        minimumSize: CGSize(width: 96, height: 24),
        hasFixedHeight: true,
        natural: .widthOffered(ideal: 353, height: 32),
        runsAcross: true,
        fillsWrittenWidth: true,
        fontSize: .points(13),
        traits: [.border],
        library: LibraryEntry(section: .controls, position: 60, variants: [
            LibraryVariant(id: "segmentedControl", name: "Segmented Control",
                           keywords: ["segments", "switcher", "filter", "picker"]),
        ]),
        a2ui: A2UIMapping(component: "ChoicePicker", fields: [
            .init(name: "label", source: .name, form: .plain(absent: nil)),
            .init(name: "variant", source: .fixed(.string("mutuallyExclusive"))),
            .init(name: "displayStyle", source: .fixed(.string("chips"))),
            .init(name: "options", source: .property(.segments), form: .options),
            .init(name: "value", source: .property(.selection), form: .chosen(in: .segments)),
        ], readsForeign: false),
        recipe: Recipe(
            root: .init(view: .picker(label: .name, options: .property(.segments), selection: .property(.selection),
                                      style: .segmented), modifiers: [
                .init(.labelsHidden),
                .frame,
                                      ]),
            frame: .init(inferred: .sizeOrFill, positioned: .size))
    )
}
