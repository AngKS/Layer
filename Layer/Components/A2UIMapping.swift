import Foundation

// How a kind is written as A2UI, declared once in its catalogue entry (`ComponentSpec.a2ui`): the component, its variant
// and each field, with where the field's value comes from and the form it is written in. The exporter writes every leaf
// from it, and the importer reads Layer's own components by it alone.

/// The A2UI component a kind is written as, and where each of its properties goes in it.
struct A2UIMapping: Sendable {
    var component: String
    var variant: String? = nil
    var fields: [Field] = []

    struct Field: Sendable {
        var name: String
        var source: Source
        var form: Form = .plain(absent: nil)
    }

    enum Source: Sendable {
        case property(PropertyKey)
        /// The node's name; an empty one counts as none.
        case name
        /// The same for every node.
        case fixed(JSONValue)
    }

    enum Form: Sendable {
        /// As held; `absent` written for none (nil: the field is left out).
        case plain(absent: JSONValue?)
        /// Text after a prefix; none is the prefix alone.
        case prefixed(String)
        /// Kept to 0...1; none, or one that isn't finite, is 0.
        case fraction
        /// A choice in the component's words. `words` maps ours to theirs and `absent` is written for none.
        /// Reading, a word not in `words` is `otherwise`.
        case words([String: String], absent: String, otherwise: String)
        /// A Text child `<id>_label`, as the Basic Button holds its words.
        case textChild
    }
}

extension A2UIMapping.Field {
    /// What this field says for a node holding `value` for its property, or named `name`; nil when it is left out. A
    /// `.textChild` field says nothing itself: it names its child, whose words are `childWords(_:)`.
    func written(property value: PropertyValue?, name: String?) -> JSONValue? {
        switch source {
        case .fixed(let fixed):
            return fixed
        case .name:
            return form.written(name.flatMap { $0.isEmpty ? nil : .text($0) })
        case .property:
            return form.written(value)
        }
    }

    /// The words of a `.textChild` field's Text child for a node holding `value`: its text, or none.
    static func childWords(_ value: PropertyValue?) -> String {
        if case .text(let words)? = value { words } else { "" }
    }
}

extension A2UIMapping.Form {
    /// What a field in this form says for `value`, a value as held; nil when the field is left out.
    func written(_ value: PropertyValue?) -> JSONValue? {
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
        }
    }

    /// Our word for `theirs`, read from a component: `otherwise` for one not in `words`, or none. Nil for a form that
    /// isn't `.words`.
    func ours(forTheirs theirs: String?) -> String? {
        guard case .words(let words, _, let otherwise) = self else { return nil }
        return words.first { $0.value == theirs }?.key ?? otherwise
    }

    /// A value as JSON; nil for a number that isn't finite.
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
