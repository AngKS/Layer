import Foundation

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

    var stringValue: String { rawValue }
    var intValue: Int? { nil }

    init(stringValue: String) {
        rawValue = stringValue
    }

    init?(intValue: Int) {
        nil
    }

    static let text: PropertyKey = "text"
    static let symbol: PropertyKey = "symbol"
    static let shape: PropertyKey = "shape"
    static let imageID: PropertyKey = "imageID"
    static let isOn: PropertyKey = "isOn"
    static let value: PropertyKey = "value"
    static let buttonLook: PropertyKey = "buttonLook"

    static let slots: [PropertyKey] = [.text, .symbol, .shape, .imageID, .isOn, .value, .buttonLook]
}

enum PropertyValue: Equatable, Sendable {
    case text(String)
    case bool(Bool)
    case number(Double)
    case shape(ShapeKind)
    case image(UUID)
    case texts([String])
    case items([PropertyItem])
}

enum PropertyType: Equatable, Sendable {
    case text, bool, fraction, symbol, shape, image
    case choice([String])
    case texts(maximum: Int)
    case items(maximum: Int)
    case number(range: ClosedRange<Double>, step: Double?)
    case index(into: PropertyKey)
}

enum OutlineForm: Equatable, Sendable {
    case words
    case lookWords([ValueWords])
    case percent
    case notWritten
    case selected
    case named(String)
    case from(to: PropertyKey)
    case to
}

extension OutlineForm {
    var isPattern: Bool {
        switch self {
        case .selected, .named, .from, .to: true
        case .words, .lookWords, .percent, .notWritten: false
        }
    }
}

struct ValueWords: Equatable, Sendable {
    var value: PropertyValue
    var words: [String]
}

struct PropertySpec: Equatable, Sendable {
    var key: PropertyKey
    var type: PropertyType
    var defaultValue: PropertyValue?
    var placeholder: PropertyValue?
    var label: String
    var spokenName: String
    var outline: OutlineForm
    var within: NumberBounds? = nil
    var modelDescription = ""
}

extension PropertySpec {
    static func text(placeholder: String) -> PropertySpec {
        PropertySpec(key: .text, type: .text, defaultValue: .text(""), placeholder: .text(placeholder),
                     label: "Text", spokenName: "text", outline: .words)
    }

    static let symbolName = PropertySpec(key: .symbol, type: .symbol, defaultValue: nil, placeholder: .text("star"),
                                         label: "Symbol", spokenName: "symbol", outline: .words)

    static let picture = PropertySpec(key: .imageID, type: .image, defaultValue: nil, placeholder: nil,
                                      label: "Image", spokenName: "picture", outline: .notWritten)

    static let shapeKind = PropertySpec(key: .shape, type: .shape, defaultValue: .shape(.rectangle), placeholder: nil,
                                        label: "Shape", spokenName: "shape", outline: .notWritten)

    static func isOn(label: String) -> PropertySpec {
        PropertySpec(key: .isOn, type: .bool, defaultValue: .bool(true), placeholder: nil,
                     label: label, spokenName: "on or off setting", outline: .lookWords([
                         ValueWords(value: .bool(true), words: ["on", "checked", "ticked", "selected"]),
                         ValueWords(value: .bool(false), words: ["off", "unchecked", "unticked", "unselected"]),
                     ]))
    }

    static let progress = PropertySpec(key: .value, type: .fraction, defaultValue: .number(0.5), placeholder: nil,
                                       label: "Progress", spokenName: "value", outline: .percent)

    static let buttonLook = PropertySpec(
        key: .buttonLook, type: .choice(["filled", "bordered", "plain"]), defaultValue: .text("filled"), placeholder: nil,
        label: "Button style", spokenName: "button style", outline: .lookWords([
            ValueWords(value: .text("filled"), words: ["filled", "solid", "primary"]),
            ValueWords(value: .text("bordered"), words: ["bordered", "outlined", "secondary"]),
            ValueWords(value: .text("plain"), words: ["plain", "borderless", "link", "text only"]),
        ])
    )
}
