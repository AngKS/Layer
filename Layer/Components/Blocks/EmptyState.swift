import CoreGraphics

extension Catalogue {
    /// What a screen with nothing to show says (spec §7): a centred column of a 56 pt symbol in the secondary grey, a
    /// title, a body and, unless it is asked for without, a button. It takes the room left on its screen, its contents
    /// in the middle of it, so it is always a screen's own child.
    static let emptyState: BlockSpec = BlockSpec(
        id: "emptyState", name: "Empty State", symbol: "tray",
        writtenNames: ["empty state", "empty view", "empty message", "nothing here"],
        modelDescription: "What a screen with nothing to show says, in the middle of the room left: a symbol, a title, a line of body and, unless without action, a button.",
        exposure: [.screenPrompt, .compactScreenPrompt, .hostedVoice],
        screenRule: "an empty screen is an empty state",
        library: LibraryEntry(section: .blocks, position: 40, variants: [
            LibraryVariant(id: "emptyState", name: "Empty State",
                           keywords: ["empty", "nothing", "no results", "placeholder", "blank", "zero"]),
        ]),
        properties: [
            BlockProperty(spec: PropertySpec(key: .symbol, type: .symbol, defaultValue: .text("tray"), placeholder: nil,
                                             label: "Symbol", spokenName: "symbol", outline: .words)),
            .toggle(.action, default: true, label: "Button", spokenName: "button",
                    on: ["action", "with action", "button", "with button"],
                    off: ["no action", "without action", "no button", "without button"]),
        ],
        standsOnTheScreen: true,
        template: { values, tokens in
            let block = Catalogue.emptyState
            var symbol = BlockParts.sized(BlockParts.leaf(.symbol, block.words(.symbol, in: values)), 56)
            symbol.style.tint = BlockParts.secondary
            var children = [
                symbol,
                BlockParts.text(.title, "Nothing here yet", alignment: .center),
                BlockParts.text(.body, "When there's something to show, it'll be here.", alignment: .center,
                                isSecondary: true),
            ]
            if block.isOn(.action, in: values) {
                var button = BlockParts.button("Get Started")
                button.width = LayerNode.Sizing(.fit)
                children.append(button)
            }
            var container = BlockParts.container(block, values, layout: BlockParts.column(
                spacing: tokens.spacing(nearest: 12), alignment: .center, justify: .center), children: children)
            container.height = LayerNode.Sizing(.fill(weight: 1))
            return container
        }
    )
}
