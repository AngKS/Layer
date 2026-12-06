import CoreGraphics

extension Catalogue {
    static let stepper = ComponentSpec(
        name: "Stepper", symbol: "plusminus", promptName: "stepper",
        writtenNames: ["stepper", "quantity stepper"],
        exposure: [.screenPrompt, .hostedVoice, .onDeviceVoice, .siri],
        modelDescription: "A stepper: its words and a number raised or lowered by its step, within a range.",
        screenRule: "a small count set one at a time is a stepper",
        properties: [
            .text(placeholder: "Guests").described("The words before its value, such as Guests."),
            .number(.value, default: 2, step: 1, label: "Value", spokenName: "value", outline: .named("value"),
                    within: NumberBounds(lower: .minimum, upper: .maximum))
                .described("Its number, between its minimum and maximum."),
            .number(.minimum, default: 0, step: 1, label: "Minimum", spokenName: "range", outline: .from(to: .maximum))
                .described("Its least value."),
            .number(.maximum, default: 10, step: 1, label: "Maximum", spokenName: "range", outline: .to)
                .described("Its greatest value."),
            .number(.step, default: 1, range: 0.001...PropertySpec.largestNumber, step: 1, label: "Step", spokenName: "step",
                    outline: .named("step"))
                .described("How far it moves at a time; none to move freely."),
        ],
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 353, height: 32)),
        minimumSize: CGSize(width: 160, height: 24),
        hasFixedHeight: true,
        natural: .widthOffered(ideal: 353, height: 32),
        runsAcross: true,
        fillsWrittenWidth: true,
        traits: [.border],
        library: LibraryEntry(section: .controls, position: 80, variants: [
            LibraryVariant(id: "stepper", name: "Stepper", keywords: ["plus", "minus", "count", "quantity", "increment"]),
        ]),
        a2ui: A2UIMapping(component: "LayerStepper", fields: [
            .init(name: "label", source: .property(.text), form: .plain(absent: .string(""))),
            .init(name: "value", source: .property(.value), form: .number),
            .init(name: "min", source: .property(.minimum), form: .number),
            .init(name: "max", source: .property(.maximum), form: .number),
            .init(name: "step", source: .property(.step), form: .number),
        ]),
        recipe: Recipe(
            root: .init(view: .stepper(label: .property(.text), value: .property(.value), minimum: .property(.minimum),
                                       maximum: .property(.maximum), step: .property(.step)), modifiers: [
                .ownTextStyle,
                .ownTextColour,
                .frame,
                                       ]),
            frame: .init(inferred: .sizeOrFill, positioned: .size))
    )
}
