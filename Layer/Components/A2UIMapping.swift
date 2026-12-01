import Foundation

// How a kind is written as A2UI, declared once in its catalogue entry (`ComponentSpec.a2ui`): the component, its variant
// and each field, with where the field's value comes from and the form it is written in. The exporter writes every leaf
// from it, and the importer reads Layer's own components by it alone.

/// The A2UI component a kind is written as, and where each of its properties goes in it.
struct A2UIMapping: Sendable {
    var component: String
    var variant: String? = nil
    var fields: [Field] = []
    /// Whether a component without Layer's kind is read as this kind. A Basic component several kinds share (a
    /// `ChoicePicker`, a `Row`) is read as one of plan 4's only when Layer's trusted look names that kind.
    var readsForeign = true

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
        /// A list as `[{"label": word, "value": "<index>"}]`.
        case options
        /// An index into the list `in` as `["<index>"]`. Reading, a value that isn't an index finds its option.
        case chosen(in: PropertyKey)
        /// A number as held; read through the binding-aware reader.
        case number
        /// The Basic Slider's divisions from a step: (maximum − minimum) ÷ step, rounded, at least 1; left out with no
        /// step. Read back as (maximum − minimum) ÷ divisions.
        case steps(minimum: PropertyKey, maximum: PropertyKey)
        /// A child component `<id>_<property key>` of type `component`, its `field` the value: a symbol as its A2UI icon
        /// name, a choice as `words[value]`. Listed in the parent's `children` in field order, and left out when the
        /// value is none or empty, a symbol has no icon name, or `words` has nothing for a choice.
        case part(component: String, field: String, words: [String: String] = [:])
        /// Items as `[{"title": …, "symbol": …}]`.
        case items
        /// An index as a whole number from 0.
        case integer

        /// Whether it writes what the property reads as, its default when none is held: a list and its choice, and a
        /// number, are written whole. The rest write only what is held.
        var writesDefault: Bool {
            switch self {
            case .options, .chosen, .number, .steps, .part, .items, .integer: true
            case .plain, .prefixed, .fraction, .words, .textChild: false
            }
        }
    }
}

extension A2UIMapping.Field {
    /// What this field says for a node holding `value` for its property, or named `name`; nil when it is left out. A
    /// `.textChild` field says nothing itself: it names its child, whose words are `childWords(_:)`. `reading` gives
    /// what the node's other properties read as, for a form written from several (`.steps`).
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

    /// The words of a `.textChild` field's Text child for a node holding `value`: its text, or none.
    static func childWords(_ value: PropertyValue?) -> String {
        if case .text(let words)? = value { words } else { "" }
    }
}

extension A2UIMapping.Form {
    /// What a field in this form says for `value`, a value as held; nil when the field is left out. `reading` gives
    /// what the node's other properties read as.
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
        case .steps(let minimum, let maximum):
            guard case .number(let step)? = value, step.isFinite, step > 0,
                  case .number(let low)? = reading(minimum), case .number(let high)? = reading(maximum),
                  low.isFinite, high.isFinite else { return nil }
            let divisions = (abs(high - low) / step).rounded()
            return .number(divisions.isFinite ? min(max(divisions, 1), 1_000_000) : 1)
        }
    }

    /// What a `.part` field's child says in its field for `value`, of a property of `type`; nil when the child is left
    /// out. `iconName` gives a symbol's A2UI icon name.
    func partValue(_ value: PropertyValue?, of type: PropertyType, iconName: (String) -> String?) -> JSONValue? {
        guard case .part(_, _, let words) = self, case .text(let written)? = value, !written.isEmpty else { return nil }
        switch type {
        case .symbol: return iconName(written).map(JSONValue.string)
        case .choice: return words[written].map(JSONValue.string)
        default: return .string(written)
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
