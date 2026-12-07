import CoreGraphics

extension Catalogue {
    static let carousel: BlockSpec = BlockSpec(
        id: "carousel", name: "Carousel", symbol: "rectangle.split.3x1",
        writtenNames: ["carousel", "card carousel", "scrolling cards", "horizontal cards"],
        modelDescription: "A header over a row of cards that runs past the screen's edge and scrolls sideways: the header, how many cards (2 to 8), each an image, a title and a caption, and the images' aspect.",
        exposure: [.screenPrompt, .hostedVoice],
        screenRule: "things to browse sideways, such as featured picks, go in a carousel",
        library: LibraryEntry(section: .blocks, position: 70, variants: [
            LibraryVariant(id: "carousel", name: "Carousel",
                           keywords: ["carousel", "cards", "scroll", "horizontal", "featured", "browse", "feed", "shelf"]),
        ]),
        properties: [
            .header(default: "Featured"),
            .count(.count, 2...8, default: 4, label: "Cards", spokenName: "cards", units: ["cards", "card", "items", "item"],
                   bare: true, reads: .childCount),
            BlockProperty(spec: { var aspect = PropertySpec.aspect; aspect.defaultValue = .text("4:3"); return aspect }()),
        ],
        repeats: BlockRepeats(holder: .group, item: .card),
        template: { values, tokens in
            let block = Catalogue.carousel
            var header = BlockParts.text(.text, block.words(.header, in: values), alignment: .leading)
            header.style.fontWeight = .semibold
            let aspect = block.value(.aspect, in: values)
            let cards = (0..<block.count(.count, in: values)).map { place in
                let sample = Carousel.samples[place % Carousel.samples.count]
                var image = BlockParts.leaf(.image)
                image.set(.aspect, to: aspect)
                image.style.cornerRadius = tokens.cornerRadii.small
                var title = BlockParts.text(.text, sample.title, alignment: .leading)
                title.style.fontWeight = .semibold
                let caption = BlockParts.text(.body, sample.caption, alignment: .leading, isSecondary: true)
                var card = BlockParts.card(BlockParts.column(spacing: BlockParts.smallStep(tokens)),
                                           padding: LayerNode.Padding(all: tokens.spacing(nearest: 12)),
                                           children: [image, title, caption])
                card.width = LayerNode.Sizing(.fixed)
                card.frame.size.width = Carousel.cardWidth
                return card
            }
            let row = BlockParts.group(.stack(LayerNode.Stack(axis: .horizontal, spacing: tokens.spacing(nearest: 12),
                                                              alignment: .start, scrolls: true)), children: cards)
            return BlockParts.container(block, values, layout: BlockParts.column(spacing: tokens.spacing(nearest: 12),
                                                                                 alignment: .fill),
                                        children: [header, row])
        }
    )
}

private enum Carousel {
    static let cardWidth: CGFloat = 220

    static let samples: [(title: String, caption: String)] = [
        ("Mountain cabins", "Quiet stays up high"), ("City breaks", "Three days, one bag"),
        ("Coastal walks", "Paths along the sea"), ("Food markets", "Where the locals eat"),
        ("Lake houses", "Swim before breakfast"), ("Old towns", "Cobbles and courtyards"),
        ("Night trains", "Sleep your way there"), ("Island hops", "Ferries and beaches"),
    ]
}
