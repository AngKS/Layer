import Foundation

// What a kind holds, declared once in its catalogue entry (`ComponentSpec.properties`): each value a node of that kind
// keeps, what it reads as when nothing is held, what a new one starts with, what the Format panel and voice call it,
// and how the outline writes it.

/// A property's stable name: its key in the catalogue and its JSON key on the node.
struct PropertyKey: RawRepresentable, Hashable, Comparable, Sendable, CodingKey, ExpressibleByStringLiteral {
    let rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    init(stringLiteral value: String) {
        rawValue = value
    }

    static func < (lhs: PropertyKey, rhs: PropertyKey) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    // MARK: CodingKey

    var stringValue: String { rawValue }
    var intValue: Int? { nil }

    init(stringValue: String) {
        rawValue = stringValue
    }

    init?(intValue: Int) {
        nil
    }

    // MARK: The seven

    static let text: PropertyKey = "text"
    static let symbol: PropertyKey = "symbol"
    static let shape: PropertyKey = "shape"
    static let imageID: PropertyKey = "imageID"
    static let isOn: PropertyKey = "isOn"
    static let value: PropertyKey = "value"
    static let buttonLook: PropertyKey = "buttonLook"

    /// The seven a node had fields for before properties, in the order the file has always listed them.
    /// Each keeps a stored field in `LayerNode.Content`.
    static let slots: [PropertyKey] = [.text, .symbol, .shape, .imageID, .isOn, .value, .buttonLook]
}

/// A property's value as a node holds it: one case for each way it is written in the file.
enum PropertyValue: Equatable, Sendable {
    /// Text, symbol and choice properties.
    case text(String)
    case bool(Bool)
    /// Fraction, number and index properties.
    case number(Double)
    case shape(ShapeKind)
    case image(UUID)
    /// A list of words: segments, options.
    case texts([String])
    /// A list of titled symbols: tabs.
    case items([PropertyItem])
}

enum PropertyType: Equatable, Sendable {
    case text, bool, fraction, symbol, shape, image
    /// Its words, in the order the Format panel shows them.
    case choice([String])
    /// Words, at most `maximum`; never empty.
    case texts(maximum: Int)
    /// Titled symbols, at most `maximum`; never empty.
    case items(maximum: Int)
    /// `range` is the widest it may ever be; `step` is what the Format panel moves it by (nil: 1).
    case number(range: ClosedRange<Double>, step: Double?)
    /// A position in another property's list, from 0.
    case index(into: PropertyKey)
}

/// How the outline writes a property, and how look words set it.
enum OutlineForm: Equatable, Sendable {
    /// The line's words: `button: Sign in`.
    case words
    /// Look words in brackets. Each value's first word is the one written.
    case lookWords([ValueWords])
    /// `40%`.
    case percent
    /// Not written at all: a picture, a shape's kind.
    case notWritten
    /// A look word `selected <the word at its index>`: `selected Week`.
    case selected
    /// A look word `<name> <value words>`: `value 3`, `step 5`, `detail On`.
    case named(String)
    /// `from <it> to <that one>`, read and written as a pair: `from 1 to 10`.
    case from(to: PropertyKey)
    /// Written and read by another property's `from(to:)`.
    case to
}

extension OutlineForm {
    /// Whether look words set it by a pattern that carries words or numbers (`selected Week`), read into `Look.named`,
    /// rather than by a word of its own or a percentage, read into `Look.properties` (call 7).
    var isPattern: Bool {
        switch self {
        case .selected, .named, .from, .to: true
        case .words, .lookWords, .percent, .notWritten: false
        }
    }
}

/// A value, and the look words that set it.
struct ValueWords: Equatable, Sendable {
    var value: PropertyValue
    var words: [String]
}

struct PropertySpec: Equatable, Sendable {
    var key: PropertyKey
    var type: PropertyType
    /// What it reads as when nothing is held. Nil: nothing.
    var defaultValue: PropertyValue?
    /// What a new one, or an outline line without words, starts with.
    var placeholder: PropertyValue?
    /// Its name in the Format panel.
    var label: String
    /// What voice calls it when it says what a command changed.
    var spokenName: String
    var outline: OutlineForm
    /// The two properties of the same node it is kept between: a slider's value between its minimum and maximum.
    var within: NumberBounds? = nil
    /// What a model is told it is (plan 4, call 14); empty for most.
    var modelDescription = ""
}

// MARK: - The seven properties

extension PropertySpec {
    /// The words it shows, starting as `placeholder`.
    static func text(placeholder: String) -> PropertySpec {
        PropertySpec(key: .text, type: .text, defaultValue: .text(""), placeholder: .text(placeholder),
                     label: "Text", spokenName: "text", outline: .words)
    }

    /// The SF Symbol it shows.
    static let symbolName = PropertySpec(key: .symbol, type: .symbol, defaultValue: nil, placeholder: .text("star"),
                                         label: "Symbol", spokenName: "symbol", outline: .words)

    /// The picture it shows, kept with the design's images.
    static let picture = PropertySpec(key: .imageID, type: .image, defaultValue: nil, placeholder: nil,
                                      label: "Image", spokenName: "picture", outline: .notWritten)

    /// What a shape is drawn as.
    static let shapeKind = PropertySpec(key: .shape, type: .shape, defaultValue: .shape(.rectangle), placeholder: nil,
                                        label: "Shape", spokenName: "shape", outline: .notWritten)

    /// Whether it is switched on, called `label` in the Format panel.
    static func isOn(label: String) -> PropertySpec {
        PropertySpec(key: .isOn, type: .bool, defaultValue: .bool(true), placeholder: nil,
                     label: label, spokenName: "on or off setting", outline: .lookWords([
                         ValueWords(value: .bool(true), words: ["on", "checked", "ticked", "selected"]),
                         ValueWords(value: .bool(false), words: ["off", "unchecked", "unticked", "unselected"]),
                     ]))
    }

    /// How full it is, from nothing to all.
    static let progress = PropertySpec(key: .value, type: .fraction, defaultValue: .number(0.5), placeholder: nil,
                                       label: "Progress", spokenName: "value", outline: .percent)

    /// Whether a button is filled, outlined or plain.
    static let buttonLook = PropertySpec(
        key: .buttonLook, type: .choice(["filled", "bordered", "plain"]), defaultValue: .text("filled"), placeholder: nil,
        label: "Button style", spokenName: "button style", outline: .lookWords([
            ValueWords(value: .text("filled"), words: ["filled", "solid", "primary"]),
            ValueWords(value: .text("bordered"), words: ["bordered", "outlined", "secondary"]),
            ValueWords(value: .text("plain"), words: ["plain", "borderless", "link", "text only"]),
        ])
    )
}
