import Foundation

enum ScreenPrompt {
    enum Room: Sendable {
        case compact
        case full

        var audience: Exposure { self == .compact ? .compactScreenPrompt : .screenPrompt }
    }

    static func instructions(_ room: Room, for description: String) -> String {
        let examples = examples(for: description, count: room == .compact ? 1 : 2, room: room)
        let shown = examples.map(\.lines).joined(separator: "\n\n---\n\n")
        let heading = examples.count == 1
            ? "An example of the form. Write your own content; don't copy it:"
            : "Examples of the form, one screen each. Write your own content; don't copy them:"
        return [
            "You design phone app screens for a wireframing tool. Given a description of a screen, write it down.",
            grammar(room),
            "\(heading)\n\n\(shown)",
            rules(room),
        ].joined(separator: "\n\n")
    }

    static func grammar(_ room: Room) -> String {
        let kindLines: [String] = [
            "Kinds: \(kindNames(room).joined(separator: ", ")). Use only the kinds the screen needs.",
            """
            - "row:", "card:" or "grid 2:" on a line of its own holds the lines indented two spaces \
            under it. A row puts them side by side, a card groups them on a panel, and a grid sets \
            them in that many columns, such as:
            card:
              text: Arrives Thursday [semibold]
              body: Free delivery to your door.
            """,
            "- A short row can stay on one line, its elements separated by \"|\", such as row: text: Wi-Fi | toggle [on]",
        ] + scrollingRowWords(room) + [
            "- A blank line starts a new section.",
        ] + symbolWords(room) + [
            "- Most lines need no look. Looks: \(looks(room)).",
        ] + kinds(room).compactMap { hint($0) }
        let toldBlocks = blocks(room)
        let parts: [String?] = [
            """
            Write one line per element, from top to bottom. A line is the element's kind, a colon \
            and its words, then its look in square brackets only when it needs one, such as:
            text field: Card number
            button: Skip [plain]
            """,
            kindLines.joined(separator: "\n"),
            toldBlocks.isEmpty ? nil : ([Self.blockForm] + toldBlocks.map { hint($0) }).joined(separator: "\n"),
            "Write only the lines: no introduction, no explanation, no markdown.",
        ]
        return PromptOverrides.text(.screenGrammar, default: parts.compactMap(\.self).joined(separator: "\n\n"))
    }

    private static let blockForm = """
        Blocks are ready-made parts. Write one on a line of its own, its settings in square brackets, and under it, \
        indented two spaces, lines that give its parts their words, in order:
        """

    static func kinds(_ room: Room) -> [ElementKind] {
        Catalogue.kinds(exposedTo: room.audience).filter { $0.spec.belongsOnScreens && !$0.spec.writtenNames.isEmpty }
    }

    static func kindNames(_ room: Room) -> [String] {
        kinds(room).map { $0.spec.writtenNames[0] }
    }

    static func blocks(_ room: Room) -> [BlockSpec] {
        Catalogue.blocks(exposedTo: room.audience)
    }

    private static func scrollingRowWords(_ room: Room) -> [String] {
        guard room == .full else { return [] }
        return ["""
            - "\(Outline.scrollingRow)" holds lines side by side like a row, but runs past the screen's edge and \
            scrolls sideways, such as a row of avatars or images.
            """]
    }

    private static func symbolWords(_ room: Room) -> [String] {
        let named = kinds(room)
            .filter { $0.spec.property($0.spec.wordsKey)?.type == .symbol }
            .map { $0.spec.name.lowercased() }
        guard !named.isEmpty else { return [] }
        return ["- For \(listed(named.map(withArticle))), the words are an SF Symbol name, such as bell or gearshape."]
    }

    static func looks(_ room: Room) -> String {
        let told = kinds(room)
        var seen: Set<PropertyKey> = []
        var looks: [String] = []
        for kind in told {
            for property in kind.spec.properties where !seen.contains(property.key) {
                let words: String
                switch property.outline {
                case .lookWords(let values): words = listed(values.compactMap(\.words.first))
                case .percent: words = "40%"
                default: continue
                }
                seen.insert(property.key)
                let holders = told.filter { $0.spec.property(property.key)?.outline == property.outline }
                let named = holders.map { withArticle($0.spec.name.lowercased()) }.joined(separator: " or ")
                looks.append(holders.count <= 2 ? "\(words) for \(named)" : words)
            }
        }
        return (looks + ["bold or semibold", "text grey for quieter words", "a colour name", "left, centre or right"])
            .joined(separator: "; ")
    }

    static func hint(_ kind: ElementKind) -> String? {
        let spec = kind.spec
        guard let description = spec.modelDescription else { return nil }
        return hint(name: spec.writtenNames[0], names: spec.writtenNames + [spec.name.lowercased()], description: description,
                    sample: sampleLine(kind))
    }

    static func hint(_ block: BlockSpec) -> String {
        let under = block.template(LayerNode.Content(), .standard).leaves
            .filter(\.kind.spec.hasWords)
            .compactMap(\.kind.spec.writtenNames.first)
        var line = hint(name: block.writtenNames[0], names: block.writtenNames, description: block.modelDescription,
                        sample: sampleLine(block))
        if !under.isEmpty { line += "; under it: \(under.joined(separator: ", "))" }
        return line
    }

    private static func hint(name: String, names: [String], description: String, sample: String) -> String {
        "- \(name): \(what(description, names: names))" + (sample == name ? "" : ", such as \(sample)")
    }

    static func what(_ description: String, names: [String]) -> String {
        var what = description.trimmingCharacters(in: .whitespaces)
        if what.hasSuffix(".") { what.removeLast() }
        if let colon = what.range(of: ": ") {
            let opening = what[..<colon.lowerBound].lowercased()
            let rest = String(opening.drop { $0 != " " }.dropFirst())
            if opening.hasPrefix("a ") || opening.hasPrefix("an "), names.contains(rest) {
                what = String(what[colon.upperBound...])
            }
        }
        return what.prefix(1).lowercased() + what.dropFirst()
    }

    static func sampleLine(_ kind: ElementKind) -> String {
        let node = sample(kind)
        var line = kind.spec.writtenNames[0]
        let words = node.writtenWords
        if !words.isEmpty { line += ": \(words)" }
        let keys = Set(kind.spec.properties.map(\.key))
        var look = LookWords.patternWords(for: node, keys: keys)
        for word in LookWords.words(for: node) where !look.contains(word) { look.append(word) }
        if !look.isEmpty { line += " [\(look.joined(separator: ", "))]" }
        return line
    }

    static func sample(_ kind: ElementKind) -> LayerNode {
        let spec = kind.spec
        var node = LayerNode(kind: kind)
        for property in spec.properties {
            if let placeholder = property.placeholder { node.content[property.key] = placeholder }
        }
        for (key, value) in spec.sample.sorted(by: { $0.key < $1.key }) { node.set(key, to: value) }
        for property in spec.properties {
            if case .index = property.type { node.set(property.key, to: .number(1)) }
        }
        return node
    }

    static func sampleLine(_ block: BlockSpec) -> String {
        let look = block.lookWords(for: LayerNode.Content())
        return block.writtenNames[0] + (look.isEmpty ? "" : " [\(look.joined(separator: ", "))]")
    }

    static func rules(_ room: Room) -> String {
        let kindRules = kinds(room).compactMap(\.spec.screenRule)
        let blockRules = blocks(room).compactMap(\.screenRule)
        switch room {
        case .full:
            let shape = ["settings are rows of text and a toggle", "an article or a product starts with an image",
                         "a form is its fields, then its action"] + kindRules
            let useBlocks = blockRules.isEmpty ? [] : ["- Use a block where one fits: \(blockRules.joined(separator: "; "))."]
            return PromptOverrides.text(.screenRules, default: ([
                "What makes a screen good:",
                "- Give it one job and build it around that. The title names the job in plain words.",
                "- Shape it for the job instead of a title, a paragraph and a button every time: "
                    + "\(shape.joined(separator: "; ")).",
            ] + useBlocks + [
                """
                - One primary action, written as the only filled button, usually last. Every other \
                button is bordered or plain. Of two side by side, the less important one is plain.
                - Write real copy for this product. Fields name what goes in them ("Card number"). \
                Buttons are verbs that say what happens ("Save address", not "Submit" or "OK"). \
                Never lorem ipsum, "Placeholder", "Button" or "Click here".
                - Sample content such as a name, a date or a price is fine. Invented claims are not: \
                no "10× faster", no "trusted by thousands", no ratings or counts the description didn't give.
                - Leave colour to the design: write a colour only when the description asks for one, \
                and red only for something destructive such as Delete account.
                - Make hierarchy with size and weight, not colour: one title, body for whatever \
                explains, text grey for small print.
                - Group with blank lines or in a card: a form's fields together, a list's rows together. \
                Two to four sections.
                - Use 5 to 14 elements. Fewer, better elements beat a crowded screen.
                """,
            ]).joined(separator: "\n"))
        case .compact:
            let shape = ["settings are rows of text and a toggle", "an article starts with an image",
                         "a form is fields then one button"] + kindRules + blockRules
            return PromptOverrides.text(.screenRulesCompact, default: """
                Rules:
                - Write words for this exact product, not the example's.
                - Shape the screen for its job: \(shape.joined(separator: ", ")). \
                Details that belong together, such as a summary or a set of figures, go in a card: or a grid 2:.
                - The main action is one button with no look, so it is filled. Other buttons are [bordered] or [plain].
                - Real, specific words such as "Card number" or "Save address". Never "Placeholder", \
                "Submit" or lorem ipsum. No invented claims or ratings.
                - No colour words, not even blue, red or grey, unless the description names a colour. \
                For quieter words use text grey, which isn't one.
                - Use 6 to 12 elements.
                """)
        }
    }

    private static func listed(_ words: [String]) -> String {
        guard let last = words.last else { return "" }
        guard words.count > 1 else { return last }
        return words.dropLast().joined(separator: ", ") + " or " + last
    }

    private static func withArticle(_ name: String) -> String {
        ("aeiou".contains(name.prefix(1).lowercased()) ? "an " : "a ") + name
    }

    static func request(_ description: String, board: String?, room: Room) -> String {
        guard room == .full, let board = board?.trimmingCharacters(in: .whitespacesAndNewlines), !board.isEmpty else { return description }
        let limit = 2000
        let context = board.count > limit ? String(board.prefix(limit)) + "…" : board
        return """
            \(description)

            The rest of the design, so the new screen's words and voice match it: \(context)
            """
    }

    struct Example: Sendable, Equatable {
        var name: String
        var keywords: [String]
        var lines: String
    }

    static func examples(for description: String, count: Int, room: Room = .full) -> [Example] {
        let lowered = description.lowercased()
        let scored = library.enumerated().filter { tells($0.element, room) }.map { index, example in
            (example, index, example.keywords.count { lowered.contains($0) })
        }
        return scored
            .sorted { $0.2 != $1.2 ? $0.2 > $1.2 : $0.1 < $1.1 }
            .prefix(count)
            .map(\.0)
    }

    static func tells(_ example: Example, _ room: Room) -> Bool {
        let told = Set(kinds(room)), toldBlocks = Set(blocks(room).map(\.id))
        func isTold(_ node: LayerNode) -> Bool {
            if let block = node.block { return toldBlocks.contains(block.id) }
            guard node.isContainer else { return told.contains(node.kind) }
            return (room == .full || !node.scrolls) && node.children.allSatisfy(isTold)
        }
        return isTold(Outline.parse(example.lines, isComplete: true))
    }

    static let library: [Example] = [
        Example(
            name: "settings",
            keywords: ["setting", "preference", "notification", "privacy", "option", "toggle", "switch"],
            lines: """
                title: Notifications

                row: text: Push notifications | toggle [on]
                row: text: Daily summary | toggle [off]
                row: text: Mentions only | toggle [on]
                divider
                row: text: Quiet hours | text: 22:00 – 07:00 [right, text grey]

                button: Turn off all notifications [plain]
                """
        ),
        Example(
            name: "product",
            keywords: ["product", "detail", "item", "article", "recipe", "post", "story", "listing", "shop", "store"],
            lines: """
                image
                title: Cast-iron skillet, 26 cm
                body: Pre-seasoned and oven-safe. Ships in two days.

                card:
                  row: text: Size | text: 26 cm [right]
                  row: text: Colour | text: Black [right]

                button: Add to bag
                button: Save for later [plain]
                """
        ),
        Example(
            name: "profile",
            keywords: ["profile", "user", "bio", "follower", "member", "person", "contact"],
            lines: """
                profile header:
                  title: Maya Okafor
                  body: Ceramicist in Lisbon. Small-batch tableware.
                  button: Follow
                  button: Message [bordered]

                text: Recent work [semibold]
                image gallery [3 columns, 6 images]
                """
        ),
        Example(
            name: "form",
            keywords: ["form", "checkout", "payment", "address", "order", "booking", "book", "delivery", "shipping", "edit"],
            lines: """
                title: Delivery address

                text field: Full name
                text field: Street and number
                row:
                  text field: Postcode
                  text field: City
                text field: Phone, for the courier

                row: text: Same address for billing | toggle [on]

                button: Continue to payment
                """
        ),
        Example(
            name: "empty",
            keywords: ["empty", "no ", "nothing", "onboarding", "welcome", "intro", "get started", "permission", "success", "done"],
            lines: """
                empty state:
                  symbol: tray
                  title: No orders yet
                  body: When you buy something, it shows up here with its tracking.
                  button: Browse the shop
                """
        ),
        Example(
            name: "sign in",
            keywords: ["sign in", "sign-in", "log in", "login", "sign up", "sign-up", "register", "password", "account"],
            lines: """
                title: Sign in to Fieldnote
                body: Pick up your notes where you left them.

                text field: Email
                text field: Password
                button: Sign in
                row: button: Forgot password? [plain] | button: Create account [plain]
                """
        ),
        Example(
            name: "browse",
            keywords: ["browse", "discover", "explore", "feed", "shop", "catalog", "search", "trending", "find"],
            lines: """
                title: Recipes

                search header:
                  search field: Search recipes
                  chips: All / Quick / Vegetarian / Baking

                carousel [3 cards]:
                  text: This week's picks
                  text: Miso aubergine
                  body: 25 minutes
                  text: Lemon orzo
                  body: One pot, 20 minutes
                  text: Plum galette
                  body: For the weekend
                """
        ),
    ]
}
