import CoreGraphics

extension Catalogue {
    static let video = ComponentSpec(
        name: "Video", symbol: "play.rectangle", promptName: "video",
        writtenNames: ["video", "video player", "clip", "movie", "trailer"],
        exposure: [.screenPrompt, .hostedVoice, .siri],
        modelDescription: "A video: a dark panel with a play button, 16:9 unless told otherwise.",
        screenRule: "a clip, a trailer or a lesson to watch is a video",
        properties: [{ var aspect = PropertySpec.aspect; aspect.defaultValue = .text("16:9"); return aspect }()],
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 333, height: 187)),
        minimumSize: CGSize(width: 96, height: 54),
        natural: .widthOffered(ideal: 333, height: 187),
        runsAcross: true,
        fillsWrittenWidth: true,
        cornerRadius: .points(16),
        traits: [.border, .cornerRadius],
        library: LibraryEntry(section: .media, position: 15, variants: [
            LibraryVariant(id: "video", name: "Video", keywords: ["movie", "clip", "player", "trailer", "play"]),
        ]),
        a2ui: A2UIMapping(component: "Video", fields: [
            .init(name: "url", source: .fixed(.string(""))),
        ]),
        recipe: Recipe(
            root: .init(view: .video, modifiers: [
                .frame,
                .init(.clipShape(cornerRadius: .style(.cornerRadius))),
            ]),
            frame: .init(inferred: .size, positioned: .size))
    )
}
