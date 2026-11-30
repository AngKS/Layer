import Foundation

// What a property's value is kept as, and when it is bad: the rules the validator holds every held value to, and that
// look words and the Format panel set values by.

extension PropertySpec {
    /// `value` brought into this property's rule; nil when it can't be: the wrong case, a fraction that isn't finite, a
    /// choice word not among its words. A fraction is clamped to 0...1.
    func kept(_ value: PropertyValue) -> PropertyValue? {
        switch (type, value) {
        case (.text, .text), (.symbol, .text), (.bool, .bool), (.shape, .shape), (.image, .image):
            return value
        case (.fraction, .number(let amount)):
            return amount.isFinite ? .number(min(max(amount, 0), 1)) : nil
        case (.choice(let words), .text(let word)):
            return words.contains(word) ? value : nil
        case (.text, _), (.symbol, _), (.bool, _), (.shape, _), (.image, _), (.fraction, _), (.choice, _):
            return nil
        }
    }

    /// Whether `value` is a number outside this property's rule: a fraction that isn't finite or is outside 0...1. The
    /// validator reports it as `.badGeometry`.
    func isBad(_ value: PropertyValue) -> Bool {
        switch (type, value) {
        case (.fraction, .number(let amount)): !(amount >= 0 && amount <= 1)
        default: false
        }
    }
}
