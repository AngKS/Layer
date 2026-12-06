import Foundation

extension PropertySpec {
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

    func isBad(_ value: PropertyValue) -> Bool {
        switch (type, value) {
        case (.fraction, .number(let amount)): !(amount >= 0 && amount <= 1)
        case (.number(let range, _), .number(let amount)): !(amount.isFinite && range.contains(amount))
        case (.index, .number(let amount)): !(amount.isFinite && amount >= 0)
        default: false
        }
    }
}
