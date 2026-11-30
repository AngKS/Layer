import CoreGraphics

extension Catalogue {
    static let text = ComponentSpec(
        name: "Text", symbol: "character.textbox", promptName: "text",
        writtenNames: ["text", "label"],
        properties: [.text(placeholder: "Text")],
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 200, height: 24)),
        looseSize: .wideAsDrawn(80...600),
        natural: .measuredText, wordsInset: 0, designTextSize: .text,
        traits: [.border, .textAlignment],
        minimumFontSize: 11,
        a2ui: .plainText
    )
}
