import CoreGraphics
import Foundation

/// A node's values, as a recipe binds them. The canvas and the printer read through it, so they read the same: what a
/// property holds as `Content.value(of:)` gives it, and a style as `LayerNode+Look.swift` resolves it.
struct RecipeReading {
    let node: LayerNode
    let tokens: DesignTokens

    /// What `key` reads as here: the value held, else its spec's default. A key the kind doesn't hold reads by the
    /// first kind that does.
    private func held(_ key: PropertyKey) -> PropertyValue? {
        guard let spec = node.kind.spec.property(key) ?? Catalogue.anyProperty(key) else { return node.content[key] }
        return node.content.value(of: spec)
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
        case .style, .literal:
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
        case .name, .literal:
            return false
        }
    }

    /// A fraction as `resolvedValue` gives a progress value: kept between 0 and 1 (and not a number left as it is).
    func number(_ value: Recipe.Value) -> Double {
        switch value {
        case .property(let key):
            if case .number(let amount)? = held(key) { return min(max(amount, 0), 1) }
            return 0
        case .literal(.number(let amount)):
            return amount
        case .style:
            return Double(points(value))
        case .name, .literal:
            return 0
        }
    }

    func colour(_ value: Recipe.Value) -> RGBColor {
        switch value {
        case .style(.fill): node.resolvedFill(tokens: tokens)
        case .style(.textColor): node.resolvedTextColor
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
