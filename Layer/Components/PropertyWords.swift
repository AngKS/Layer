import Foundation

extension PropertySpec {
    func value(fromWords words: String, replacing old: PropertyValue?) -> PropertyValue? {
        let value: PropertyValue?
        switch type {
        case .text, .symbol:
            value = words.isEmpty ? nil : .text(words)
        case .choice(let choices):
            let word = words.trimmingCharacters(in: .whitespacesAndNewlines)
            value = choices.first { $0.caseInsensitiveCompare(word) == .orderedSame }.map(PropertyValue.text)
        case .texts:
            value = .texts(Self.parts(of: words))
        case .items:
            let kept: [PropertyItem] = if case .items(let items)? = old { items } else { [] }
            value = .items(Self.parts(of: words).map { Self.item($0, keeping: kept) })
        case .fraction, .number, .index:
            value = NumberWords.number(words).map(PropertyValue.number)
        case .bool, .shape, .image:
            value = nil
        }
        return value.flatMap(kept)
    }

    func words(for value: PropertyValue) -> String {
        switch value {
        case .text(let words): words
        case .bool(let on): on ? "on" : "off"
        case .number(let amount): NumberWords.words(amount)
        case .shape(let kind): kind.rawValue
        case .image(let id): id.uuidString
        case .texts(let words): Self.listed(words)
        case .items(let items): Self.listed(items.map { "\($0.title) (\($0.symbol))" })
        }
    }

    private static func listed(_ parts: [String]) -> String {
        let joined = parts.joined(separator: " / ")
        return parts.count == 1 && joined.contains("/") ? joined + " /" : joined
    }

    private static func parts(of words: String) -> [String] {
        let characters = Array(words)
        func isOwn(_ index: Int) -> Bool {
            func isWord(_ at: Int) -> Bool {
                characters.indices.contains(at) && !characters[at].isWhitespace && characters[at] != "/"
            }
            return isWord(index - 1) && isWord(index + 1)
        }
        let slashes = characters.indices.filter { characters[$0] == "/" }
        let cuts = slashes.allSatisfy(isOwn) ? slashes : slashes.filter { !isOwn($0) }
        var parts: [String] = []
        var start = 0
        for cut in cuts {
            parts.append(String(characters[start..<cut]))
            start = cut + 1
        }
        parts.append(String(characters[start...]))
        return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    private static func item(_ part: String, keeping old: [PropertyItem]) -> PropertyItem {
        if part.hasSuffix(")"), let open = part.lastIndex(of: "(") {
            let symbol = part[part.index(after: open)..<part.index(before: part.endIndex)]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let title = part[..<open].trimmingCharacters(in: .whitespacesAndNewlines)
            if !symbol.isEmpty { return PropertyItem(title: title, symbol: symbol) }
            return item(title, keeping: old)
        }
        let symbol = old.first { $0.title.caseInsensitiveCompare(part) == .orderedSame }?.symbol
            ?? TabSymbols.guess(part) ?? TabSymbols.fallback
        return PropertyItem(title: part, symbol: symbol)
    }
}

enum NumberWords {
    static func words(_ number: Double) -> String {
        guard number.isFinite else { return "0" }
        let rounded = (number * 1000).rounded() / 1000
        if rounded == 0 { return "0" }
        if rounded == rounded.rounded(), abs(rounded) < 1e15 { return String(Int64(rounded)) }
        var written = String(format: "%.3f", rounded)
        while written.hasSuffix("0") { written.removeLast() }
        if written.hasSuffix(".") { written.removeLast() }
        return written
    }

    static func number(_ word: String) -> Double? {
        var word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        var scale = 1.0
        if word.hasSuffix("%") {
            word.removeLast()
            word = word.trimmingCharacters(in: .whitespaces)
            scale = 0.01
        }
        guard let number = Double(word), number.isFinite else { return nil }
        return number * scale
    }
}

enum TabSymbols {
    static let fallback = "circle"

    static let table: [String: String] = [
        "home": "house", "search": "magnifyingglass", "explore": "safari", "profile": "person", "me": "person",
        "account": "person.crop.circle", "settings": "gearshape", "inbox": "tray", "messages": "message",
        "chat": "bubble.left", "notifications": "bell", "activity": "bell", "favourites": "heart", "favorites": "heart",
        "saved": "bookmark", "library": "books.vertical", "cart": "cart", "shop": "bag", "feed": "newspaper",
        "news": "newspaper", "map": "map", "calendar": "calendar", "photos": "photo", "music": "music.note",
    ]

    static func guess(_ title: String) -> String? {
        table[title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }
}
