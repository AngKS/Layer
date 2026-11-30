import CoreGraphics

extension Catalogue {
    /// What a profile opens with (spec §7): a centred column of an 88 pt avatar, the name as a title, a short bio in the
    /// secondary grey, and, unless it is asked for without them, a row of a filled and a bordered button.
    static let profileHeader: BlockSpec = BlockSpec(
        id: "profileHeader", name: "Profile Header", symbol: "person.crop.circle",
        writtenNames: ["profile header", "profile summary", "profile intro"],
        modelDescription: "What a profile opens with: a centred avatar, the name, a short bio and, unless without actions, a Follow and a Message button.",
        exposure: [.screenPrompt, .compactScreenPrompt, .hostedVoice],
        screenRule: "a profile starts with a profile header",
        library: LibraryEntry(section: .blocks, position: 20, variants: [
            LibraryVariant(id: "profileHeader", name: "Profile Header",
                           keywords: ["profile", "avatar", "user", "person", "bio", "account", "header"]),
        ]),
        properties: [
            .toggle(.actions, default: true, label: "Buttons", spokenName: "buttons",
                    on: ["actions", "with actions", "buttons", "with buttons"],
                    off: ["no actions", "without actions", "no buttons", "without buttons"]),
        ],
        template: { values, tokens in
            let block = Catalogue.profileHeader
            var children = [
                BlockParts.sized(BlockParts.leaf(.avatar), 88),
                BlockParts.text(.title, "Alex Morgan", alignment: .center),
                BlockParts.text(.body, "Designer and photographer, sharing work in progress.", alignment: .center,
                                isSecondary: true),
            ]
            if block.isOn(.actions, in: values) {
                children.append(BlockParts.group(BlockParts.row(spacing: tokens.spacing(nearest: 12)), children: [
                    BlockParts.button("Follow"),
                    BlockParts.button("Message", look: .bordered),
                ]))
            }
            return BlockParts.container(block, values, layout: BlockParts.column(
                spacing: tokens.spacing(nearest: 12), alignment: .center), children: children)
        }
    )
}
