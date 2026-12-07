import CoreGraphics

extension Catalogue {
    static let searchHeader: BlockSpec = BlockSpec(
        id: "searchHeader", name: "Search Header", symbol: "text.magnifyingglass",
        writtenNames: ["search header", "search and filters", "search with filters"],
        modelDescription: "What a screen for browsing or finding things opens with: a search field and, unless without filters, a row of filter chips under it.",
        exposure: [.screenPrompt, .hostedVoice],
        screenRule: "a screen for browsing or finding things opens with a search header",
        library: LibraryEntry(section: .blocks, position: 60, variants: [
            LibraryVariant(id: "searchHeader", name: "Search Header",
                           keywords: ["search", "filters", "chips", "find", "browse", "discover", "explore", "shop"]),
        ]),
        properties: [
            .toggle(.filters, default: true, label: "Filters", spokenName: "filters",
                    on: ["filters", "with filters", "chips", "with chips"],
                    off: ["no filters", "without filters", "no chips", "without chips"]),
        ],
        template: { values, tokens in
            let block = Catalogue.searchHeader
            var children = [BlockParts.leaf(.searchField)]
            if block.isOn(.filters, in: values) { children.append(BlockParts.leaf(.chips)) }
            return BlockParts.container(block, values, layout: BlockParts.column(
                spacing: tokens.spacing(nearest: 12), alignment: .fill), children: children)
        }
    )
}
