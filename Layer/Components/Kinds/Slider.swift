import CoreGraphics

extension Catalogue {
    static let slider = ComponentSpec(
        name: "Slider", symbol: "slider.horizontal.below.rectangle", promptName: "slider",
        writtenNames: ["slider", "range slider"],
        exposure: [.screenPrompt, .hostedVoice, .onDeviceVoice, .siri],
        modelDescription: "A slider: a number set by dragging its knob between a minimum and a maximum.",
        screenRule: "a level set by dragging is a slider",
        properties: [
            .number(.value, default: 0.5, step: 0.1, label: "Value", spokenName: "value", outline: .named("value"),
                    within: NumberBounds(lower: .minimum, upper: .maximum))
                .described("Where its knob is, between its minimum and maximum."),
            .number(.minimum, default: 0, step: 1, label: "Minimum", spokenName: "range", outline: .from(to: .maximum))
                .described("Its least value."),
            .number(.maximum, default: 1, step: 1, label: "Maximum", spokenName: "range", outline: .to)
                .described("Its greatest value."),
            .number(.step, default: nil, range: 0.001...PropertySpec.largestNumber, step: 0.1, label: "Step", spokenName: "step",
                    outline: .named("step"))
                .described("How far it moves at a time; none to move freely."),
        ],
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 353, height: 28)),
        minimumSize: CGSize(width: 64, height: 20),
        hasFixedHeight: true,
        natural: .widthOffered(ideal: 353, height: 28),
        runsAcross: true,
        fillsWrittenWidth: true,
        traits: [.fill],
        library: LibraryEntry(section: .controls, position: 70, variants: [
            LibraryVariant(id: "slider", name: "Slider", keywords: ["range", "volume", "brightness", "level"]),
        ]),
        a2ui: A2UIMapping(component: "Slider", fields: [
            .init(name: "label", source: .name, form: .plain(absent: nil)),
            .init(name: "min", source: .property(.minimum), form: .number),
            .init(name: "max", source: .property(.maximum), form: .number),
            .init(name: "value", source: .property(.value), form: .number),
            .init(name: "steps", source: .property(.step), form: .steps(minimum: .minimum, maximum: .maximum)),
        ]),
        recipe: Recipe(
            root: .init(view: .slider(value: .property(.value), minimum: .property(.minimum), maximum: .property(.maximum),
                                      step: .property(.step)), modifiers: [
                .tintIfNotItsKinds,
                .frame,
                                      ]),
            frame: .init(inferred: .sizeOrFill, positioned: .size))
    )
}
