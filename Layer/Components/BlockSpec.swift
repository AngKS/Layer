import CoreGraphics
import Foundation

/// What Layer knows about one block (spec §7): a named composition of catalogue kinds, such as an image gallery, that
/// every surface can place in one step. Placing one puts down an ordinary container of ordinary leaves, marked
/// `source = .template` with key `block.<id>`, holding the block's properties among its content as flat keys. Nothing
/// it places is locked: each leaf can be edited, moved and ungrouped as any other.
///
/// Each block has one file in `Components/Blocks/`, its entry (`Catalogue.<block>`), and its line in `Catalogue.blocks`.
struct BlockSpec: Sendable {
    /// Its stable name: the mark on what it places is `block.<id>`, and A2UI writes it as `block`. Never changes.
    var id: String
    /// What the Layers panel and the Library call it.
    var name: String
    /// The SF Symbol that stands for it in lists.
    var symbol: String
    /// The words people and models use for it: an outline line, `addElement`'s kind and the canvas picture. The first
    /// is the one written. No word is a kind's written name.
    var writtenNames: [String]
    /// What a model is told it is.
    var modelDescription: String
    /// The prompts and voices that name it. Siri never does (spec §12).
    var exposure: Exposure
    /// When a screen fits it, as the screen prompts told it give it among their rules (spec §10): `a gallery is an
    /// image gallery`. Nil: none.
    var screenRule: String? = nil
    /// Its place in the Library's Blocks section.
    var library: LibraryEntry
    /// What it holds, in the order they are shown and written.
    var properties: [BlockProperty]
    /// Whether it is a screen's own child wherever it is put: an empty state takes the room left on the screen, and a
    /// bottom action bar pins itself to the bottom, which only a screen root's own child can be.
    var standsOnTheScreen = false
    /// Where the things its count repeats are, and what one is: by default each child of its container (a gallery's
    /// images, a stat row's stats).
    var repeats = BlockRepeats()
    /// What it places for these values (only those held: the rest read as their defaults) and the design's tokens:
    /// a container marked as this block, holding catalogue kinds only.
    var template: @Sendable (LayerNode.Content, DesignTokens) -> LayerNode
}

/// Where a block's repeated things are, and what one is (`BlockSpec.repeats`): what its count adds and takes away, and
/// what `BlockReading.childCount` counts.
struct BlockRepeats: Sendable {
    /// The kind of the container's first child that holds them (a list section's card); nil for the container itself.
    var holder: ElementKind? = nil
    /// The kind of each (a list section's row), which goes with whatever comes before it since the last (its divider);
    /// nil for any child, each one by itself.
    var item: ElementKind? = nil
}

/// One of a block's properties.
struct BlockProperty: Sendable {
    var spec: PropertySpec
    /// Whether it can be changed after the block is placed (spec §7). The rest are set when it is placed.
    var isLive = false
    /// For a number, the words after it that say it is this one: `3 columns`. The first is the one written.
    var units: [String] = []
    /// For a number, whether one on its own is this one: a gallery's `6`.
    var takesABareNumber = false
    /// What it reads as in the container the block placed, which it follows however that changes
    /// (`LayerNode.keepBlockValues`); nil for one that is only set.
    var reads: BlockReading? = nil
}

/// What in a block's container a property follows.
enum BlockReading: Sendable {
    /// Its grid's columns, while it is a grid.
    case gridColumns
    /// How many of its repeated things it holds (`BlockSpec.repeats`): a gallery's images, a list section's rows.
    case childCount
}

extension BlockSpec {
    /// The mark on the container it places: `block.<id>`.
    var mark: String { BlockSpec.markPrefix + id }

    static let markPrefix = "block."

    /// Its properties' specs, in order.
    var propertySpecs: [PropertySpec] { properties.map(\.spec) }

    func property(_ key: PropertyKey) -> BlockProperty? {
        properties.first { $0.spec.key == key }
    }

    /// Its live properties, in order.
    var liveProperties: [BlockProperty] { properties.filter(\.isLive) }

    // MARK: Reading values

    /// What `key` reads as in `values`: held, else its default.
    func value(_ key: PropertyKey, in values: LayerNode.Content) -> PropertyValue? {
        guard let spec = property(key)?.spec else { return values[key] }
        return values.value(of: spec)
    }

    /// A number property as a whole number, kept by its rule; 0 for none.
    func count(_ key: PropertyKey, in values: LayerNode.Content) -> Int {
        guard case .number(let amount)? = value(key, in: values), amount.isFinite else { return 0 }
        return Int(amount.rounded())
    }

    /// A bool property; false for none.
    func isOn(_ key: PropertyKey, in values: LayerNode.Content) -> Bool {
        value(key, in: values) == .bool(true)
    }

    /// A text, symbol or choice property's words; "" for none.
    func words(_ key: PropertyKey, in values: LayerNode.Content) -> String {
        if case .text(let words)? = value(key, in: values) { words } else { "" }
    }

    // MARK: Words

    /// The property values look words ask for, each kept by its rule: `3 columns`, `6`, `no actions`, `square`,
    /// `symbol magnifyingglass`. Words this block has no property for are passed over. A later word wins.
    func values(fromLook words: [String]) -> [PropertyKey: PropertyValue] {
        values(fromLook: words, among: Set(properties.map(\.spec.key))).values
    }

    /// The values look words ask for of `keys` (`values(fromLook:)`), and the words that ask for none of them, trimmed,
    /// in order: `blue, 4 columns` with a gallery's live properties is its columns, and `blue` left for the look.
    func values(fromLook words: [String], among keys: Set<PropertyKey>)
        -> (values: [PropertyKey: PropertyValue], rest: [String]) {
        var asked: [PropertyKey: PropertyValue] = [:]
        var rest: [String] = []
        for word in words.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where !word.isEmpty {
            if let (key, value) = self.value(fromWord: word), keys.contains(key) { asked[key] = value } else { rest.append(word) }
        }
        return (asked, rest)
    }

    /// The look words that give `values` back: each live property always, the others when they aren't the default.
    func lookWords(for values: LayerNode.Content) -> [String] {
        properties.compactMap { property in
            let spec = property.spec
            guard let value = values.value(of: spec) else { return nil }
            if !property.isLive, value == spec.defaultValue { return nil }
            return words(for: value, of: property)
        }
    }

    /// The look word that gives `key`'s value in `values` back: `4 columns`, `8 images`, `no actions`.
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
                // A number on its own is a count only when it is a whole one: "0.5" or "50%" is some other look.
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
    /// Every block, in the order the Library lists them and models are told them. Adding one is its file in `Blocks/`
    /// and its line here.
    static let blocks: [BlockSpec] = [imageGallery, profileHeader, listSection, statRow, emptyState, bottomActionBar]

    /// The block one of whose written names is `name`, ignoring case and the spaces round it.
    static func block(named name: String) -> BlockSpec? {
        let word = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return blocks.first { $0.writtenNames.contains(word) }
    }

    /// The block with this id.
    static func block(id: String) -> BlockSpec? {
        blocks.first { $0.id == id }
    }

    /// The block a source key marks: `block.<id>`, or as the last step of a path a generated or imported tree keys its
    /// nodes by (`…/block.<id>:<ordinal>`). Nil for any other key.
    static func block(markedBy key: String) -> BlockSpec? {
        var step = key.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? key
        guard step.hasPrefix(BlockSpec.markPrefix) else { return nil }
        if let colon = step.lastIndex(of: ":"), step[step.index(after: colon)...].allSatisfy(\.isNumber) {
            step = String(step[..<colon])
        }
        return block(id: String(step.dropFirst(BlockSpec.markPrefix.count)))
    }

    /// The first written name of each block told to `audience`, in `blocks` order.
    static func writtenBlockNames(exposedTo audience: Exposure) -> [String] {
        blocks(exposedTo: audience).map { $0.writtenNames[0] }
    }

    /// The blocks told to `audience`, in `blocks` order.
    static func blocks(exposedTo audience: Exposure) -> [BlockSpec] {
        blocks.filter { $0.exposure.isSuperset(of: audience) }
    }
}
