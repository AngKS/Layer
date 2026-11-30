import Foundation
import Testing
import UIKit
@testable import Layer

// The four property types plan 4 adds (Task 1): lists of words, lists of titled symbols, numbers within a range or
// between two other properties, and a position in a list. Each is a flat key in `content.others` with its rule and its
// words. Specs are built here, as no kind uses them yet.

private enum Specs {
    static let segments = PropertySpec.texts(.segments, default: ["Day", "Week", "Month"], maximum: 3, label: "Segments",
                                             spokenName: "segments", outline: .notWritten)
    static let selection = PropertySpec.selection(into: .segments, label: "Selected", spokenName: "selection",
                                                  outline: .notWritten)
    static let items = PropertySpec.items(default: [PropertyItem(title: "Home", symbol: "house")], maximum: 5,
                                          label: "Tabs", spokenName: "tabs", outline: .notWritten)
    static let ranged = PropertySpec.number("level", default: 5, range: 0...10, step: 1, label: "Level", spokenName: "level",
                                            outline: .notWritten)
    static let index = PropertySpec.selection(into: .segments, label: "Selected", spokenName: "selection",
                                              outline: .notWritten)
    static let value = PropertySpec.number(.value, default: 0, step: 1, label: "Value", spokenName: "value",
                                           outline: .notWritten, within: NumberBounds(lower: .minimum, upper: .maximum))
    static let minimum = PropertySpec.number(.minimum, default: 0, step: 1, label: "Minimum", spokenName: "minimum",
                                             outline: .notWritten)
    static let maximum = PropertySpec.number(.maximum, default: 100, step: 1, label: "Maximum", spokenName: "maximum",
                                             outline: .notWritten)
    static let numbers = [value, minimum, maximum]
    static let list = [segments, selection]
}

/// Content read from and written to JSON by the property coding, with `types`.
private struct Coded: Codable {
    static let types: [PropertyKey: PropertyType] = [
        "segments": .texts(maximum: 5), "items": .items(maximum: 5), "selection": .index(into: "segments"),
        "maximum": .number(range: -1e6...1e6, step: 1),
    ]
    var content: LayerNode.Content

    init(from decoder: any Decoder) throws {
        content = try LayerNode.Content(properties: decoder, types: Self.types)
    }

    func encode(to encoder: any Encoder) throws {
        try content.encodeProperties(to: encoder)
    }
}

@Suite struct PropertyTypeTests {
    @Test func aListIsTrimmedCutAndNeverEmpty() {
        let spec = Specs.segments
        #expect(spec.kept(.texts([" Day ", "", "Week", "Month", "Year"])) == .texts(["Day", "Week", "Month"]))
        #expect(spec.kept(.texts([])) == nil)
        #expect(spec.kept(.texts(["  "])) == nil)
        #expect(spec.kept(.text("Day")) == nil)
        #expect(!spec.isBad(.texts(["A", "B", "C", "D"])))
    }

    @Test func anItemKeepsATitleAndASymbol() {
        let kept = Specs.items.kept(.items([
            PropertyItem(title: "Home", symbol: "house"), PropertyItem(title: "", symbol: "star"),
            PropertyItem(title: " Me ", symbol: ""),
        ]))
        #expect(kept == .items([PropertyItem(title: "Home", symbol: "house"), PropertyItem(title: "Me", symbol: "circle")]))
        #expect(Specs.items.kept(.items([])) == nil)
    }

    @Test func aNumberIsKeptInItsRange() {
        let spec = Specs.ranged
        #expect(spec.kept(.number(12)) == .number(10))
        #expect(spec.kept(.number(-3)) == .number(0))
        #expect(spec.kept(.number(.nan)) == nil)
        #expect(spec.kept(.number(.infinity)) == nil)
        #expect(spec.isBad(.number(12)))
        #expect(spec.isBad(.number(.nan)))
        #expect(!spec.isBad(.number(5)))
    }

    @Test func anIndexIsAWholeNumberFromNone() {
        let spec = Specs.index
        #expect(spec.kept(.number(2.6)) == .number(3))
        #expect(spec.kept(.number(-1)) == .number(0))
        #expect(spec.kept(.number(.nan)) == nil)
        #expect(spec.isBad(.number(-1)))
        #expect(!spec.isBad(.number(2)))
    }

    @Test func anIndexIsKeptWithinItsList() {
        var content = LayerNode.Content()
        content[.segments] = .texts(["A", "B"])
        content[.selection] = .number(5)
        content.keepToEachOther(Specs.list)
        #expect(content[.selection] == .number(1))

        var bare = LayerNode.Content()
        bare[.selection] = .number(7)
        bare.keepToEachOther(Specs.list)
        #expect(bare[.selection] == .number(2))
    }

    @Test func aNumberAndItsBoundsAreKeptInOrder() {
        var content = LayerNode.Content()
        content[.minimum] = .number(10)
        content[.maximum] = .number(0)
        content[.value] = .number(50)
        content.keepToEachOther(Specs.numbers)
        #expect(content[.minimum] == .number(0))
        #expect(content[.maximum] == .number(10))
        #expect(content[.value] == .number(10))

        content[.value] = .number(.nan)
        content.keepToEachOther(Specs.numbers)
        #expect(content[.value] == nil)
        #expect(content.value(of: Specs.value) == .number(0))
    }

    @Test func settingABoundPastTheOtherMovesTheOther() {
        var content = LayerNode.Content()
        content[.minimum] = .number(0)
        content[.maximum] = .number(10)
        let raised = content.set(.minimum, to: .number(20), among: Specs.numbers)
        #expect(raised)
        #expect(content[.minimum] == .number(20))
        #expect(content[.maximum] == .number(20))
        let lowered = content.set(.maximum, to: .number(5), among: Specs.numbers)
        #expect(lowered)
        #expect(content[.maximum] == .number(5))
        #expect(content[.minimum] == .number(5))
    }

    @Test func aWordIsResolvedToItsIndex() {
        var content = LayerNode.Content()
        let chosen = content.set(.selection, to: .text("week"), among: Specs.list)
        #expect(chosen)
        #expect(content[.selection] == .number(1))
        let before = content
        let notAWord = content.set(.selection, to: .text("Year"), among: Specs.list)
        #expect(!notAWord)
        #expect(content == before)
        let notAKey = content.set("nothing", to: .number(1), among: Specs.list)
        #expect(!notAKey)
    }

    @Test func listWordsAreReadTolerantly() {
        let segments = Specs.segments
        #expect(segments.value(fromWords: "Day/ Week //  Month /", replacing: nil) == .texts(["Day", "Week", "Month"]))
        #expect(segments.value(fromWords: "Day, Week", replacing: nil) == .texts(["Day, Week"]))
        #expect(segments.value(fromWords: "", replacing: nil) == nil)
        #expect(Specs.items.value(fromWords: "Home (house) / Search / A (b) c (d)", replacing: nil) == .items([
            PropertyItem(title: "Home", symbol: "house"), PropertyItem(title: "Search", symbol: "magnifyingglass"),
            PropertyItem(title: "A (b) c", symbol: "d"),
        ]))
    }

    /// A word with a slash of its own ("N/A", "Day/Night"), as the list editors take one, comes back whole from the
    /// words a list is written as: a list is split at the spaced " / " it is written with, and a word alone with a bare
    /// slash is written with one after it. One written with bare slashes only, as a model may write "Day/Week/Month",
    /// is still split at each.
    @Test func aWordWithASlashOfItsOwnComesBackWhole() throws {
        let segments = Specs.segments
        for list in [["Yes", "No", "N/A"], ["Day/Night", "Auto"], ["N/A"], ["Day/Night"], ["a/b/c", "d"]] {
            let words = segments.words(for: .texts(list))
            #expect(segments.value(fromWords: words, replacing: nil) == .texts(list), "\(words)")
        }
        #expect(segments.words(for: .texts(["Yes", "N/A"])) == "Yes / N/A")
        #expect(segments.words(for: .texts(["N/A"])) == "N/A /")
        #expect(segments.value(fromWords: "Day/Week/Month", replacing: nil) == .texts(["Day", "Week", "Month"]))
        #expect(segments.value(fromWords: "Day / Week / Month", replacing: nil) == .texts(["Day", "Week", "Month"]))
        #expect(segments.value(fromWords: "Day/ Week/ Month", replacing: nil) == .texts(["Day", "Week", "Month"]))
        for items in [[PropertyItem(title: "N/A", symbol: "circle"), PropertyItem(title: "Day/Night", symbol: "moon")],
                      [PropertyItem(title: "On/Off", symbol: "power")]] {
            let words = Specs.items.words(for: .items(items))
            #expect(Specs.items.value(fromWords: words, replacing: nil) == .items(items), "\(words)")
        }
        #expect(Specs.items.value(fromWords: "Home/Search", replacing: nil)
            == .items([PropertyItem(title: "Home", symbol: "house"), PropertyItem(title: "Search", symbol: "magnifyingglass")]))

        // Through a node's words, as the outline and the canvas picture write and read them.
        var control = LayerNode.standard(.segmentedControl)
        let set = control.set(.segments, to: .texts(["Yes", "No", "N/A"]))
        #expect(set)
        var read = LayerNode.standard(.segmentedControl)
        let readBack = read.setWords(control.writtenWords)
        #expect(readBack)
        #expect(read.content[.segments] == .texts(["Yes", "No", "N/A"]), "\(control.writtenWords)")
    }

    @Test func anItemWithoutASymbolKeepsOrGuessesOne() {
        let old = PropertyValue.items([PropertyItem(title: "Home", symbol: "house"),
                                       PropertyItem(title: "Saved", symbol: "bookmark.fill")])
        #expect(Specs.items.value(fromWords: "Saved / Settings / Wallet", replacing: old) == .items([
            PropertyItem(title: "Saved", symbol: "bookmark.fill"), PropertyItem(title: "Settings", symbol: "gearshape"),
            PropertyItem(title: "Wallet", symbol: "circle"),
        ]))
    }

    @Test func valuesAreWrittenAsWords() {
        #expect(Specs.segments.words(for: .texts(["Day", "Week"])) == "Day / Week")
        #expect(Specs.items.words(for: .items([PropertyItem(title: "Home", symbol: "house"),
                                               PropertyItem(title: "Search", symbol: "magnifyingglass")]))
            == "Home (house) / Search (magnifyingglass)")
        #expect(NumberWords.words(2) == "2")
        #expect(NumberWords.words(2.5) == "2.5")
        #expect(NumberWords.words(1.0 / 3) == "0.333")
        #expect(NumberWords.words(-0.0) == "0")
        #expect(NumberWords.words(1e6) == "1000000")
        #expect(NumberWords.number("3") == 3)
        #expect(NumberWords.number("2.5") == 2.5)
        #expect(NumberWords.number("-1") == -1)
        #expect(NumberWords.number("40%") == 0.4)
        #expect(NumberWords.number("nan") == nil)
        #expect(NumberWords.number("lots") == nil)
    }

    @Test func theNewValuesAreFlatKeys() throws {
        let json = #"{"items":[{"symbol":"house","title":"Home"}],"maximum":10,"segments":["Day","Week"],"selection":1}"#
        let coded = try JSONDecoder().decode(Coded.self, from: Data(json.utf8))
        #expect(coded.content.others == [
            .items: .items([PropertyItem(title: "Home", symbol: "house")]), .maximum: .number(10),
            .segments: .texts(["Day", "Week"]), .selection: .number(1),
        ])
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(decoding: try encoder.encode(coded), as: UTF8.self) == json)
    }

    @Test func aValueOfTheWrongShapeIsntRead() {
        #expect(throws: (any Error).self) { try JSONDecoder().decode(Coded.self, from: Data(#"{"segments":"Day"}"#.utf8)) }
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(Coded.self, from: Data(#"{"items":[{"symbol":"house"}]}"#.utf8))
        }
    }

    @Test func aKeyIsStoredAsItsTypeSays() {
        #expect(PropertyType.texts(maximum: 5).storage == .texts)
        #expect(PropertyType.items(maximum: 5).storage == .items)
        #expect(PropertyType.number(range: 0...1, step: nil).storage == .number)
        #expect(PropertyType.index(into: .segments).storage == .number)
        #expect(PropertyType.fraction.storage == .number)
        #expect(PropertyType.choice(["a"]).storage == .text)
        #expect(PropertyType.symbol.storage == .text)
    }

    @Test func aSpecCanBeDescribedForAModel() {
        #expect(Specs.segments.modelDescription == "")
        #expect(Specs.segments.described("The choices, in order").modelDescription == "The choices, in order")
        #expect(Specs.segments.within == nil)
        #expect(Specs.value.within == NumberBounds(lower: .minimum, upper: .maximum))
        #expect(PropertySpec.largestNumber == 1_000_000)
    }

    @Test func everyGuessedSymbolExists() {
        #expect(!TabSymbols.table.isEmpty)
        for symbol in Set(TabSymbols.table.values).union([TabSymbols.fallback]) {
            #expect(UIImage(systemName: symbol) != nil, Comment(rawValue: symbol))
        }
        #expect(TabSymbols.guess(" Home ") == "house")
        #expect(TabSymbols.guess("Wallet") == nil)
    }
}
