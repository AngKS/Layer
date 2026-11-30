import CoreGraphics

extension Catalogue {
    /// A grid of square images filling the width, its gaps the small rhythm step (spec §7). Its columns and how many
    /// images it holds can be changed after it is placed.
    static let imageGallery: BlockSpec = BlockSpec(
        id: "imageGallery", name: "Image Gallery", symbol: "square.grid.3x3",
        writtenNames: ["image gallery", "gallery", "photo gallery", "photo grid", "image grid", "grid gallery"],
        modelDescription: "A grid of square images filling the width: its columns (2 to 4) and how many images (1 to 24).",
        exposure: [.screenPrompt, .compactScreenPrompt, .hostedVoice, .onDeviceVoice],
        screenRule: "a gallery is an image gallery",
        library: LibraryEntry(section: .blocks, position: 10, variants: [
            LibraryVariant(id: "imageGallery", name: "Image Gallery",
                           keywords: ["gallery", "photos", "pictures", "images", "grid", "portfolio"]),
        ]),
        properties: [
            .count(.columns, 2...4, default: 3, label: "Columns", spokenName: "columns",
                   units: ["columns", "column", "cols", "across", "wide"], reads: .gridColumns),
            .count(.count, 1...24, default: 6, label: "Images", spokenName: "images",
                   units: ["images", "image", "photos", "photo", "pictures", "picture", "items"], bare: true,
                   reads: .childCount),
            BlockProperty(spec: { var aspect = PropertySpec.aspect; aspect.defaultValue = .text("square"); return aspect }()),
        ],
        template: { values, tokens in
            let block = Catalogue.imageGallery
            let aspect = block.value(.aspect, in: values)
            let images = (0..<block.count(.count, in: values)).map { _ in
                var image = BlockParts.leaf(.image)
                image.set(.aspect, to: aspect)
                image.style.cornerRadius = tokens.cornerRadii.small
                return image
            }
            return BlockParts.container(block, values, layout: BlockParts.grid(
                columns: block.count(.columns, in: values), gap: BlockParts.smallStep(tokens)), children: images)
        }
    )
}
