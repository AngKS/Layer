import Foundation

// What a property's value is kept as, and when it is bad: the rules the validator holds every held value to, and that
// look words and the Format panel set values by.

extension PropertySpec {
    /// `value` brought into this property's rule; nil when it can't be: the wrong case, a fraction that isn't finite, a
    /// choice word not among its words. A fraction is clamped to 0...1.
    ///
    /// A list's words are trimmed, empty ones dropped and the rest cut to its maximum; an item's empty symbol is
    /// `TabSymbols.fallback`. A list left empty is nil. A number is clamped to its range, and an index rounded to a
    /// whole number from 0; one that isn't finite is nil.
    func kept(_ value: PropertyValue) -> PropertyValue? {
        switch (type, value) {
        case (.text, .text), (.symbol, .text), (.bool, .bool), (.shape, .shape), (.image, .image):
            return value
        case (.fraction, .number(let amount)):
            return amount.isFinite ? .number(min(max(amount, 0), 1)) : nil
        case (.choice(let words), .text(let word)):
            return words.contains(word) ? value : nil
        case (.texts(let maximum), .texts(let words)):
            let kept = words.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                .prefix(max(maximum, 0))
            return kept.isEmpty ? nil : .texts(Array(kept))
        case (.items(let maximum), .items(let items)):
            let kept = items.compactMap { item -> PropertyItem? in
                let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { return nil }
                let symbol = item.symbol.trimmingCharacters(in: .whitespacesAndNewlines)
                return PropertyItem(title: title, symbol: symbol.isEmpty ? TabSymbols.fallback : symbol)
            }.prefix(max(maximum, 0))
            return kept.isEmpty ? nil : .items(Array(kept))
        case (.number(let range, _), .number(let amount)):
            return amount.isFinite ? .number(min(max(amount, range.lowerBound), range.upperBound)) : nil
        case (.index, .number(let amount)):
            return amount.isFinite ? .number(max(amount.rounded(), 0)) : nil
        case (.text, _), (.symbol, _), (.bool, _), (.shape, _), (.image, _), (.fraction, _), (.choice, _),
             (.texts, _), (.items, _), (.number, _), (.index, _):
            return nil
        }
    }

    /// Whether `value` is a number outside this property's rule: a fraction that isn't finite or is outside 0...1, a
    /// number outside its range or not finite, an index below 0 or not finite. The validator reports it as
    /// `.badGeometry`.
    func isBad(_ value: PropertyValue) -> Bool {
        switch (type, value) {
        case (.fraction, .number(let amount)): !(amount >= 0 && amount <= 1)
        case (.number(let range, _), .number(let amount)): !(amount.isFinite && range.contains(amount))
        case (.index, .number(let amount)): !(amount.isFinite && amount >= 0)
        default: false
        }
    }
}
