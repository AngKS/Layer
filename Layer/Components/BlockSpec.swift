import CoreGraphics
import Foundation

struct BlockSpec: Sendable {
    var id: String
    var name: String
    var symbol: String
    var writtenNames: [String]
    var modelDescription: String
    var exposure: Exposure
    var screenRule: String?
    var library: LibraryEntry
    var properties: [BlockProperty]
    var standsOnTheScreen = false
    var repeats = BlockRepeats()
    var template: @Sendable (LayerNode.Content, DesignTokens) -> LayerNode
}

struct BlockRepeats: Sendable {
    var holder: ElementKind?
    var item: ElementKind?
}

struct BlockProperty: Sendable {
    var spec: PropertySpec
    var isLive = false
    var units: [String] = []
    var takesABareNumber = false
    var reads: BlockReading?
}

enum BlockReading: Sendable {
    case gridColumns
    case childCount
}

extension BlockSpec {
    var mark: String { BlockSpec.markPrefix + id }

    static let markPrefix = "block."

    var a2uiComponent: String { "Layer" + id.prefix(1).uppercased() + id.dropFirst() }

    var propertySpecs: [PropertySpec] { properties.map(\.spec) }

    func property(_ key: PropertyKey) -> BlockProperty? {
        properties.first { $0.spec.key == key }
    }

    var liveProperties: [BlockProperty] { properties.filter(\.isLive) }

    func value(_ key: PropertyKey, in values: LayerNode.Content) -> PropertyValue? {
        guard let spec = property(key)?.spec else { return values[key] }
        return values.value(of: spec)
    }

    func count(_ key: PropertyKey, in values: LayerNode.Content) -> Int {
        guard case .number(let amount)? = value(key, in: values), amount.isFinite else { return 0 }
        return Int(amount.rounded())
    }

    func isOn(_ key: PropertyKey, in values: LayerNode.Content) -> Bool {
        value(key, in: values) == .bool(true)
    }

    func words(_ key: PropertyKey, in values: LayerNode.Content) -> String {
        if case .text(let words)? = value(key, in: values) { words } else { "" }
    }

    func values(fromLook words: [String]) -> [PropertyKey: PropertyValue] {
        values(fromLook: words, among: Set(properties.map(\.spec.key))).values
    }

    func values(fromLook words: [String], among keys: Set<PropertyKey>)
        -> (values: [PropertyKey: PropertyValue], rest: [String]) {
        var asked: [PropertyKey: PropertyValue] = [:]
        var rest: [String] = []
        for word in words.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where !word.isEmpty {
            if let (key, value) = self.value(fromWord: word), keys.contains(key) { asked[key] = value } else { rest.append(word) }
        }
        return (asked, rest)
    }

    func lookWords(for values: LayerNode.Content) -> [String] {
        properties.compactMap { property in
            let spec = property.spec
            guard let value = values.value(of: spec) else { return nil }
            if !property.isLive, value == spec.defaultValue { return nil }
            return words(for: value, of: property)
        }
    }

    func word(for key: PropertyKey, in values: LayerNode.Content) -> String? {
        guard let property = property(key), let value = values.value(of: property.spec) else { return nil }
        return words(for: value, of: property)
    }

    private func words(for value: PropertyValue, of property: BlockProperty) -> String? {
        let spec = property.spec
        switch (spec.outline, value) {
        case (.lookWords(let values), _):
            return values.first { $0.value == value }?.words.first
        case (_, .number(let amount)):
            let number = NumberWords.words(amount)
            return property.units.first.map { "\(number) \($0)" } ?? number
        case (_, .text(let words)):
            return "\(spec.spokenName) \(words)"
        default:
            return nil
        }
    }

    private func value(fromWord written: String) -> (PropertyKey, PropertyValue)? {
        let word = written.lowercased()
        for property in properties {
            let spec = property.spec
            switch spec.outline {
            case .lookWords(let values):
                if let match = values.first(where: { $0.words.contains(word) }), let kept = spec.kept(match.value) {
                    return (spec.key, kept)
                }
            default:
                break
            }
            switch spec.type {
            case .number:
                let parts = word.split(separator: " ", maxSplits: 1).map(String.init)
                guard let first = parts.first, let amount = NumberWords.number(first) else { continue }
                let unit = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
                let fits = unit.isEmpty
                    ? property.takesABareNumber && !first.hasSuffix("%") && amount == amount.rounded()
                    : property.units.contains(unit)
                if fits, let kept = spec.kept(.number(amount.rounded())) { return (spec.key, kept) }
            case .symbol, .text:
                let prefix = spec.spokenName + " "
                guard word.hasPrefix(prefix) else { continue }
                let rest = String(written.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty, let kept = spec.kept(.text(rest)) { return (spec.key, kept) }
            default:
                continue
            }
        }
        return nil
    }
}

extension Catalogue {
    static let blocks: [BlockSpec] = [imageGallery, profileHeader, listSection, statRow, emptyState, bottomActionBar,
                                      searchHeader, carousel, hero, featureList]

    static func block(named name: String) -> BlockSpec? {
        let word = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return blocks.first { $0.writtenNames.contains(word) }
    }

    static func block(id: String) -> BlockSpec? {
        blocks.first { $0.id == id }
    }

    static func block(markedBy key: String) -> BlockSpec? {
        var step = key.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? key
        guard step.hasPrefix(BlockSpec.markPrefix) else { return nil }
        if let colon = step.lastIndex(of: ":"), step[step.index(after: colon)...].allSatisfy(\.isNumber) {
            step = String(step[..<colon])
        }
        return block(id: String(step.dropFirst(BlockSpec.markPrefix.count)))
    }

    static func writtenBlockNames(exposedTo audience: Exposure) -> [String] {
        blocks(exposedTo: audience).map { $0.writtenNames[0] }
    }

    static func blocks(exposedTo audience: Exposure) -> [BlockSpec] {
        blocks.filter { $0.exposure.isSuperset(of: audience) }
    }
}
