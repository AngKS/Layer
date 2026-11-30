import CoreGraphics

extension Catalogue {
    static let textField = ComponentSpec(
        name: "Text Field", symbol: "character.cursor.ibeam", promptName: "textField",
        writtenNames: ["text field", "textfield", "field", "input", "search field", "email field", "password field"],
        sketchHint: "a wide box with squarish or slightly rounded corners. Often stacked with other text fields in the upper or middle part of a screen.",
        properties: [.text(placeholder: "Placeholder")],
        size: .fixed(CGSize(width: 333, height: 48)),
        natural: .widthOffered(ideal: 280, height: 48),
        runsAcross: true,
        sketchFit: .box(narrowest: 120),
        fillsWrittenWidth: true,
        fontSize: .points(16), textColour: .colour(RGBColor(hex: 0x9A9892)), cornerRadius: .points(12),
        traits: [.border, .cornerRadius, .textAlignment],
        minimumHeight: 44,
        a2ui: A2UIMapping(component: "TextField", fields: [
            .init(name: "label", source: .property(.text), form: .plain(absent: .string(""))),
            .init(name: "value", source: .fixed(.string(""))),
        ])
    )
}
