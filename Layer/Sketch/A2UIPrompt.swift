import Foundation

enum A2UIPrompt {
    static let surfaceID = "screen"

    static let temperature = 0.5

    static func instructions(for description: String) -> String {
        let shown = examples(for: description).map(\.lines).joined(separator: "\n\n---\n\n")
        return [
            "You design phone app screens for a wireframing tool. Given a description of a screen, write it down in A2UI.",
            form,
            "Examples of the form, one screen each. Write your own content; don't copy them:\n\n\(shown)",
            rules,
        ].joined(separator: "\n\n")
    }

    static var form: String {
        """
        Write A2UI 1.0 messages, one JSON object per line and nothing else: no introduction, no explanation, no markdown.

        The first line creates the screen's surface:
        \(createSurface)

        Each line after it is an updateComponents message holding one component, the next part of the screen, from \
        top to bottom:
        \(message(#"{"id":"…","component":"…",…}"#))
        The first holds the root: a Column with the id root, whose children are the ids of the screen's sections, in \
        order. Then each section the root names, each followed by what it holds, a line for each component. Every id \
        a component names has a line of its own. A line closes its own component and the message, nothing more: it \
        never adds ]} to close the Column or Row it is in, even for the last thing that Column or Row holds.

        Every component has an id and a component. An id says what its component is, in words joined by underscores, \
        such as total_label or pace_value, and no two components share one. Use only these:
        - Column: children, a list of ids, from top to bottom.
        - Row: children, side by side. align center lines them up; justify spaceBetween puts them at both ends.
        - List: children, side by side, and direction horizontal: a row that runs past the screen's edge and scrolls \
        sideways, such as a row of avatars or images.
        - Card: child, the id of one component, usually a Column.
        - LayerGrid: children, filled row by row, and columns, a whole number from 1 to 12, which is required.
        - Text: text. "# " or "## " before the words makes the screen's heading; variant caption is for small print.
        - Image: url "" and a description of what it shows; variant avatar for a person.
        - LayerSymbol: name, an SF Symbol name, such as bell, gearshape or chevron.right. Every icon is one.
        - Button: child, the id of a Text with its words; variant primary, default or borderless; and action.
        - TextField: label, saying what goes in it, and value ""; variant obscured for a password, longText for a few \
        lines of writing.
        - CheckBox, LayerToggle and LayerRadio: label, always, even beside a Text that says the same, and value true \
        or false.
        - ChoicePicker: label, options, each {"label":"…","value":"…"}, value, a list of the chosen options' values, \
        and variant mutuallyExclusive for one choice or multipleSelection for several: radio buttons or checkboxes. \
        displayStyle chips with variant mutuallyExclusive makes a row of filter chips.
        - LayerProgress: value, from 0 to 1.
        \(catalogueComponents.map { $0 + "\n" }.joined())- Divider.

        Blocks are ready-made sections, each one component whose settings are optional. Each also takes children: \
        optional, components that replace its sample content in order; any it has no place for follow it. Where a \
        block has a count, set count to the number of items its children give.
        \(blockComponents.joined(separator: "\n"))

        Every value is a literal, written out: no @path, no @call. A button's action is {"event":{"name":"<verb>"}}.
        """
    }

    static var catalogueComponents: [String] {
        let named: Set<String> = ["Column", "Row", "Card", "LayerGrid", "Text", "Image", "LayerSymbol", "Button",
                                  "TextField", "CheckBox", "LayerToggle", "LayerRadio", "ChoicePicker", "LayerProgress",
                                  "Divider"]
        var seen: Set<String> = []
        return Catalogue.kinds(exposedTo: .screenPrompt).compactMap { kind in
            let spec = kind.spec
            if let flat = spec.a2ui?.flatComponent, let description = spec.modelDescription, seen.insert(flat).inserted {
                let what = ScreenPrompt.what(description, names: spec.writtenNames + [spec.name.lowercased()])
                return "- \(flat): \(spec.properties.map(setting).joined(separator: "; ")): \(what)."
            }
            guard let mapping = spec.a2ui, mapping.readsForeign, let description = spec.modelDescription,
                  !named.contains(mapping.component), seen.insert(mapping.component).inserted else { return nil }
            var fields: [String] = []
            for field in mapping.fields where !fields.contains(field.name) {
                switch (field.source, field.form) {
                case (.fixed(let value), _): fields.append("\(field.name) \(Self.literal(value))")
                case (_, .flag): fields.append("\(field.name) true or false")
                case (_, .steps): fields.append("\(field.name), how many equal steps from min to max")
                case (_, .items): fields.append(#"\#(field.name), each {"title":"…","symbol":"…"}"#)
                case (_, .integer): fields.append("\(field.name), the chosen one counted from 0")
                default: fields.append(field.name)
                }
            }
            let listed = fields.count > 1 ? fields.dropLast().joined(separator: ", ") + " and " + fields[fields.count - 1]
                : fields.joined()
            let what = ScreenPrompt.what(description, names: spec.writtenNames + [spec.name.lowercased()])
            return "- \(mapping.component): \(listed): \(what)."
        }
    }

    static var blockComponents: [String] {
        LayerCatalog.blocks.map { block in
            let names = block.template(LayerNode.Content(), .standard).leaves.filter(\.kind.spec.hasWords)
                .compactMap { $0.kind.spec.a2ui.map(written) }
            var runs: [(name: String, count: Int)] = []
            for name in names {
                if runs.last?.name == name { runs[runs.count - 1].count += 1 } else { runs.append((name, 1)) }
            }
            let holds = runs.isEmpty ? [] : ["holds " + runs.map { $0.count > 1 ? "\($0.name) ×\($0.count)" : $0.name }
                .joined(separator: ", ")]
            let said = (block.propertySpecs.map(setting) + holds).joined(separator: "; ")
            return "- \(block.a2uiComponent): \(said): \(ScreenPrompt.what(block.modelDescription, names: block.writtenNames))."
        }
    }

    private static func written(_ mapping: A2UIMapping) -> String {
        if let flat = mapping.flatComponent { return flat }
        let marks = mapping.marks.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }
        return marks.isEmpty ? mapping.component : mapping.component + " with " + marks.joined(separator: " and ")
    }

    private static func setting(_ property: PropertySpec) -> String {
        let name = property.key.rawValue
        switch property.type {
        case .bool:
            return "\(name), true or false"
        case .choice(let values):
            return "\(name), " + (values.count > 1 ? values.dropLast().joined(separator: ", ") + " or " + values[values.count - 1]
                : values.joined())
        case .number(let range, _):
            return "\(name), \(NumberWords.words(range.lowerBound)) to \(NumberWords.words(range.upperBound))"
        case .symbol:
            return "\(name), an SF Symbol name"
        default:
            return "\(name), words"
        }
    }

    private static var blockRules: [String] {
        LayerCatalog.blocks.compactMap { block in
            block.screenRule.map { rule in
                let name = block.writtenNames[0]
                return rule.replacing("an " + name, with: "a " + block.a2uiComponent)
                    .replacing("a " + name, with: "a " + block.a2uiComponent)
                    .replacing(name, with: block.a2uiComponent)
            }
        }
    }

    private static func literal(_ value: JSONValue) -> String {
        guard let data = try? JSONEncoder().encode(value) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static var rules: String {
        """
        What makes a screen good:
        - Give it one job and build it around that. Its heading names the job in plain words.
        - Shape it for the job instead of a heading, a paragraph and a button every time: settings are Rows of a Text \
        and a LayerToggle; an article or a product starts with an Image; a form is its TextFields, then its action.
        - Use a block where one fits: \(blockRules.joined(separator: "; ")).
        - One primary action, written as the only Button with variant primary, usually last. Every other Button is \
        default or borderless. Of two side by side, the less important one is borderless.
        - Write real copy for this product. A TextField's label names what goes in it ("Card number"). A Button's \
        words are a verb that says what happens ("Save address", not "Submit" or "OK"). Never lorem ipsum, \
        "Placeholder", "Button" or "Click here".
        - Sample content such as a name, a date or a price is fine. Invented claims are not: no "10× faster", no \
        "trusted by thousands", no ratings or counts the description didn't give.
        - Leave colour, size and spacing to the design: write none of them, and no @metadata.
        - Make hierarchy with the heading and variant caption, not colour: one heading, Text for whatever explains, \
        variant caption for small print.
        - Group into sections, each a Column, Row, Card, LayerGrid or block in the root: a form's fields together, a list's \
        rows together. Two to four sections.
        - Show 5 to 14 things, such as Text, Image, Button and TextField; the Columns, Rows and Cards that hold them \
        don't count. Fewer, better things beat a crowded screen.
        """
    }

    private static func examples(for description: String) -> [ScreenPrompt.Example] {
        ScreenPrompt.examples(for: description, count: 2).compactMap { chosen in
            library.first { $0.name == chosen.name }
        }
    }

    static let library: [ScreenPrompt.Example] = [
        example("settings", lines(
            #"{"id":"root","component":"Column","children":["heading","alerts","schedule","turn_off"]}"#,
            ###"{"id":"heading","component":"Text","text":"## Notifications"}"###,
            #"{"id":"alerts","component":"Column","children":["push","summary","mentions"]}"#,
            #"{"id":"push","component":"Row","justify":"spaceBetween","align":"center","children":["push_label","push_switch"]}"#,
            #"{"id":"push_label","component":"Text","text":"Push notifications"}"#,
            #"{"id":"push_switch","component":"LayerToggle","label":"Push notifications","value":true}"#,
            #"{"id":"summary","component":"Row","justify":"spaceBetween","align":"center","children":["summary_label","summary_switch"]}"#,
            #"{"id":"summary_label","component":"Text","text":"Daily summary"}"#,
            #"{"id":"summary_switch","component":"LayerToggle","label":"Daily summary","value":false}"#,
            #"{"id":"mentions","component":"Row","justify":"spaceBetween","align":"center","children":["mentions_label","mentions_switch"]}"#,
            #"{"id":"mentions_label","component":"Text","text":"Mentions only"}"#,
            #"{"id":"mentions_switch","component":"LayerToggle","label":"Mentions only","value":true}"#,
            #"{"id":"schedule","component":"LayerListSection","header":"Schedule","count":2,"children":["quiet","sound"]}"#,
            #"{"id":"quiet","component":"LayerListRow","text":"Quiet hours","symbol":"moon","detail":"22:00 – 07:00"}"#,
            #"{"id":"sound","component":"LayerListRow","text":"Sound","symbol":"speaker.wave.2","detail":"Chime"}"#,
            #"{"id":"turn_off","component":"Button","child":"turn_off_label","variant":"borderless","action":{"event":{"name":"turnOffAllNotifications"}}}"#,
            #"{"id":"turn_off_label","component":"Text","text":"Turn off all notifications"}"#
        )),
        example("product", lines(
            #"{"id":"root","component":"Column","children":["photo","about","details","actions"]}"#,
            #"{"id":"photo","component":"Image","url":"","description":"A black cast-iron skillet"}"#,
            #"{"id":"about","component":"Column","children":["name","summary"]}"#,
            ###"{"id":"name","component":"Text","text":"## Cast-iron skillet, 26 cm"}"###,
            #"{"id":"summary","component":"Text","text":"Pre-seasoned and oven-safe. Ships in two days."}"#,
            #"{"id":"details","component":"Card","child":"details_rows"}"#,
            #"{"id":"details_rows","component":"Column","children":["size","colour"]}"#,
            #"{"id":"size","component":"Row","justify":"spaceBetween","align":"center","children":["size_label","size_value"]}"#,
            #"{"id":"size_label","component":"Text","text":"Size"}"#,
            #"{"id":"size_value","component":"Text","text":"26 cm"}"#,
            #"{"id":"colour","component":"Row","justify":"spaceBetween","align":"center","children":["colour_label","colour_value"]}"#,
            #"{"id":"colour_label","component":"Text","text":"Colour"}"#,
            #"{"id":"colour_value","component":"Text","text":"Black"}"#,
            #"{"id":"actions","component":"Column","children":["add","save"]}"#,
            #"{"id":"add","component":"Button","child":"add_label","variant":"primary","action":{"event":{"name":"addToBag"}}}"#,
            #"{"id":"add_label","component":"Text","text":"Add to bag"}"#,
            #"{"id":"save","component":"Button","child":"save_label","variant":"borderless","action":{"event":{"name":"saveForLater"}}}"#,
            #"{"id":"save_label","component":"Text","text":"Save for later"}"#
        )),
        example("profile", lines(
            #"{"id":"root","component":"Column","children":["person","work"]}"#,
            #"{"id":"person","component":"LayerProfileHeader","children":["name","bio","follow","message"]}"#,
            ###"{"id":"name","component":"Text","text":"## Maya Okafor"}"###,
            #"{"id":"bio","component":"Text","text":"Ceramicist in Lisbon. Small-batch tableware."}"#,
            #"{"id":"follow","component":"Button","child":"follow_label","variant":"primary","action":{"event":{"name":"follow"}}}"#,
            #"{"id":"follow_label","component":"Text","text":"Follow"}"#,
            #"{"id":"message","component":"Button","child":"message_label","variant":"default","action":{"event":{"name":"message"}}}"#,
            #"{"id":"message_label","component":"Text","text":"Message"}"#,
            #"{"id":"work","component":"Column","children":["work_heading","work_grid"]}"#,
            #"{"id":"work_heading","component":"Text","text":"Recent work"}"#,
            #"{"id":"work_grid","component":"LayerImageGallery","columns":3,"count":6}"#
        )),
        example("form", lines(
            #"{"id":"root","component":"Column","children":["heading","address","billing","next"]}"#,
            ###"{"id":"heading","component":"Text","text":"## Delivery address"}"###,
            #"{"id":"address","component":"Column","children":["full_name","street","town","phone"]}"#,
            #"{"id":"full_name","component":"TextField","label":"Full name","value":""}"#,
            #"{"id":"street","component":"TextField","label":"Street and number","value":""}"#,
            #"{"id":"town","component":"Row","children":["postcode","city"]}"#,
            #"{"id":"postcode","component":"TextField","label":"Postcode","value":""}"#,
            #"{"id":"city","component":"TextField","label":"City","value":""}"#,
            #"{"id":"phone","component":"TextField","label":"Phone, for the courier","value":""}"#,
            #"{"id":"billing","component":"Row","justify":"spaceBetween","align":"center","children":["billing_label","billing_switch"]}"#,
            #"{"id":"billing_label","component":"Text","text":"Same address for billing"}"#,
            #"{"id":"billing_switch","component":"LayerToggle","label":"Same address for billing","value":true}"#,
            #"{"id":"next","component":"Button","child":"next_label","variant":"primary","action":{"event":{"name":"continueToPayment"}}}"#,
            #"{"id":"next_label","component":"Text","text":"Continue to payment"}"#
        )),
        example("empty", lines(
            #"{"id":"root","component":"Column","children":["message","browse"]}"#,
            #"{"id":"message","component":"Column","children":["tray","heading","explanation"]}"#,
            #"{"id":"tray","component":"LayerSymbol","name":"tray"}"#,
            ###"{"id":"heading","component":"Text","text":"## No orders yet"}"###,
            #"{"id":"explanation","component":"Text","text":"When you buy something, it shows up here with its tracking."}"#,
            #"{"id":"browse","component":"Button","child":"browse_label","variant":"primary","action":{"event":{"name":"browseTheShop"}}}"#,
            #"{"id":"browse_label","component":"Text","text":"Browse the shop"}"#
        )),
        example("sign in", lines(
            #"{"id":"root","component":"Column","children":["intro","fields","links"]}"#,
            #"{"id":"intro","component":"Column","children":["heading","subtitle"]}"#,
            ###"{"id":"heading","component":"Text","text":"## Sign in to Fieldnote"}"###,
            #"{"id":"subtitle","component":"Text","text":"Pick up your notes where you left them."}"#,
            #"{"id":"fields","component":"Column","children":["email","password","sign_in"]}"#,
            #"{"id":"email","component":"TextField","label":"Email","value":""}"#,
            #"{"id":"password","component":"TextField","label":"Password","value":""}"#,
            #"{"id":"sign_in","component":"Button","child":"sign_in_label","variant":"primary","action":{"event":{"name":"signIn"}}}"#,
            #"{"id":"sign_in_label","component":"Text","text":"Sign in"}"#,
            #"{"id":"links","component":"Row","justify":"spaceBetween","children":["forgot","create"]}"#,
            #"{"id":"forgot","component":"Button","child":"forgot_label","variant":"borderless","action":{"event":{"name":"resetPassword"}}}"#,
            #"{"id":"forgot_label","component":"Text","text":"Forgot password?"}"#,
            #"{"id":"create","component":"Button","child":"create_label","variant":"borderless","action":{"event":{"name":"createAccount"}}}"#,
            #"{"id":"create_label","component":"Text","text":"Create account"}"#
        )),
        example("browse", lines(
            #"{"id":"root","component":"Column","children":["heading","finder","picks"]}"#,
            ###"{"id":"heading","component":"Text","text":"## Recipes"}"###,
            #"{"id":"finder","component":"LayerSearchHeader","children":["search","filters"]}"#,
            #"{"id":"search","component":"LayerSearchField","label":"Search recipes"}"#,
            #"{"id":"filters","component":"ChoicePicker","label":"Filter","displayStyle":"chips","variant":"mutuallyExclusive","options":[{"label":"All","value":"all"},{"label":"Quick","value":"quick"},{"label":"Vegetarian","value":"vegetarian"},{"label":"Baking","value":"baking"}],"value":["all"]}"#,
            #"{"id":"picks","component":"LayerCarousel","count":3,"children":["picks_heading","aubergine","aubergine_time","orzo","orzo_time","galette","galette_time"]}"#,
            #"{"id":"picks_heading","component":"Text","text":"This week's picks"}"#,
            #"{"id":"aubergine","component":"Text","text":"Miso aubergine"}"#,
            #"{"id":"aubergine_time","component":"Text","text":"25 minutes","variant":"caption"}"#,
            #"{"id":"orzo","component":"Text","text":"Lemon orzo"}"#,
            #"{"id":"orzo_time","component":"Text","text":"One pot, 20 minutes","variant":"caption"}"#,
            #"{"id":"galette","component":"Text","text":"Plum galette"}"#,
            #"{"id":"galette_time","component":"Text","text":"For the weekend","variant":"caption"}"#
        )),
    ]

    private static var createSurface: String {
        #"{"version":"1.0","createSurface":{"surfaceId":"\#(surfaceID)","catalogId":"\#(LayerCatalog.id)"}}"#
    }

    private static func message(_ components: String) -> String {
        #"{"version":"1.0","updateComponents":{"surfaceId":"\#(surfaceID)","components":[\#(components)]}}"#
    }

    private static func lines(_ components: String...) -> String {
        ([createSurface] + components.map(message)).joined(separator: "\n")
    }

    private static func example(_ name: String, _ lines: String) -> ScreenPrompt.Example {
        ScreenPrompt.Example(name: name, keywords: ScreenPrompt.library.first { $0.name == name }?.keywords ?? [], lines: lines)
    }
}
