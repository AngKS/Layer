import CoreGraphics

extension Catalogue {
    static let checkbox = ComponentSpec(
        name: "Checkbox", symbol: "checkmark.square", promptName: "checkbox",
        writtenNames: ["checkbox", "check box", "tick box"],
        sketchHint: "a tiny square, often with a tick or an X in it, usually beside a label.",
        properties: [.isOn(label: "Checked")],
        size: .fixed(CGSize(width: 24, height: 24)),
        minimumSize: CGSize(width: 12, height: 12),
        natural: .fixed(CGSize(width: 24, height: 24)), keepsItsShape: true,
        keepsSketchedPosition: true,
        cornerRadius: .ofShorterSide(0.25),
        traits: [.fill, .cornerRadius],
        marks: .mark,
        a2ui: .onOff("CheckBox")
    )
}
