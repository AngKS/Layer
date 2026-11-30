import CoreGraphics
import Foundation

/// A node's values, as a recipe binds them. The canvas and the printer read through it, so they read the same: what a
/// property holds as `Content.value(of:)` gives it, and a style as `LayerNode+Look.swift` resolves it.
struct RecipeReading {
    let node: LayerNode
    let tokens: DesignTokens

    /// What `key` reads as here: the value held, else its spec's default. A key the kind doesn't hold reads by the
    /// first kind that does; a key no kind declares reads what is held, with no default.
    private func held(_ key: PropertyKey) -> PropertyValue? {
        guard let spec = spec(key) else { return node.content[key] }
        return node.content.value(of: spec)
    }

    /// The spec `key` is read by: its kind's, else the first kind's that declares it.
    private func spec(_ key: PropertyKey) -> PropertySpec? {
        node.kind.spec.property(key) ?? Catalogue.anyProperty(key)
    }

    /// Words: nil when nothing is held and there is no default (a symbol), or for a name that is empty.
    func text(_ value: Recipe.Value) -> String? {
        switch value {
        case .property(let key):
            if case .text(let words)? = held(key) { return words }
            return nil
        case .name:
            guard let name = node.name, !name.isEmpty else { return nil }
            return name
        case .literal(.text(let words)):
            return words
        case .style(.textAlignment):
            return node.resolvedTextAlignment.rawValue
        case .style(.fontWeight):
            return node.resolvedFontWeight.rawValue
        case .style, .literal, .role:
            return nil
        }
    }

    func bool(_ value: Recipe.Value) -> Bool {
        switch value {
        case .property(let key):
            if case .bool(let on)? = held(key) { return on }
            return false
        case .literal(.bool(let on)):
            return on
        case .style(let input):
            return isOwn(input)
        case .name, .literal, .role:
            return false
        }
    }

    /// A fraction as `resolvedValue` gives a progress value: kept between 0 and 1 (and not a number left as it is).
    /// Any other number held, else its default, finite (0 for one that isn't), and kept between its spec's `within`
    /// bounds when it has them.
    func number(_ value: Recipe.Value) -> Double {
        switch value {
        case .property(let key):
            guard case .number(let amount)? = held(key) else { return 0 }
            let spec = spec(key)
            if case .fraction? = spec?.type { return min(max(amount, 0), 1) }
            let finite = amount.isFinite ? amount : 0
            guard let bounds = spec?.within else { return finite }
            let kept = range(.property(bounds.lower), .property(bounds.upper))
            return min(max(finite, kept.lowerBound), kept.upperBound)
        case .literal(.number(let amount)):
            return amount
        case .style:
            return Double(points(value))
        case .name, .literal, .role:
            return 0
        }
    }

    /// The bounds two numbers give, in order and finite, so no backwards range is ever made.
    func range(_ minimum: Recipe.Value, _ maximum: Recipe.Value) -> ClosedRange<Double> {
        let low = number(minimum), high = number(maximum)
        let (first, second) = (low.isFinite ? low : 0, high.isFinite ? high : 0)
        return min(first, second)...max(first, second)
    }

    /// A step: nil when there is none, or it isn't finite or isn't more than 0.
    func step(_ value: Recipe.Value) -> Double? {
        let step = number(value)
        return step.isFinite && step > 0 ? step : nil
    }

    /// A list's words, held else its default; [] for none.
    func texts(_ value: Recipe.Value) -> [String] {
        switch value {
        case .property(let key):
            if case .texts(let words)? = held(key) { return words }
            return []
        case .literal(.texts(let words)):
            return words
        default:
            return []
        }
    }

    /// A list's items, held else its default; [] for none.
    func items(_ value: Recipe.Value) -> [PropertyItem] {
        switch value {
        case .property(let key):
            if case .items(let items)? = held(key) { return items }
            return []
        case .literal(.items(let items)):
            return items
        default:
            return []
        }
    }

    /// An SF Symbol's name as written; nil when there is none, or it is empty.
    func symbol(_ value: Recipe.Value) -> String? {
        guard let name = text(value), !name.isEmpty else { return nil }
        return name
    }

    /// The position `value` chooses in `list`, words or items, a whole number within it; 0 for an empty list.
    func index(_ value: Recipe.Value, in list: Recipe.Value) -> Int {
        let count = max(texts(list).count, items(list).count)
        guard count > 0 else { return 0 }
        let chosen = number(value).rounded()
        return Int(min(max(chosen, 0), Double(count - 1)))
    }

    /// "Guests: 2", its value as `NumberWords` writes it, kept within `range` when given; "2" with no words.
    func labelWithValue(_ label: Recipe.Value, _ value: Recipe.Value, within range: ClosedRange<Double>? = nil) -> String {
        var amount = number(value)
        if let range { amount = min(max(amount, range.lowerBound), range.upperBound) }
        let words = text(label) ?? ""
        return words.isEmpty ? NumberWords.words(amount) : "\(words): \(NumberWords.words(amount))"
    }

    /// A colour; a role as the canvas draws it, `Theme.label` for secondary and `Theme.controlOutline` for tertiary.
    func colour(_ value: Recipe.Value) -> RGBColor {
        switch value {
        case .style(.fill): node.resolvedFill(tokens: tokens)
        case .style(.textColor): node.resolvedTextColor
        case .role(.secondary): RGBColor(hex: 0x9A9892)
        case .role(.tertiary): RGBColor(hex: 0xB8B5AE)
        default: node.resolvedTint
        }
    }

    /// `content.shape ?? .rectangle`.
    func shape(_ value: Recipe.Value) -> ShapeKind {
        switch value {
        case .property(let key):
            if case .shape(let kind)? = held(key) { return kind }
            return .rectangle
        case .literal(.shape(let kind)):
            return kind
        default:
            return .rectangle
        }
    }

    func image(_ value: Recipe.Value) -> UUID? {
        switch value {
        case .property(let key):
            if case .image(let id)? = held(key) { return id }
            return nil
        case .literal(.image(let id)):
            return id
        default:
            return nil
        }
    }

    func alignment(_ value: Recipe.Value) -> TextAlignmentChoice {
        switch value {
        case .literal(.text(let word)): TextAlignmentChoice(rawValue: word) ?? .leading
        default: node.resolvedTextAlignment
        }
    }

    /// A font size or corner radius, with the tokens.
    func points(_ value: Recipe.Value) -> CGFloat {
        switch value {
        case .style(.fontSize): node.resolvedFontSize(tokens: tokens)
        case .style(.cornerRadius): node.resolvedCornerRadius(tokens: tokens)
        case .literal(.number(let amount)): CGFloat(amount)
        default: 0
        }
    }

    func weight(_ value: Recipe.Value) -> FontWeightChoice {
        switch value {
        case .literal(.text(let word)): FontWeightChoice(rawValue: word) ?? .regular
        default: node.resolvedFontWeight
        }
    }

    /// Whether the node has its own value for `input`, not its kind's. A fill is its own tint.
    func isOwn(_ input: Recipe.StyleInput) -> Bool {
        switch input {
        case .tint, .fill: node.style.tint != nil
        case .textColor: node.style.textColor != nil
        case .fontSize: node.style.fontSize != nil
        case .fontWeight: node.style.fontWeight != nil
        case .textAlignment: node.style.textAlignment != nil
        case .cornerRadius: node.style.cornerRadius != nil
        }
    }

    func holds(_ condition: Recipe.Condition, at target: Recipe.Target) -> Bool {
        switch condition {
        case .always: true
        case .notLeading: node.resolvedTextAlignment != .leading
        case .hasOwn(let input): isOwn(input)
        case .differsFromKind(let input): resolved(input) != kindsReading(input).resolved(input)
        case .only(let targets): targets.contains(target)
        case .all(let conditions): conditions.allSatisfy { holds($0, at: target) }
        case .any(let conditions): conditions.contains { holds($0, at: target) }
        case .has(let key): Self.isFull(held(key))
        case .equals(let key, let value): held(key) == value
        }
    }

    /// A value that isn't empty: words, a list or anything else held.
    private static func isFull(_ value: PropertyValue?) -> Bool {
        switch value {
        case nil: false
        case .text(let words)?: !words.isEmpty
        case .texts(let words)?: !words.isEmpty
        case .items(let items)?: !items.isEmpty
        case .bool?, .number?, .shape?, .image?: true
        }
    }

    // MARK: A style against its kind's

    private enum Resolved: Equatable {
        case colour(RGBColor), points(CGFloat), weight(FontWeightChoice), alignment(TextAlignmentChoice)
    }

    private func resolved(_ input: Recipe.StyleInput) -> Resolved {
        switch input {
        case .tint, .fill, .textColor: .colour(colour(.style(input)))
        case .fontSize, .cornerRadius: .points(points(.style(input)))
        case .fontWeight: .weight(weight(.style(input)))
        case .textAlignment: .alignment(alignment(.style(input)))
        }
    }

    /// The same node without its own value for `input`: what its kind gives it.
    private func kindsReading(_ input: Recipe.StyleInput) -> RecipeReading {
        var bare = node
        switch input {
        case .tint, .fill: bare.style.tint = nil
        case .textColor: bare.style.textColor = nil
        case .fontSize: bare.style.fontSize = nil
        case .fontWeight: bare.style.fontWeight = nil
        case .textAlignment: bare.style.textAlignment = nil
        case .cornerRadius: bare.style.cornerRadius = nil
        }
        return RecipeReading(node: bare, tokens: tokens)
    }
}
