import CoreGraphics

extension Catalogue {
    static let featureList: BlockSpec = BlockSpec(
        id: "featureList", name: "Feature List", symbol: "list.star",
        writtenNames: ["feature list", "features", "feature rows", "benefits"],
        modelDescription: "A column of 2 to 6 features, each a tinted symbol beside a short semibold line over a line of body.",
        exposure: [.screenPrompt, .hostedVoice],
        screenRule: "what a product or a plan offers, point by point, is a feature list",
        library: LibraryEntry(section: .blocks, position: 90, variants: [
            LibraryVariant(id: "featureList", name: "Feature List",
                           keywords: ["features", "benefits", "list", "onboarding", "welcome", "whats new", "perks"]),
        ]),
        properties: [
            .count(.count, 2...6, default: 3, label: "Features", spokenName: "features",
                   units: ["features", "feature", "rows", "row", "items", "item"], bare: true, reads: .childCount),
        ],
        template: { values, tokens in
            let block = Catalogue.featureList
            let rows = (0..<block.count(.count, in: values)).map { place in
                let sample = FeatureList.samples[place % FeatureList.samples.count]
                var symbol = BlockParts.sized(BlockParts.leaf(.symbol, sample.symbol), FeatureList.symbolSide)
                symbol.style.tint = Theme.accent
                var title = BlockParts.text(.text, sample.title, alignment: .leading)
                title.style.fontWeight = .semibold
                let body = BlockParts.text(.body, sample.body, alignment: .leading, isSecondary: true)
                let words = BlockParts.group(BlockParts.column(spacing: 2), children: [title, body])
                return BlockParts.group(BlockParts.row(spacing: tokens.spacing(nearest: 16)), children: [symbol, words])
            }
            return BlockParts.container(block, values, layout: BlockParts.column(spacing: tokens.spacing(nearest: 16),
                                                                                 alignment: .fill),
                                        children: rows)
        }
    )
}

private enum FeatureList {
    static let symbolSide: CGFloat = 28

    static let samples: [(symbol: String, title: String, body: String)] = [
        ("bolt", "Quick to start", "Set up in a minute, no account needed."),
        ("lock", "Private by design", "Your notes stay on your devices."),
        ("icloud", "Works offline", "Keep going without a connection."),
        ("person.2", "Share with anyone", "Invite people to read or edit."),
        ("bell", "Gentle reminders", "A nudge at the time you choose."),
        ("paintbrush", "Make it yours", "Pick a theme and a font."),
    ]
}
