import CoreGraphics

extension Catalogue {
    static let hero: BlockSpec = BlockSpec(
        id: "hero", name: "Hero", symbol: "photo.artframe",
        writtenNames: ["hero section", "hero header", "image with title", "cover image"],
        modelDescription: "A full-width 4:3 image with a title and, unless without caption, a line of caption over its bottom-leading corner in white.",
        exposure: [.screenPrompt, .hostedVoice],
        screenRule: "a screen led by one picture, such as a story or a place, opens with a hero section",
        library: LibraryEntry(section: .blocks, position: 80, variants: [
            LibraryVariant(id: "hero", name: "Hero",
                           keywords: ["hero", "banner", "cover", "header", "image", "headline", "featured"]),
        ]),
        properties: [
            .toggle(.caption, default: true, label: "Caption", spokenName: "caption",
                    on: ["caption", "with caption"], off: ["no caption", "without caption"]),
        ],
        template: { values, tokens in
            let block = Catalogue.hero
            var image = BlockParts.leaf(.image)
            image.set(.aspect, to: .text("4:3"))
            image.style.cornerRadius = tokens.cornerRadii.large
            image.style.opacity = Hero.imageOpacity
            var words = [Hero.white(BlockParts.text(.title, "Autumn in Kyoto", alignment: .leading))]
            if block.isOn(.caption, in: values) {
                words.append(Hero.white(BlockParts.text(.body, "Temples, tea houses and the turning maples.",
                                                        alignment: .leading)))
            }
            var over = BlockParts.group(BlockParts.column(spacing: tokens.spacing(nearest: 8)), children: words)
            over.padding = LayerNode.Padding(all: tokens.spacing(nearest: 16))
            var hero = BlockParts.container(block, values, layout: .overlay(LayerNode.Alignment(horizontal: .start,
                                                                                                vertical: .end)),
                                            children: [image, over])
            hero.kind = .card
            hero.style.tint = Hero.shade
            hero.style.cornerRadius = tokens.cornerRadii.large
            return hero
        }
    )
}

private enum Hero {
    static let shade = RGBColor(hex: 0x000000)
    static let imageOpacity = 0.6

    static func white(_ node: LayerNode) -> LayerNode {
        var node = node
        node.style.textColor = RGBColor(hex: 0xFFFFFF)
        return node
    }
}
