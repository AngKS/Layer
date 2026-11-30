import CoreGraphics
import Foundation

/// What look words in brackets ask for: `[blue, bold, 18pt, radius 12]`. A field that is
/// nil was not asked for, and applying a look leaves it alone.
struct Look: Equatable, Sendable {
    enum Width: Sendable { case fill, fit }

    var width: Width?
    var tint: RGBColor?
    var textColor: RGBColor?
    var fontSize: CGFloat?
    var fontWeight: FontWeightChoice?
    var cornerRadius: CGFloat?
    var alignment: TextAlignmentChoice?
    var hasShadow: Bool?
    var borderColor: RGBColor?
    var borderWidth: CGFloat?
    var opacity: Double?
    /// Pin to the bottom (true) or unpin (false), as the words asked; nil when they didn't. Applied to the node itself
    /// (`node.pin`), never to what a group holds; the rules keep it only on a screen root's own child.
    var pinned: Bool?
    /// The property values the words asked for, by key: a property's own words (`off`) and a percentage. Applied only
    /// to a node whose kind has the property, written in that form (`LayerNode.set(_:to:)`).
    var properties: [PropertyKey: PropertyValue] = [:]
    /// Values read by a pattern (`selected Week`), applied only to a kind whose property is written in that pattern's
    /// form (call 7). A list's choice is held as its word, which the kind finds in its own list.
    var named: [PropertyKey: PropertyValue] = [:]

    /// For toggles, checkboxes, radio buttons and shapes.
    var isOn: Bool? {
        get { if case .bool(let on)? = properties[.isOn] { on } else { nil } }
        set { properties[.isOn] = newValue.map(PropertyValue.bool) }
    }

    /// For progress bars, from 0 to 1.
    var value: Double? {
        get { if case .number(let amount)? = properties[.value] { amount } else { nil } }
        set { properties[.value] = newValue.map(PropertyValue.number) }
    }

    var buttonLook: ButtonLook? {
        get { if case .text(let word)? = properties[.buttonLook] { ButtonLook(rawValue: word) } else { nil } }
        set { properties[.buttonLook] = newValue.map { .text($0.rawValue) } }
    }

    /// Gives a node this look, leaving what the look doesn't say alone. A property is set only on a kind that has it,
    /// kept by its rule.
    func apply(to node: inout LayerNode) {
        switch width {
        case .fill?: node.width = LayerNode.Sizing(.fill(weight: 1))
        case .fit?: node.width = LayerNode.Sizing(.fit)
        case nil: break
        }
        if let tint { node.style.tint = tint }
        if let textColor { node.style.textColor = textColor }
        if let fontSize { node.style.fontSize = fontSize }
        if let fontWeight { node.style.fontWeight = fontWeight }
        if let cornerRadius { node.style.cornerRadius = cornerRadius }
        if let alignment { node.style.textAlignment = alignment }
        let spec = node.kind.spec
        for (key, value) in properties where spec.property(key).map({ !$0.outline.isPattern }) == true {
            node.set(key, to: value)
        }
        for key in Self.patternOrder(Array(named.keys), among: spec.properties)
        where spec.property(key)?.outline.isPattern == true {
            node.set(key, to: named[key])
        }
        if let hasShadow { node.style.hasShadow = hasShadow }
        if let borderColor {
            node.style.borderColor = borderColor
            if (node.style.borderWidth ?? 0) == 0 { node.style.borderWidth = borderWidth ?? 1 }
        }
        if let borderWidth { node.style.borderWidth = borderWidth > 0 ? borderWidth : nil }
        if let opacity { node.style.opacity = opacity >= 0.995 ? nil : min(max(opacity, 0), 1) }
        if let pinned { node.pin = pinned ? .bottom : nil }
    }

    /// The order pattern values are set in among `specs` (call 7): bounds before what they bound, the lower first, then
    /// lists before the rest, so a choice is found in the list the same look gives (`options A / B, selected B`),
    /// whatever their keys; each rank by key.
    static func patternOrder(_ keys: [PropertyKey], among specs: [PropertySpec]) -> [PropertyKey] {
        func rank(_ key: PropertyKey) -> Int {
            let spec = specs.first { $0.key == key }
            switch spec?.outline {
            case .from?: return 0
            case .to?: return 1
            default: break
            }
            switch spec?.type.storage {
            case .texts?, .items?: return 2
            default: return 3
            }
        }
        return keys.sorted { (rank($0), $0) < (rank($1), $1) }
    }

    /// One field of a look, named apart so that voice can tell which parts of a thing a restyle changes
    /// (`VoiceToolbox.Property`).
    enum Part: Hashable, Sendable {
        case width, tint, textColor, fontSize, fontWeight, cornerRadius, alignment, hasShadow, borderColor, borderWidth,
             opacity, pin
        case property(PropertyKey)

        /// `parts` in the order voice says them: the style fields as ever, with the properties where the on or off
        /// setting, the value and the button style were, the seven in `PropertyKey.slots` order and then by key, and the
        /// pin last.
        static func ordered(_ parts: Set<Part>) -> [Part] {
            let before: [Part] = [.width, .tint, .textColor, .fontSize, .fontWeight, .cornerRadius, .alignment]
            let after: [Part] = [.hasShadow, .borderColor, .borderWidth, .opacity, .pin]
            let keys = Set(parts.compactMap { part -> PropertyKey? in
                if case .property(let key) = part { key } else { nil }
            })
            let slots = PropertyKey.slots.filter(keys.contains)
            let others = keys.subtracting(PropertyKey.slots).sorted()
            return before.filter(parts.contains) + (slots + others).map(Part.property) + after.filter(parts.contains)
        }
    }

    /// The fields this look sets.
    var parts: Set<Part> {
        let fields: [(Part, Bool)] = [
            (.width, width != nil), (.tint, tint != nil), (.textColor, textColor != nil), (.fontSize, fontSize != nil),
            (.fontWeight, fontWeight != nil), (.cornerRadius, cornerRadius != nil), (.alignment, alignment != nil),
            (.hasShadow, hasShadow != nil), (.borderColor, borderColor != nil), (.borderWidth, borderWidth != nil),
            (.opacity, opacity != nil), (.pin, pinned != nil),
        ]
        return Set(fields.filter(\.1).map(\.0)).union(properties.keys.map(Part.property)).union(named.keys.map(Part.property))
    }

    /// This look with `parts` not set, so that applying it leaves them as they are.
    func without(_ parts: Set<Part>) -> Look {
        var look = self
        for part in parts {
            switch part {
            case .width: look.width = nil
            case .tint: look.tint = nil
            case .textColor: look.textColor = nil
            case .fontSize: look.fontSize = nil
            case .fontWeight: look.fontWeight = nil
            case .cornerRadius: look.cornerRadius = nil
            case .alignment: look.alignment = nil
            case .property(let key):
                look.properties[key] = nil
                look.named[key] = nil
            case .hasShadow: look.hasShadow = nil
            case .borderColor: look.borderColor = nil
            case .borderWidth: look.borderWidth = nil
            case .opacity: look.opacity = nil
            case .pin: look.pinned = nil
            }
        }
        return look
    }

    /// This look without the numbers a person may pick and a model may not (spec §14): a text size, a radius, a
    /// border width and an opacity, so the kind keeps its own and a border colour its default width. A property, such
    /// as a progress bar's value, is what the node shows, not how it looks, and stays, and so does a pin.
    var withoutNumbers: Look {
        var look = self
        look.fontSize = nil
        look.cornerRadius = nil
        look.borderWidth = nil
        look.opacity = nil
        return look
    }
}

/// The words people write in a look and for each kind: read by the outline, and by Siri's and voice's look
/// parameters.
enum LookWords {
    /// The words people use for each kind of element. No word belongs to two kinds.
    static let kindWords: [(words: [String], kind: ElementKind)] = ElementKind.allCases.map { ($0.spec.writtenNames, $0) }

    static func kind(named name: String) -> ElementKind? {
        let word = name.lowercased().trimmingCharacters(in: .whitespaces)
        return kindWords.first { $0.words.contains(word) }?.kind
    }

    /// Reads look words, such as `blue` (or `colour blue`), `bold`, `18pt`, `radius 12`, `text white`, `off`,
    /// `40%`, `bordered`, `centre`, `shadow`, `border red` or `opacity 50%`. A later word wins
    /// over an earlier one for the same field. Words it doesn't know are skipped, and so is a
    /// number that isn't one (`inf`, `nan`); one too large or too small for its field is brought
    /// into range: text from 1 to 1,000 points, a radius or border from 0 to 10,000.
    static func look(from words: [String]) -> Look {
        var look = Look()
        for written in words.map({ $0.trimmingCharacters(in: .whitespaces) }) where !written.isEmpty {
            let word = written.lowercased()
            if word == "fill" || word == "full width" {
                look.width = .fill
            } else if word == "fit" {
                look.width = .fit
            } else if let weight = FontWeightChoice(rawValue: word) {
                look.fontWeight = weight
            } else if let property = propertyWordTable[word] {
                look.properties[property.key] = property.value
            } else if ["left", "leading", "align left"].contains(word) {
                look.alignment = .leading
            } else if ["center", "centre", "centered", "centred", "align center", "align centre"].contains(word) {
                look.alignment = .center
            } else if ["right", "trailing", "align right"].contains(word) {
                look.alignment = .trailing
            } else if word == "shadow" {
                look.hasShadow = true
            } else if word == "no shadow" {
                look.hasShadow = false
            } else if pinWords.contains(word) {
                look.pinned = true
            } else if unpinWords.contains(word) {
                look.pinned = false
            } else if let amount = stripPrefix(word, ["opacity"]).flatMap(fraction) {
                look.opacity = amount
            } else if let border = stripPrefix(word, ["border", "outline"]) {
                if let width = Double(border.hasSuffix("pt") ? String(border.dropLast(2)) : border) {
                    if width.isFinite { look.borderWidth = CGFloat(min(max(width, 0), largestLength)) }
                } else if let colour = ColourWords.parse(border) {
                    look.borderColor = colour
                }
            } else if let read = pattern(written) {
                for (key, value) in read { look.named[key] = value }
            } else if word.hasSuffix("%"), let amount = fraction(word) {
                for key in percentKeys { look.properties[key] = .number(amount) }
            } else if word.hasSuffix("pt"), let size = Double(word.dropLast(2).trimmingCharacters(in: .whitespaces)) {
                if size.isFinite { look.fontSize = CGFloat(min(max(size, 1), largestText)) }
            } else if let radius = stripPrefix(word, ["radius", "corner", "corners"]).flatMap({ Double($0) }) {
                if radius.isFinite { look.cornerRadius = CGFloat(min(max(radius, 0), largestLength)) }
            } else if let colour = stripPrefix(word, ["text "]).flatMap(ColourWords.parse) {
                look.textColor = colour
            } else if let colour = stripPrefix(word, ["colour ", "color "]).flatMap(ColourWords.parse) {
                // As the canvas picture tells a fill (`CanvasPicture.look(of:)`), so what it tells reads back.
                look.tint = colour
            } else if let colour = ColourWords.parse(word) {
                look.tint = colour
            }
        }
        return look
    }

    // MARK: Patterns

    /// A look word that carries words or numbers, keeping their case: `selected Week`, `from 1 to 10` (the pair read in
    /// order), and `<name> <words>` for each `.named` name in the catalogue (`value 3`, `step 5`, `detail On`), each read
    /// by its property's type. Nil for any other, and for words its property can't read (`value lots`).
    private static func pattern(_ written: String) -> [(PropertyKey, PropertyValue)]? {
        if let rest = stripPrefix(written, ["selected "]), !rest.isEmpty {
            return [(.selection, .text(rest))]
        }
        if let (lower, upper) = bounds, let rest = stripPrefix(written, ["from "]) {
            let ends = rest.components(separatedBy: " to ")
            guard ends.count == 2, let a = NumberWords.number(ends[0]), let b = NumberWords.number(ends[1]) else { return nil }
            return [(lower, .number(min(a, b))), (upper, .number(max(a, b)))]
        }
        for (name, property) in namedProperties {
            guard let rest = stripPrefix(written, [name + " "]), !rest.isEmpty else { continue }
            guard let value = property.value(fromWords: rest, replacing: nil) else { return nil }
            return [(property.key, value)]
        }
        return nil
    }

    /// Each `.named` name in the catalogue and the first property written with it, longest name first.
    private static let namedProperties: [(name: String, property: PropertySpec)] = {
        var found: [(name: String, property: PropertySpec)] = []
        for property in ElementKind.allCases.flatMap(\.spec.properties) {
            guard case .named(let name) = property.outline, !found.contains(where: { $0.name == name }) else { continue }
            found.append((name, property))
        }
        return found.sorted { $0.name.count > $1.name.count }
    }()

    /// The keys `from <a> to <b>` sets: the first property written `.from(to:)` and the one it names.
    private static let bounds: (lower: PropertyKey, upper: PropertyKey)? = {
        for property in ElementKind.allCases.flatMap(\.spec.properties) {
            if case .from(let upper) = property.outline { return (property.key, upper) }
        }
        return nil
    }()

    // MARK: Pins

    /// The words that pin a screen's own child to the bottom (plan 3, call 14). The first is the one written.
    static let pinWords = ["pin bottom", "pin to bottom", "pin to the bottom", "pin", "pinned", "pinned to bottom",
                           "pinned to the bottom"]
    /// The words that unpin one.
    static let unpinWords = ["unpin", "unpinned", "not pinned"]

    // MARK: Properties

    /// Every property look word in the catalogue, and what it sets: `off` sets `isOn` to false. Built once from every
    /// kind's properties written as look words, the first kind's where two declare the same word.
    static let propertyWordTable: [String: (key: PropertyKey, value: PropertyValue)] = {
        var table: [String: (key: PropertyKey, value: PropertyValue)] = [:]
        for property in ElementKind.allCases.flatMap(\.spec.properties) {
            guard case .lookWords(let values) = property.outline else { continue }
            for value in values {
                for word in value.words where table[word] == nil { table[word] = (property.key, value.value) }
            }
        }
        return table
    }()

    /// The keys a percentage sets: those written as one.
    static let percentKeys: [PropertyKey] = {
        var keys: [PropertyKey] = []
        for property in ElementKind.allCases.flatMap(\.spec.properties)
        where property.outline == .percent && !keys.contains(property.key) {
            keys.append(property.key)
        }
        return keys
    }()

    /// The look words that give a node's properties back, in its kind's order. A bool's word is always written, a
    /// choice's when it isn't the default, and a percentage always: the value as its rule keeps it, to the nearest
    /// whole percent, and "0%" for one it can't keep (not a number).
    static func words(for node: LayerNode) -> [String] {
        var words: [String] = []
        for property in node.kind.spec.properties {
            switch property.outline {
            case .lookWords(let values):
                guard let value = node.content.value(of: property) else { continue }
                if property.type != .bool, value == property.defaultValue { continue }
                if let word = values.first(where: { $0.value == value })?.words.first { words.append(word) }
            case .percent:
                var amount = 0.0
                if let value = node.content.value(of: property), case .number(let kept)? = property.kept(value) {
                    amount = kept
                }
                words.append("\(Int((amount * 100).rounded()))%")
            case .selected:
                // The word at its index, when it isn't the first.
                guard case .index(let list) = property.type, let value = node.content.value(of: property),
                      value != property.defaultValue, case .number(let index) = value, index.isFinite else { continue }
                let listed = node.content.words(list, among: node.kind.spec.properties)
                guard !listed.isEmpty else { continue }
                let position = Int(min(max(index.rounded(), 0), Double(listed.count - 1)))
                if position > 0 { words.append("selected \(listed[position])") }
            case .named(let name):
                // `value 30`, `step 5`: when it isn't the default.
                guard let value = node.content.value(of: property), value != property.defaultValue,
                      let kept = property.kept(value) else { continue }
                words.append("\(name) \(property.words(for: kept))")
            case .from(let upper):
                // `from 0 to 100`: when either end isn't its default, the two read in order.
                guard let upperSpec = node.kind.spec.property(upper),
                      case .number(let low)? = node.content.value(of: property).flatMap(property.kept),
                      case .number(let high)? = node.content.value(of: upperSpec).flatMap(upperSpec.kept),
                      node.content[property.key] != nil && node.content.value(of: property) != property.defaultValue
                        || node.content[upper] != nil && node.content.value(of: upperSpec) != upperSpec.defaultValue
                else { continue }
                words.append("from \(NumberWords.words(min(low, high))) to \(NumberWords.words(max(low, high)))")
            case .to, .words, .notWritten:
                break
            }
        }
        return words
    }

    /// The pattern words that tell `keys` of `node` as it reads now, in its kind's order, its default too: what voice
    /// says a look set (`selected Week`, `value 30`, `from 0 to 100`). A pair is told once, and a number that is none
    /// not at all.
    static func patternWords(for node: LayerNode, keys: Set<PropertyKey>) -> [String] {
        let specs = node.kind.spec.properties
        var words: [String] = []
        for property in specs {
            switch property.outline {
            case .selected:
                guard keys.contains(property.key), case .index(let list) = property.type,
                      case .number(let index)? = node.content.value(of: property).flatMap(property.kept) else { continue }
                let listed = node.content.words(list, among: specs)
                guard !listed.isEmpty else { continue }
                words.append("selected \(listed[Int(min(index, Double(listed.count - 1)))])")
            case .named(let name):
                guard keys.contains(property.key), let value = node.content.value(of: property).flatMap(property.kept)
                else { continue }
                words.append("\(name) \(property.words(for: value))")
            case .from(let upper):
                guard keys.contains(property.key) || keys.contains(upper), let upperSpec = node.kind.spec.property(upper),
                      case .number(let low)? = node.content.value(of: property).flatMap(property.kept),
                      case .number(let high)? = node.content.value(of: upperSpec).flatMap(upperSpec.kept) else { continue }
                words.append("from \(NumberWords.words(min(low, high))) to \(NumberWords.words(max(low, high)))")
            case .to, .words, .lookWords, .percent, .notWritten:
                break
            }
        }
        return words
    }

    /// What follows the first of `prefixes` that starts the line, trimmed.
    static func stripPrefix(_ line: String, _ prefixes: [String]) -> String? {
        for prefix in prefixes where line.lowercased().hasPrefix(prefix) {
            return String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    /// The largest text a look asks for, and the largest radius or border, in points.
    private static let largestText: Double = 1_000
    private static let largestLength: Double = 10_000

    /// `40%` or `0.4` as 0.4; nil for a number that isn't one.
    private static func fraction(_ word: String) -> Double? {
        let trimmed = word.trimmingCharacters(in: .whitespaces)
        let amount: Double?
        if trimmed.hasSuffix("%") {
            amount = Double(trimmed.dropLast().trimmingCharacters(in: .whitespaces)).map { $0 / 100 }
        } else {
            amount = Double(trimmed).map { $0 > 1 ? $0 / 100 : $0 }
        }
        return amount.flatMap { $0.isFinite ? min(max($0, 0), 1) : nil }
    }
}

/// Colour names and hex codes, shared by the look words, the outline and the colour parameters.
enum ColourWords {
    static let named: [String: RGBColor] = [
        // The same colour as `Theme.accent`, which this file can't name because it builds on macOS too.
        "accent": RGBColor(hex: 0xCD6C57), "layer orange": RGBColor(hex: 0xCD6C57),
        "black": RGBColor(hex: 0x1C1C1E), "white": RGBColor(hex: 0xFFFFFF),
        "gray": RGBColor(hex: 0x8E8E93), "grey": RGBColor(hex: 0x8E8E93),
        "red": RGBColor(hex: 0xFF3B30), "orange": RGBColor(hex: 0xFF9500),
        "yellow": RGBColor(hex: 0xFFCC00), "green": RGBColor(hex: 0x34C759),
        "mint": RGBColor(hex: 0x00C7BE), "teal": RGBColor(hex: 0x30B0C7),
        "blue": RGBColor(hex: 0x007AFF), "indigo": RGBColor(hex: 0x5856D6),
        "purple": RGBColor(hex: 0xAF52DE), "pink": RGBColor(hex: 0xFF2D55),
        "brown": RGBColor(hex: 0xA2845E),
    ]

    /// A colour from a name or a hex code such as `#0A84FF` or `0A84FF`.
    static func parse(_ text: String) -> RGBColor? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let colour = named[cleaned] { return colour }
        let hex = cleaned.hasPrefix("#") ? String(cleaned.dropFirst()) : cleaned
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        return RGBColor(hex: value)
    }
}
