import Foundation

// The four property types plan 4 adds to the seven: lists of words, lists of titled symbols, numbers within a range or
// between two other properties, and a position in a list. Their values are flat keys in `content.others`.

/// One item of an `.items` list: a tab's title and its SF Symbol. Written in the file as `{"symbol":…,"title":…}`.
struct PropertyItem: Hashable, Sendable, Codable {
    var title: String
    var symbol: String
}

/// How a key's value is held, and so read from the file: one storage per key wherever it is declared (call 2).
enum PropertyStorage: Equatable, Sendable {
    case text, bool, number, shape, image, texts, items
}

/// The two properties of the same node a number is kept between.
struct NumberBounds: Equatable, Sendable {
    var lower: PropertyKey
    var upper: PropertyKey
}

extension PropertyType {
    var storage: PropertyStorage {
        switch self {
        case .text, .symbol, .choice: .text
        case .bool: .bool
        case .fraction, .number, .index: .number
        case .shape: .shape
        case .image: .image
        case .texts: .texts
        case .items: .items
        }
    }
}

extension PropertyKey {
    static let segments: PropertyKey = "segments"
    static let selection: PropertyKey = "selection"
    static let minimum: PropertyKey = "minimum"
    static let maximum: PropertyKey = "maximum"
    static let step: PropertyKey = "step"
    static let options: PropertyKey = "options"
    static let detail: PropertyKey = "detail"
    static let accessory: PropertyKey = "accessory"
    static let items: PropertyKey = "items"
}

// MARK: - The factories

extension PropertySpec {
    /// The largest a number may ever be, either way.
    static let largestNumber: Double = 1_000_000

    /// A copy telling a model `text` about it (call 14).
    func described(_ text: String) -> PropertySpec {
        var described = self
        described.modelDescription = text
        return described
    }

    /// A list of words, at most `maximum`, reading as `words` when none is held.
    static func texts(_ key: PropertyKey, default words: [String], maximum: Int, label: String, spokenName: String,
                      outline: OutlineForm) -> PropertySpec {
        PropertySpec(key: key, type: .texts(maximum: maximum), defaultValue: .texts(words), placeholder: nil,
                     label: label, spokenName: spokenName, outline: outline)
    }

    /// A list of titled symbols, at most `maximum`, keyed `items`.
    static func items(default items: [PropertyItem], maximum: Int, label: String, spokenName: String,
                      outline: OutlineForm) -> PropertySpec {
        PropertySpec(key: .items, type: .items(maximum: maximum), defaultValue: .items(items), placeholder: nil,
                     label: label, spokenName: spokenName, outline: outline)
    }

    /// A number within `range`, moved by `step` in the Format panel, and kept between `bounds` when it has them.
    static func number(_ key: PropertyKey, default value: Double?,
                       range: ClosedRange<Double> = -largestNumber...largestNumber, step: Double?,
                       label: String, spokenName: String, outline: OutlineForm,
                       within bounds: NumberBounds? = nil) -> PropertySpec {
        PropertySpec(key: key, type: .number(range: range, step: step), defaultValue: value.map(PropertyValue.number),
                     placeholder: nil, label: label, spokenName: spokenName, outline: outline, within: bounds)
    }

    /// Which of `list`'s entries is chosen, keyed `selection`, the first when none is held.
    static func selection(into list: PropertyKey, label: String, spokenName: String, outline: OutlineForm) -> PropertySpec {
        PropertySpec(key: .selection, type: .index(into: list), defaultValue: .number(0), placeholder: nil,
                     label: label, spokenName: spokenName, outline: outline)
    }
}
