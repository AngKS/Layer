import Foundation

// A property's value from words and as words, as the outline, look words and voice read and write it (plan 4, calls 6
// and 7): a list written and split at " / ", an item `Title (symbol)`, a number as `NumberWords` writes it.

extension PropertySpec {
    /// The value `words` give: as written for text and symbol; split as a list (`parts(of:)`) for texts; items each `Title (symbol)`, a
    /// missing symbol kept by title from `old`, else `TabSymbols.guess`, else "circle"; a number read by
    /// `NumberWords.number`. Kept by this spec's rule; nil when nothing is left. A bool, a shape and a picture aren't
    /// read from words here: look words set them.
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

    /// `value` as words: texts joined " / ", items "Title (symbol)" joined " / " (`listed`), numbers by `NumberWords`.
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

    /// A list's parts as words, joined " / ", as `parts(of:)` reads them back: a part alone holding a slash of its own
    /// ("N/A") is followed by " /", so that it isn't read as a list written with bare slashes.
    private static func listed(_ parts: [String]) -> String {
        let joined = parts.joined(separator: " / ")
        return parts.count == 1 && joined.contains("/") ? joined + " /" : joined
    }

    /// Words split into a list's parts, each trimmed, empty ones dropped. A list is written " / ": where the words have a
    /// slash with a space, the start or the end beside it, they are split only at those, and a slash between two other
    /// characters is a part's own ("N/A", "Day/Night"). Words with none, only bare slashes, as a model may write
    /// "Day/Week/Month", are split at each.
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

    /// `Title (symbol)`, the brackets read only at the end. With no symbol, the symbol of the item in `old` with the same
    /// title, else the guess for its title, else `TabSymbols.fallback`.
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

/// Numbers as words: written to at most three decimals with no trailing zeros, read with `%` as a hundredth.
enum NumberWords {
    /// "2", "2.5", "0.333"; at most 3 decimals, no trailing zeros. "0" for one that isn't finite.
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

    /// "3", "2.5", "-1"; "40%" is 0.4; nil for one that isn't a finite number.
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

/// The SF Symbol a tab of a common title usually has (call 6).
enum TabSymbols {
    static let fallback = "circle"

    /// Titles, lower-cased, and their symbols.
    static let table: [String: String] = [
        "home": "house", "search": "magnifyingglass", "explore": "safari", "profile": "person", "me": "person",
        "account": "person.crop.circle", "settings": "gearshape", "inbox": "tray", "messages": "message",
        "chat": "bubble.left", "notifications": "bell", "activity": "bell", "favourites": "heart", "favorites": "heart",
        "saved": "bookmark", "library": "books.vertical", "cart": "cart", "shop": "bag", "feed": "newspaper",
        "news": "newspaper", "map": "map", "calendar": "calendar", "photos": "photo", "music": "music.note",
    ]

    /// The symbol for `title`, trimmed and lower-cased; nil for a title not in the table.
    static func guess(_ title: String) -> String? {
        table[title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }
}
