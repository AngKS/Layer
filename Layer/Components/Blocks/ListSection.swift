import CoreGraphics

extension Catalogue {
    /// A group of list rows under a short header (spec §7): the header in the secondary grey, then a card holding the
    /// rows, a divider between each two. Its header is set when it is placed; how many rows it holds, 1 to 8, can be
    /// changed after, a row coming or going with the divider before it.
    static let listSection: BlockSpec = BlockSpec(
        id: "listSection", name: "List Section", symbol: "list.bullet.rectangle.portrait",
        writtenNames: ["list section", "settings section", "grouped list", "settings list", "list group"],
        modelDescription: "A group of list rows under a short header: the header, and how many rows (1 to 8), each a symbol, words and a chevron, a divider between each two.",
        exposure: [.screenPrompt, .hostedVoice],
        screenRule: "list rows that belong together go in a list section under a short header",
        library: LibraryEntry(section: .blocks, position: 25, variants: [
            LibraryVariant(id: "listSection", name: "List Section",
                           keywords: ["list", "settings", "rows", "section", "grouped", "table", "menu", "preferences"]),
        ]),
        properties: [
            BlockProperty(spec: PropertySpec(key: .header, type: .text, defaultValue: .text("Settings"), placeholder: nil,
                                             label: "Header", spokenName: "header", outline: .named("header"))),
            .count(.count, 1...8, default: 3, label: "Rows", spokenName: "rows", units: ["rows", "row", "items", "item"],
                   bare: true, reads: .childCount),
        ],
        repeats: BlockRepeats(holder: .card, item: .listRow),
        template: { values, tokens in
            let block = Catalogue.listSection
            let header = BlockParts.text(.text, block.words(.header, in: values), alignment: .leading, isSecondary: true)
            var rows: [LayerNode] = []
            for place in 0..<block.count(.count, in: values) {
                if place > 0 { rows.append(BlockParts.leaf(.divider)) }
                var row = BlockParts.leaf(.listRow, ListSection.words[place % ListSection.words.count])
                row.content.symbol = ListSection.symbols[place % ListSection.symbols.count]
                rows.append(row)
            }
            let inset = tokens.card.padding
            let card = BlockParts.card(BlockParts.column(spacing: 0, alignment: .fill),
                                       padding: LayerNode.Padding(top: 0, leading: inset, bottom: 0, trailing: inset),
                                       children: rows)
            return BlockParts.container(block, values, layout: BlockParts.column(spacing: BlockParts.smallStep(tokens),
                                                                                 alignment: .fill),
                                        children: [header, card])
        }
    )
}

/// A list section's placeholder rows, by place: their words and symbols.
private enum ListSection {
    static let words = ["Notifications", "Privacy", "Sounds", "Display", "Storage", "Battery", "General", "About"]
    static let symbols = ["bell", "hand.raised", "speaker.wave.2", "textformat.size", "internaldrive", "battery.100",
                          "gearshape", "info.circle"]
}
