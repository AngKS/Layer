import CoreGraphics

extension Catalogue {
    /// A screen's main action, held at its bottom (spec §7, §8): a full-width filled button and, when asked for, a
    /// plain one beneath it. It pins itself, so it is always a screen's own child.
    static let bottomActionBar: BlockSpec = BlockSpec(
        id: "bottomActionBar", name: "Bottom Action Bar", symbol: "rectangle.bottomhalf.filled",
        writtenNames: ["bottom action bar", "action bar", "bottom actions", "bottom button bar"],
        modelDescription: "The main action of a long screen, pinned to its bottom: a full-width filled button and, with secondary, a plain one beneath it.",
        exposure: [.screenPrompt, .hostedVoice],
        screenRule: "the main action of a long screen goes in a bottom action bar",
        library: LibraryEntry(section: .blocks, position: 50, variants: [
            LibraryVariant(id: "bottomActionBar", name: "Bottom Action Bar",
                           keywords: ["action", "bottom", "pinned", "sticky", "footer", "checkout", "continue"]),
        ]),
        properties: [
            .toggle(.secondary, default: false, label: "Second button", spokenName: "second button",
                    on: ["secondary", "with secondary", "two buttons", "second button"],
                    off: ["no secondary", "without secondary", "one button", "no second button"]),
        ],
        standsOnTheScreen: true,
        template: { values, tokens in
            let block = Catalogue.bottomActionBar
            var children = [BlockParts.button("Continue")]
            if block.isOn(.secondary, in: values) { children.append(BlockParts.button("Not Now", look: .plain)) }
            var container = BlockParts.container(block, values, layout: BlockParts.column(
                spacing: BlockParts.smallStep(tokens)), children: children)
            container.pin = .bottom
            return container
        }
    )
}
