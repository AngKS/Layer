import CoreGraphics

extension Catalogue {
    static let secureField = ComponentSpec(
        name: "Secure Field", symbol: "lock.rectangle", promptName: "secureField",
        writtenNames: ["secure field", "password field", "passcode field"],
        exposure: [.screenPrompt, .hostedVoice, .siri],
        modelDescription: "A secure field: a text field whose words are hidden as they are typed.",
        screenRule: "a password or passcode goes in a secure field",
        properties: [.text(placeholder: "Password").described("The prompt it shows until something is typed, such as Password.")],
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 333, height: 48)),
        natural: .widthOffered(ideal: 280, height: 48),
        runsAcross: true,
        fillsWrittenWidth: true,
        fontSize: .points(16), textColour: .colour(RGBColor(hex: 0x9A9892)), cornerRadius: .points(12),
        traits: [.border, .cornerRadius, .textAlignment],
        minimumHeight: 44,
        library: LibraryEntry(section: .inputs, position: 12, variants: [
            LibraryVariant(id: "secureField", name: "Secure Field", keywords: ["password", "passcode", "secret", "login", "input"],
                           properties: [.text: .text("Password")]),
        ]),
        a2ui: A2UIMapping(component: "TextField", variant: "obscured", fields: [
            .init(name: "label", source: .property(.text), form: .plain(absent: .string(""))),
            .init(name: "value", source: .fixed(.string(""))),
        ]),
        recipe: Recipe(
            root: .init(view: .textField(prompt: .property(.text), form: .secure), modifiers: [
                .init(.multilineTextAlignment(.style(.textAlignment)), when: .all([.notLeading, .only([.inferred, .laidOut])])),
                .init(.padding(16, acrossOnly: true)),
                .frame,
            ]),
            frame: .init(inferred: .sizeOrFill, positioned: .size))
    )
}
