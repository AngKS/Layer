import CoreGraphics

extension Catalogue {
    /// A row of figures (spec §7): a grid of 2 to 4 columns, each a bold value over a label in the secondary grey,
    /// centred. How many it holds can be changed after it is placed.
    static let statRow: BlockSpec = BlockSpec(
        id: "statRow", name: "Stat Row", symbol: "chart.bar",
        writtenNames: ["stat row", "stats row", "stats", "statistics", "stat grid"],
        modelDescription: "A row of 2 to 4 figures, each a bold value over a short label.",
        exposure: [.screenPrompt, .hostedVoice],
        screenRule: "figures the description gives, side by side, are a stat row",
        library: LibraryEntry(section: .blocks, position: 30, variants: [
            LibraryVariant(id: "statRow", name: "Stat Row",
                           keywords: ["stats", "statistics", "numbers", "figures", "counts", "metrics", "followers"]),
        ]),
        properties: [
            .count(.count, 2...4, default: 3, label: "Stats", spokenName: "stats",
                   units: ["stats", "stat", "figures", "numbers", "items"], bare: true, reads: .childCount),
        ],
        template: { values, tokens in
            let block = Catalogue.statRow
            let count = block.count(.count, in: values)
            let stats = (0..<count).map { place in
                var value = BlockParts.text(.text, StatRow.values[place % StatRow.values.count], alignment: .center)
                value.style.fontWeight = .bold
                let label = BlockParts.text(.body, StatRow.labels[place % StatRow.labels.count], alignment: .center,
                                            isSecondary: true)
                return BlockParts.group(BlockParts.column(spacing: 0, alignment: .center), children: [value, label])
            }
            return BlockParts.container(block, values, layout: BlockParts.grid(
                columns: count, gap: BlockParts.smallStep(tokens), horizontal: .center), children: stats)
        }
    )
}

/// A stat row's placeholder figures, by place.
private enum StatRow {
    static let values = ["128", "4.2k", "312", "56"]
    static let labels = ["Posts", "Followers", "Following", "Likes"]
}
