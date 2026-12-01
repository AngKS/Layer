import CoreGraphics
import Testing
@testable import Layer

// What each kind holds, as its catalogue entry declares it: the seven values a node had fields for before properties,
// with what each reads as when nothing is held, what a new one starts with, what the Format panel and voice call it, and
// how the outline writes it. The table below is written out field by field, so the factories and the catalogue are both
// held to it rather than to each other.

/// The words a body starts with.
private let bodySentence = "A short description goes here, a line or two that says what this is."

/// The plan's table of the seven properties, one row each, as literal values.
private enum Row {
    static func text(_ placeholder: String) -> PropertySpec {
        PropertySpec(key: "text", type: .text, defaultValue: .text(""), placeholder: .text(placeholder),
                     label: "Text", spokenName: "text", outline: .words)
    }

    static let symbol = PropertySpec(key: "symbol", type: .symbol, defaultValue: nil, placeholder: .text("star"),
                                     label: "Symbol", spokenName: "symbol", outline: .words)

    static let picture = PropertySpec(key: "imageID", type: .image, defaultValue: nil, placeholder: nil,
                                      label: "Image", spokenName: "picture", outline: .notWritten)

    static let shape = PropertySpec(key: "shape", type: .shape, defaultValue: .shape(.rectangle), placeholder: nil,
                                    label: "Shape", spokenName: "shape", outline: .notWritten)

    static func isOn(_ label: String) -> PropertySpec {
        PropertySpec(key: "isOn", type: .bool, defaultValue: .bool(true), placeholder: nil,
                     label: label, spokenName: "on or off setting", outline: .lookWords([
                         ValueWords(value: .bool(true), words: ["on", "checked", "ticked", "selected"]),
                         ValueWords(value: .bool(false), words: ["off", "unchecked", "unticked", "unselected"]),
                     ]))
    }

    static let progress = PropertySpec(key: "value", type: .fraction, defaultValue: .number(0.5), placeholder: nil,
                                       label: "Progress", spokenName: "value", outline: .percent)

    static let buttonLook = PropertySpec(key: "buttonLook", type: .choice(["filled", "bordered", "plain"]),
                                         defaultValue: .text("filled"), placeholder: nil,
                                         label: "Button style", spokenName: "button style", outline: .lookWords([
                                             ValueWords(value: .text("filled"), words: ["filled", "solid", "primary"]),
                                             ValueWords(value: .text("bordered"), words: ["bordered", "outlined", "secondary"]),
                                             ValueWords(value: .text("plain"), words: ["plain", "borderless", "link", "text only"]),
                                         ]))
}

/// Every kind's properties, in `ElementKind.allCases` order, as the plan lists them.
private let everyKindsProperties: [(kind: ElementKind, properties: [PropertySpec])] = [
    (.title, [Row.text("Title")]),
    (.body, [Row.text(bodySentence)]),
    (.image, [Row.picture, PropertySpec.aspect]),
    (.button, [Row.text("Continue"), Row.buttonLook]),
    (.textField, [Row.text("Placeholder")]),
    (.divider, []),
    (.symbol, [Row.symbol]),
    (.text, [Row.text("Text")]),
    (.stickyNote, [Row.text("Note")]),
    (.toggle, [Row.isOn("On")]),
    (.avatar, [Row.picture]),
    (.checkbox, [Row.isOn("Checked")]),
    (.radio, [Row.isOn("Selected")]),
    (.progress, [Row.progress]),
    (.shape, [Row.shape, Row.isOn("Filled")]),
    (.drawing, []),
    (.group, []),
    (.card, []),
    (.segmentedControl, [
        PropertySpec(key: "segments", type: .texts(maximum: 5), defaultValue: .texts(["Day", "Week", "Month"]),
                     placeholder: nil, label: "Segments", spokenName: "segments", outline: .words,
                     modelDescription: "Its segments' words, left to right."),
        PropertySpec(key: "selection", type: .index(into: "segments"), defaultValue: .number(0), placeholder: nil,
                     label: "Selected", spokenName: "selected segment", outline: .selected,
                     modelDescription: "Which segment is chosen, counted from 0."),
    ]),
    (.slider, [
        PropertySpec(key: "value", type: .number(range: -1_000_000...1_000_000, step: 0.1), defaultValue: .number(0.5),
                     placeholder: nil, label: "Value", spokenName: "value", outline: .named("value"),
                     within: NumberBounds(lower: "minimum", upper: "maximum"),
                     modelDescription: "Where its knob is, between its minimum and maximum."),
        PropertySpec(key: "minimum", type: .number(range: -1_000_000...1_000_000, step: 1), defaultValue: .number(0),
                     placeholder: nil, label: "Minimum", spokenName: "range", outline: .from(to: "maximum"),
                     modelDescription: "Its least value."),
        PropertySpec(key: "maximum", type: .number(range: -1_000_000...1_000_000, step: 1), defaultValue: .number(1),
                     placeholder: nil, label: "Maximum", spokenName: "range", outline: .to,
                     modelDescription: "Its greatest value."),
        PropertySpec(key: "step", type: .number(range: 0.001...1_000_000, step: 0.1), defaultValue: nil,
                     placeholder: nil, label: "Step", spokenName: "step", outline: .named("step"),
                     modelDescription: "How far it moves at a time; none to move freely."),
    ]),
    (.stepper, [
        Row.text("Guests").described("The words before its value, such as Guests."),
        PropertySpec(key: "value", type: .number(range: -1_000_000...1_000_000, step: 1), defaultValue: .number(2),
                     placeholder: nil, label: "Value", spokenName: "value", outline: .named("value"),
                     within: NumberBounds(lower: "minimum", upper: "maximum"),
                     modelDescription: "Its number, between its minimum and maximum."),
        PropertySpec(key: "minimum", type: .number(range: -1_000_000...1_000_000, step: 1), defaultValue: .number(0),
                     placeholder: nil, label: "Minimum", spokenName: "range", outline: .from(to: "maximum"),
                     modelDescription: "Its least value."),
        PropertySpec(key: "maximum", type: .number(range: -1_000_000...1_000_000, step: 1), defaultValue: .number(10),
                     placeholder: nil, label: "Maximum", spokenName: "range", outline: .to,
                     modelDescription: "Its greatest value."),
        PropertySpec(key: "step", type: .number(range: 0.001...1_000_000, step: 1), defaultValue: .number(1),
                     placeholder: nil, label: "Step", spokenName: "step", outline: .named("step"),
                     modelDescription: "How far it moves at a time; none to move freely."),
    ]),
    (.pickerMenu, [
        Row.text("Sort by").described("The words before its choice, such as Sort by."),
        PropertySpec(key: "options", type: .texts(maximum: 12), defaultValue: .texts(["Newest", "Oldest", "Price"]),
                     placeholder: nil, label: "Options", spokenName: "options", outline: .named("options"),
                     modelDescription: "Its options' words, in the order the menu lists them."),
        PropertySpec(key: "selection", type: .index(into: "options"), defaultValue: .number(0), placeholder: nil,
                     label: "Selected", spokenName: "selected option", outline: .selected,
                     modelDescription: "Which option is chosen, counted from 0."),
    ]),
    (.listRow, [
        PropertySpec(key: "symbol", type: .symbol, defaultValue: nil, placeholder: nil, label: "Symbol", spokenName: "symbol",
                     outline: .named("symbol"), modelDescription: "Its SF Symbol, leading; none for no symbol."),
        Row.text("Notifications").described("Its words, such as Notifications."),
        PropertySpec(key: "detail", type: .text, defaultValue: .text(""), placeholder: nil, label: "Detail",
                     spokenName: "detail", outline: .named("detail"),
                     modelDescription: "Words on its right, in grey, such as On; none for no detail."),
        PropertySpec(key: "accessory", type: .choice(["chevron", "none"]), defaultValue: .text("chevron"), placeholder: nil,
                     label: "Accessory", spokenName: "accessory", outline: .lookWords([
                         ValueWords(value: .text("chevron"), words: ["chevron", "disclosure"]),
                         ValueWords(value: .text("none"), words: ["no chevron", "no accessory"]),
                     ]), modelDescription: "Whether a chevron ends it: chevron or none."),
    ]),
    (.tabBar, [
        PropertySpec(key: "items", type: .items(maximum: 5), defaultValue: .items([
            PropertyItem(title: "Home", symbol: "house"), PropertyItem(title: "Search", symbol: "magnifyingglass"),
            PropertyItem(title: "Profile", symbol: "person"),
        ]), placeholder: nil, label: "Tabs", spokenName: "tabs", outline: .words,
                     modelDescription: "Its tabs, left to right, each a title and an SF Symbol."),
        PropertySpec(key: "selection", type: .index(into: "items"), defaultValue: .number(0), placeholder: nil,
                     label: "Selected", spokenName: "selected tab", outline: .selected,
                     modelDescription: "Which tab is chosen, counted from 0."),
    ]),
]

@Suite struct PropertySpecTests {
    @Test func everyKindHoldsWhatItShowsToday() {
        #expect(everyKindsProperties.map(\.kind) == ElementKind.allCases)
        let expected: [[PropertyKey]] = [
            [.text], [.text], [.imageID, .aspect], [.text, .buttonLook], [.text], [], [.symbol], [.text], [.text],
            [.isOn], [.imageID], [.isOn], [.isOn], [.value], [.shape, .isOn], [], [], [],
            [.segments, .selection], [.value, .minimum, .maximum, .step], [.text, .value, .minimum, .maximum, .step],
            [.text, .options, .selection], [.symbol, .text, .detail, .accessory], [.items, .selection],
        ]
        #expect(ElementKind.allCases.map { $0.spec.properties.map(\.key) } == expected)
    }

    @Test func eachPropertyIsAsTheTableSays() {
        // The factories are the table's rows.
        #expect(PropertySpec.text(placeholder: "Sign in") == Row.text("Sign in"))
        #expect(PropertySpec.symbolName == Row.symbol)
        #expect(PropertySpec.picture == Row.picture)
        #expect(PropertySpec.shapeKind == Row.shape)
        #expect(PropertySpec.isOn(label: "Wi-Fi") == Row.isOn("Wi-Fi"))
        #expect(PropertySpec.progress == Row.progress)
        #expect(PropertySpec.buttonLook == Row.buttonLook)

        // So is every kind's every property, with its own placeholder and label.
        #expect(everyKindsProperties.map(\.kind) == ElementKind.allCases)
        for (kind, properties) in everyKindsProperties {
            #expect(kind.spec.properties == properties, "\(kind)")
        }

        // The keys are the file's keys, in the order it has always written them.
        #expect(PropertyKey.slots.map(\.rawValue) == ["text", "symbol", "shape", "imageID", "isOn", "value", "buttonLook"])
    }

    @Test func aKindsPlaceholderIsItsTextsPlaceholder() {
        let today: [ElementKind: String] = [
            .title: "Title", .button: "Continue", .textField: "Placeholder", .text: "Text", .stickyNote: "Note",
            .body: bodySentence, .stepper: "Guests", .pickerMenu: "Sort by", .listRow: "Notifications",
        ]
        for kind in ElementKind.allCases {
            #expect(kind.placeholder == today[kind, default: ""], "\(kind)")
        }
        #expect(ElementKind.symbol.spec.property(.symbol)?.placeholder == .text("star"))
    }

    @Test func wordsGoWhereTheOutlinePutsThemToday() {
        for kind in ElementKind.allCases {
            let key: PropertyKey = switch kind {
            case .symbol: .symbol
            case .segmentedControl: .segments
            case .tabBar: .items
            default: .text
            }
            #expect(kind.spec.wordsKey == key, "\(kind)")
        }
    }

    @Test func aKeyIsStoredOneWayWhereverItIsDeclared() {
        let declared = ElementKind.allCases.flatMap { kind in kind.spec.properties.map { ("\(kind)", $0) } }
            + Catalogue.blocks.flatMap { block in block.propertySpecs.map { (block.id, $0) } }
        for (owner, property) in declared {
            #expect(Catalogue.propertyTypes[property.key]?.storage == property.type.storage, "\(owner) \(property.key.rawValue)")
            // A choice is read from the file against the first declaration's words (`Content(properties:)`), so a key
            // declared again, as an image's and a gallery's aspect, has the same words, or one's file wouldn't read.
            if case .choice(let words) = property.type {
                guard case .choice(let first)? = Catalogue.propertyTypes[property.key] else {
                    Issue.record("\(owner) \(property.key.rawValue) is first declared as no choice")
                    continue
                }
                #expect(Set(words) == Set(first), "\(owner) \(property.key.rawValue)")
            }
        }
        #expect(Set(Catalogue.propertyTypes.keys)
            == Set(PropertyKey.slots + [.segments, .selection, .minimum, .maximum, .step, .options, .detail, .accessory, .items]
                + [.aspect] + Catalogue.blocks.flatMap(\.propertySpecs).map(\.key)))
    }

    @Test func eachLookWordMeansOneThing() {
        // Every (key, value) each look word names, over every kind.
        var meanings: [String: [(key: PropertyKey, value: PropertyValue)]] = [:]
        var choices = 0
        for kind in ElementKind.allCases {
            for property in kind.spec.properties {
                guard case .lookWords(let table) = property.outline else { continue }
                for entry in table {
                    for word in entry.words where !meanings[word, default: []].contains(where: {
                        $0.key == property.key && $0.value == entry.value
                    }) {
                        meanings[word, default: []].append((property.key, entry.value))
                    }
                }
                // A choice's look words name the values its type lists, and no others.
                if case .choice(let words) = property.type {
                    choices += 1
                    let named = table.compactMap { entry -> String? in
                        if case .text(let word) = entry.value { word } else { nil }
                    }
                    #expect(named.count == table.count, "\(kind) \(property.key.rawValue)")
                    #expect(Set(named) == Set(words), "\(kind) \(property.key.rawValue)")
                    #expect(named.count == words.count, "\(kind) \(property.key.rawValue)")
                }
            }
        }
        // Twenty-nine: eight for on and off, ten for a button's look, plan 4's list row's four for its chevron, and seven
        // for an image's aspect.
        #expect(meanings.count == 29)
        #expect(choices > 0)
        for (word, named) in meanings {
            #expect(named.count == 1, "\(word) names \(named.map { "\($0.key.rawValue) \($0.value)" })")
        }
    }

    @Test func theMinimumsAreTheValidatorsToday() {
        let kinds = ElementKind.allCases
        #expect(Set(kinds.filter { $0.spec.minimumFontSize == 11 }) == [.title, .body, .text])
        #expect(Set(kinds.filter { $0.spec.minimumFontSize != nil }) == [.title, .body, .text])
        #expect(Set(kinds.filter { $0.spec.minimumHeight == 44 }) == [.button, .textField])
        #expect(Set(kinds.filter { $0.spec.minimumHeight != nil }) == [.button, .textField])
    }
}
