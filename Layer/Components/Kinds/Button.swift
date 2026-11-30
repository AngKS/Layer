import CoreGraphics

extension Catalogue {
    static let button = ComponentSpec(
        name: "Button", symbol: "capsule.fill", promptName: "button",
        writtenNames: ["button", "primary button", "cta"],
        sketchHint: "a wide pill or rounded box. Usually near the bottom of a screen, and a screen rarely has more than one or two.",
        exposure: .everywhere,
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
        library: LibraryEntry(section: .buttons, position: 10, variants: [
            LibraryVariant(id: "button", name: "Button", keywords: ["primary", "cta", "action", "filled"]),
            LibraryVariant(id: "button.bordered", name: "Secondary Button", keywords: ["bordered", "outlined", "outline", "cancel"],
                           properties: [.text: .text("Cancel"), .buttonLook: .text("bordered")]),
            LibraryVariant(id: "button.plain", name: "Link Button", keywords: ["plain", "link", "text button", "tertiary"],
                           properties: [.text: .text("Learn more"), .buttonLook: .text("plain")]),
        ]),
        a2ui: A2UIMapping(component: "Button", fields: [
            .init(name: "child", source: .property(.text), form: .textChild),
            .init(name: "variant", source: .property(.buttonLook), form: .words(
                ["filled": "primary", "bordered": "default", "plain": "borderless"], absent: "primary", otherwise: "bordered")),
            // An inert event, never run: the importer knows it as its own (`A2UIImporter.layerActionName`).
            .init(name: "action", source: .fixed(.object(["event": .object(["name": .string("layer.none")])]))),
        ]),
        recipe: Recipe(
            root: .init(view: .button(label: .property(.text), look: .property(.buttonLook)), modifiers: [
                .init(.font(.usual(".headline"))),
                .init(.foregroundStyle(.style(.textColor))),
                .frame,
            ]),
            frame: .init(inferred: .sizeOrFill, positioned: .size))
    )
}
