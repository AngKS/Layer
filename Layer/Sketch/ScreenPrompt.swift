import Foundation

/// What a model is told when it writes a whole screen (`ScreenGenerator`), put together
/// from parts so each can be changed, measured and overridden on its own:
///
/// - **grammar**: how a screen is written down, with the kinds, their looks and the blocks read from the catalogue
///   entries told to the prompt (`Exposure`), each described by its entry with a line it reads back from, so a new
///   kind or block reaches the prompt without anyone editing it;
/// - **rules**: what makes a written screen good: one job, one primary action, real
///   words, colour left to the design, a shape that fits the job, with the rule each told kind and block gives for
///   when it fits (`screenRule`). They follow the anti-"AI look" rules Hallmark uses for web pages, turned into
///   wireframe terms;
/// - **examples**: one or two short screens chosen to suit the description, so the
///   model isn't anchored on a sign-in form whatever it is asked for;
/// - **the board**: what the design's other screens say, so a new one matches their
///   words and voice.
///
/// The on-device model has a small context, so it gets the compact rules, one example and only the kinds and blocks
/// told to it (`Exposure.compactScreenPrompt`); a hosted model gets all of it.
enum ScreenPrompt {
    enum Room: Sendable {
        /// The on-device model: little room.
        case compact
        /// A hosted model: room for everything.
        case full

        /// Whom a catalogue entry is told to when it is in this room's prompt.
        var audience: Exposure { self == .compact ? .compactScreenPrompt : .screenPrompt }
    }

    // MARK: Instructions

    static func instructions(_ room: Room, for description: String) -> String {
        let examples = examples(for: description, count: room == .compact ? 1 : 2)
        let shown = examples.map(\.lines).joined(separator: "\n\n---\n\n")
        let heading = examples.count == 1
            ? "An example of the form. Write your own content; don't copy it:"
            : "Examples of the form, one screen each. Write your own content; don't copy them:"
        // Rules last: a small model follows best what it read most recently.
        return [
            "You design phone app screens for a wireframing tool. Given a description of a screen, write it down.",
            grammar(room),
            "\(heading)\n\n\(shown)",
            rules(room),
        ].joined(separator: "\n\n")
    }

    /// How a screen is written down: the outline `Outline.parse` reads, with the kinds and blocks told to `room`.
    /// Shown with real lines rather than a `kind: words` template, which the on-device model measurably copied word
    /// for word.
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
        return PromptOverrides.text(.screenGrammar, default: parts.compactMap { $0 }.joined(separator: "\n\n"))
    }

    /// How a block is written, before the blocks told to the room.
    private static let blockForm = """
        Blocks are ready-made parts. Write one on a line of its own, its settings in square brackets, and under it, \
        indented two spaces, lines that give its parts their words, in order:
        """

    /// The kinds a screen can be written with in `room`: those told to it (`Room.audience`) that go on screens, in the
    /// catalogue's order, so a kind joins a prompt only when its entry says so.
    static func kinds(_ room: Room) -> [ElementKind] {
        Catalogue.kinds(exposedTo: room.audience).filter { $0.spec.belongsOnScreens && !$0.spec.writtenNames.isEmpty }
    }

    /// The first word each of `room`'s kinds goes by.
    static func kindNames(_ room: Room) -> [String] {
        kinds(room).map { $0.spec.writtenNames[0] }
    }

    /// The blocks told to `room`, in the catalogue's order.
    static func blocks(_ room: Room) -> [BlockSpec] {
        Catalogue.blocks(exposedTo: room.audience)
    }

    // MARK: Looks

    /// What a kind's words are when they name an SF Symbol: a symbol's.
    private static func symbolWords(_ room: Room) -> [String] {
        let named = kinds(room)
            .filter { $0.spec.property($0.spec.wordsKey)?.type == .symbol }
            .map { $0.spec.name.lowercased() }
        guard !named.isEmpty else { return [] }
        return ["- For \(listed(named.map(withArticle))), the words are an SF Symbol name, such as bell or gearshape."]
    }

    /// The look words `room`'s kinds are read with: each property written as words of its own or as a percentage, in
    /// the catalogue's order, all its words, for the one kind that has it (`filled, bordered or plain for a button`) or
    /// for none when several do (`on or off`); then how any text looks.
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
                looks.append(holders.count == 1 ? "\(words) for \(withArticle(kind.spec.name.lowercased()))" : words)
            }
        }
        return (looks + ["bold or semibold", "text grey for quieter words", "a colour name", "left, centre or right"])
            .joined(separator: "; ")
    }

    // MARK: Hints

    /// What a kind its entry describes is, and a line it reads back from (`sampleLine`): `- slider: a number set by
    /// dragging its knob between a minimum and a maximum, such as slider [value 0.5, from 0 to 1]`. Nil for a kind
    /// with no description, whose words and looks the grammar already tells.
    static func hint(_ kind: ElementKind) -> String? {
        let spec = kind.spec
        guard let description = spec.modelDescription else { return nil }
        return hint(name: spec.writtenNames[0], names: spec.writtenNames + [spec.name.lowercased()], description: description,
                    sample: sampleLine(kind))
    }

    /// What a block is, a line that opens it (`sampleLine`), and the kinds of the lines under it that give its parts
    /// their words, in order: `- profile header: what a profile opens with: …; under it: title, body, button, button`.
    static func hint(_ block: BlockSpec) -> String {
        let under = block.template(LayerNode.Content(), .standard).leaves
            .filter { $0.kind.spec.hasWords }
            .compactMap { $0.kind.spec.writtenNames.first }
        var line = hint(name: block.writtenNames[0], names: block.writtenNames, description: block.modelDescription,
                        sample: sampleLine(block))
        if !under.isEmpty { line += "; under it: \(under.joined(separator: ", "))" }
        return line
    }

    /// `- <name>: <what it is>, such as <sample>` (`what(_:names:)`), the sample left out when it is the name alone.
    private static func hint(name: String, names: [String], description: String, sample: String) -> String {
        "- \(name): \(what(description, names: names))" + (sample == name ? "" : ", such as \(sample)")
    }

    /// A model description as a prompt's list tells it after a name: without a closing full stop or an opening that
    /// only names it again by one of `names` (`A slider: `), and starting in lower case.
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

    /// The line a prompt shows `kind` with: its first written name, its words and its look as the outline reads them,
    /// holding its sample (`sample(_:)`). Every pattern a property is written in shows, its value or its default.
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

    /// A node of `kind` as a prompt shows it: its placeholders, the values its entry gives a sample
    /// (`ComponentSpec.sample`), and each list's second word chosen, so that a choice's form shows.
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

    /// The line that opens `block` as a prompt shows it: its first written name and the look words of its values as
    /// placed with none given (`BlockSpec.lookWords(for:)`): `image gallery [3 columns, 6 images]`.
    static func sampleLine(_ block: BlockSpec) -> String {
        let look = block.lookWords(for: LayerNode.Content())
        return block.writtenNames[0] + (look.isEmpty ? "" : " [\(look.joined(separator: ", "))]")
    }

    // MARK: Rules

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

    // MARK: Words

    /// `a, b or c`.
    private static func listed(_ words: [String]) -> String {
        guard let last = words.last else { return "" }
        guard words.count > 1 else { return last }
        return words.dropLast().joined(separator: ", ") + " or " + last
    }

    /// `a button`, `an image`.
    private static func withArticle(_ name: String) -> String {
        ("aeiou".contains(name.prefix(1).lowercased()) ? "an " : "a ") + name
    }

    // MARK: The request

    /// The message sent for a screen: its description and, for a hosted model when the
    /// board has other screens, what they say. The on-device model isn't told the board:
    /// given it, it wrote the other screens out again in place of the one asked for (a
    /// calligraphy webpage came back as the board's trip planner, natively and on the iPad).
    static func request(_ description: String, board: String?, room: Room) -> String {
        guard room == .full, let board = board?.trimmingCharacters(in: .whitespacesAndNewlines), !board.isEmpty else { return description }
        let limit = 2000
        let context = board.count > limit ? String(board.prefix(limit)) + "…" : board
        return """
            \(description)

            The rest of the design, so the new screen's words and voice match it: \(context)
            """
    }

    // MARK: Examples

    struct Example: Sendable, Equatable {
        var name: String
        /// Words in a description that make this example a good fit.
        var keywords: [String]
        var lines: String
    }

    /// The examples that suit `description` best, the best first. A description that
    /// suits none gets the first few of the library, which deliberately don't start with
    /// a sign-in form.
    static func examples(for description: String, count: Int) -> [Example] {
        let lowered = description.lowercased()
        let scored = library.enumerated().map { index, example in
            (example, index, example.keywords.count { lowered.contains($0) })
        }
        return scored
            .sorted { $0.2 != $1.2 ? $0.2 > $1.2 : $0.1 < $1.1 }
            .prefix(count)
            .map(\.0)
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
            // Written with its blocks (spec §10): the profile header's lines give its parts their words, and the
            // gallery is written as the prompts' block hints show it.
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
            // Written as an empty state (spec §10), its lines giving the block's parts their words.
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
    ]
}
