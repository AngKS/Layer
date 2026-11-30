import CoreGraphics

extension Catalogue {
    static let image = ComponentSpec(
        name: "Image", symbol: "photo", promptName: "image",
        writtenNames: ["image", "photo", "picture", "hero", "hero image", "banner"],
        sketchHint: "a large box, about as tall as it is wide or taller.",
        exposure: .everywhere,
        properties: [.picture, .aspect],
        size: .tallAsDrawn(width: 333, height: 120...520, step: 8),
        natural: .widthOffered(ideal: 333, height: 200),
        runsAcross: true,
        sketchFit: .box(narrowest: 44),
        fillsWrittenWidth: true,
        cornerRadius: .points(16),
        traits: [.border, .cornerRadius],
        library: LibraryEntry(section: .media, position: 10, variants: [
            LibraryVariant(id: "image", name: "Image", keywords: ["photo", "picture", "hero", "banner", "placeholder"]),
        ]),
        a2ui: .picture()
    )
}
