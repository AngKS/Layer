import Foundation

struct A2UIMapping: Sendable {
    var component: String
    var variant: String?
    var marks: [String: String] = [:]
    var fields: [Field] = []
    var readsForeign = true
    var flatComponent: String?

    struct Field: Sendable {
        var name: String
        var source: Source
        var form: Form = .plain(absent: nil)
    }

    enum Source: Sendable {
        case property(PropertyKey)
        case name
        case fixed(JSONValue)
    }

    enum Form: Sendable {
        case plain(absent: JSONValue?)
        case prefixed(String)
        case fraction
        case words([String: String], absent: String, otherwise: String)
        case textChild
        case options
        case chosen(in: PropertyKey)
        case number
        case steps(minimum: PropertyKey, maximum: PropertyKey)
        case part(component: String, field: String, words: [String: String] = [:])
        case items
        case integer
        case flag(on: Set<String>)

        var writesDefault: Bool {
            switch self {
            case .options, .chosen, .number, .steps, .part, .items, .integer, .flag: true
            case .plain, .prefixed, .fraction, .words, .textChild: false
            }
        }
    }
}

extension A2UIMapping.Field {
    func written(property value: PropertyValue?, name: String?,
                 reading: (PropertyKey) -> PropertyValue? = { _ in nil }) -> JSONValue? {
        switch source {
        case .fixed(let fixed):
            return fixed
        case .name:
            return form.written(name.flatMap { $0.isEmpty ? nil : .text($0) })
        case .property:
            return form.written(value, reading: reading)
        }
    }

    static func childWords(_ value: PropertyValue?) -> String {
        if case .text(let words)? = value { words } else { "" }
    }
}

extension A2UIMapping.Form {
    func written(_ value: PropertyValue?, reading: (PropertyKey) -> PropertyValue? = { _ in nil }) -> JSONValue? {
        switch self {
        case .plain(let absent):
            return value.flatMap(Self.json) ?? absent
        case .prefixed(let prefix):
            if case .text(let words)? = value { return .string(prefix + words) }
            return .string(prefix)
        case .fraction:
            guard case .number(let amount)? = value, amount.isFinite else { return .number(0) }
            return .number(min(max(amount, 0), 1))
        case .words(let words, let absent, _):
            if case .text(let ours)? = value, let theirs = words[ours] { return .string(theirs) }
            return .string(absent)
        case .textChild:
            return nil
        case .options:
            guard case .texts(let words)? = value else { return nil }
            return .array(words.enumerated().map { .object(["label": .string($0.element), "value": .string(String($0.offset))]) })
        case .chosen:
            guard case .number(let index)? = value, index.isFinite else { return nil }
            return .array([.string(String(Int(min(max(index.rounded(), 0), 1_000_000))))])
        case .number:
            guard case .number(let amount)? = value, amount.isFinite else { return nil }
            return .number(amount)
        case .part:
            return nil
        case .items:
            guard case .items(let items)? = value else { return nil }
            return .array(items.map { .object(["title": .string($0.title), "symbol": .string($0.symbol)]) })
        case .integer:
            guard case .number(let index)? = value, index.isFinite else { return nil }
            return .number(min(max(index.rounded(), 0), 1_000_000))
        case .flag(let on):
            if case .text(let word)? = value { return .bool(on.contains(word)) }
            return .bool(false)
        case .steps(let minimum, let maximum):
            guard case .number(let step)? = value, step.isFinite, step > 0,
                  case .number(let low)? = reading(minimum), case .number(let high)? = reading(maximum),
                  low.isFinite, high.isFinite else { return nil }
            let divisions = (abs(high - low) / step).rounded()
            return .number(divisions.isFinite ? min(max(divisions, 1), 1_000_000) : 1)
        }
    }

    func partValue(_ value: PropertyValue?, of type: PropertyType, iconName: (String) -> String?) -> JSONValue? {
        guard case .part(_, _, let words) = self, case .text(let written)? = value, !written.isEmpty else { return nil }
        switch type {
        case .symbol: return iconName(written).map(JSONValue.string)
        case .choice: return words[written].map(JSONValue.string)
        default: return .string(written)
        }
    }

    func ours(forTheirs theirs: String?) -> String? {
        guard case .words(let words, _, let otherwise) = self else { return nil }
        return words.first { $0.value == theirs }?.key ?? otherwise
    }

    private static func json(_ value: PropertyValue) -> JSONValue? {
        switch value {
        case .text(let words): .string(words)
        case .bool(let on): .bool(on)
        case .number(let amount): amount.isFinite ? .number(amount) : nil
        case .shape(let kind): .string(kind.rawValue)
        case .image(let id): .string(id.uuidString)
        case .texts(let words): .array(words.map(JSONValue.string))
        case .items(let items): .array(items.map { .object(["symbol": .string($0.symbol), "title": .string($0.title)]) })
        }
    }
}
