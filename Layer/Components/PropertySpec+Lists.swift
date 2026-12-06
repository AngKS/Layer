import Foundation

struct PropertyItem: Hashable, Sendable, Codable {
    var title: String
    var symbol: String
}

enum PropertyStorage: Equatable, Sendable {
    case text, bool, number, shape, image, texts, items
}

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

extension PropertySpec {
    static let largestNumber: Double = 1_000_000

    func described(_ text: String) -> PropertySpec {
        var described = self
        described.modelDescription = text
        return described
    }

    static func texts(_ key: PropertyKey, default words: [String], maximum: Int, label: String, spokenName: String,
                      outline: OutlineForm) -> PropertySpec {
        PropertySpec(key: key, type: .texts(maximum: maximum), defaultValue: .texts(words), placeholder: nil,
                     label: label, spokenName: spokenName, outline: outline)
    }

    static func items(default items: [PropertyItem], maximum: Int, label: String, spokenName: String,
                      outline: OutlineForm) -> PropertySpec {
        PropertySpec(key: .items, type: .items(maximum: maximum), defaultValue: .items(items), placeholder: nil,
                     label: label, spokenName: spokenName, outline: outline)
    }

    static func number(_ key: PropertyKey, default value: Double?,
                       range: ClosedRange<Double> = -largestNumber...largestNumber, step: Double?,
                       label: String, spokenName: String, outline: OutlineForm,
                       within bounds: NumberBounds? = nil) -> PropertySpec {
        PropertySpec(key: key, type: .number(range: range, step: step), defaultValue: value.map(PropertyValue.number),
                     placeholder: nil, label: label, spokenName: spokenName, outline: outline, within: bounds)
    }

    static func selection(into list: PropertyKey, label: String, spokenName: String, outline: OutlineForm) -> PropertySpec {
        PropertySpec(key: .selection, type: .index(into: list), defaultValue: .number(0), placeholder: nil,
                     label: label, spokenName: spokenName, outline: outline)
    }
}
