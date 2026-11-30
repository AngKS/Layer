import CoreGraphics

extension Catalogue {
    static let button = ComponentSpec(
        name: "Button", symbol: "capsule.fill", promptName: "button",
        writtenNames: ["button", "primary button", "cta"],
        sketchHint: "a wide pill or rounded box. Usually near the bottom of a screen, and a screen rarely has more than one or two.",
        properties: [.text(placeholder: "Continue"), .buttonLook],
        size: .fixed(CGSize(width: 353, height: 50)),
        natural: .labelPlus(padding: 40, minimumWidth: 44, height: 50),
        runsAcross: true,
        sketchFit: .box(narrowest: 88),
        fillsWrittenWidth: true,
        fontWeight: .semibold, textColour: .onFill, cornerRadius: .ofHeight(0.5),
        textAlignment: .center,
        traits: [.border, .fill, .cornerRadius],
        minimumHeight: 44,
        a2ui: A2UIMapping(component: "Button", fields: [
            .init(name: "child", source: .property(.text), form: .textChild),
            .init(name: "variant", source: .property(.buttonLook), form: .words(
                ["filled": "primary", "bordered": "default", "plain": "borderless"], absent: "primary", otherwise: "bordered")),
            // An inert event, never run: the importer knows it as its own (`A2UIImporter.layerActionName`).
            .init(name: "action", source: .fixed(.object(["event": .object(["name": .string("layer.none")])]))),
        ])
    )
}
