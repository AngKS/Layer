import CoreGraphics
import Foundation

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
    var pinned: Bool?
    var tintToken: ColorToken?
    var textColorToken: ColorToken?
    var borderColorToken: ColorToken?
    var surfaceToken: SurfaceToken?
    var spacingToken: SpacingToken?
    var radiusToken: RadiusToken?
    var textStyle: TextStyleName?
    var controlState: ControlState?
    var interaction: LayerInteraction?
    var clearsInteraction = false
    var properties: [PropertyKey: PropertyValue] = [:]
    var named: [PropertyKey: PropertyValue] = [:]

    func apply(to node: inout LayerNode) {
        switch width {
        case .fill: node.width = LayerNode.Sizing(.fill(weight: 1))
        case .fit: node.width = LayerNode.Sizing(.fit)
        case nil: break
        }
        if let tint { node.style.tint = tint }
        if let tintToken {
            node.style.tintToken = tintToken
            node.style.tint = nil
        }
        if let surfaceToken {
            node.style.surfaceToken = surfaceToken
            node.style.tint = nil
        }
        if let textColor { node.style.textColor = textColor }
        if let textColorToken {
            node.style.textColorToken = textColorToken
            node.style.textColor = nil
        }
        if let fontSize {
            node.style.fontSize = fontSize
            node.style.textStyle = nil
        }
        if let textStyle {
            node.style.textStyle = textStyle
            node.style.fontSize = nil
        }
        if let fontWeight { node.style.fontWeight = fontWeight }
        if let cornerRadius {
            node.style.cornerRadius = cornerRadius
            node.style.radiusToken = nil
        }
        if let radiusToken {
            node.style.radiusToken = radiusToken
            node.style.cornerRadius = nil
        }
        if let spacingToken { node.style.spacingToken = spacingToken }
        if let borderColorToken {
            node.style.borderColorToken = borderColorToken
            node.style.borderColor = nil
        }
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
        if let controlState { node.controlState = controlState }
        if clearsInteraction { node.interaction = nil }
        if let interaction { node.interaction = interaction }
    }

    static func patternOrder(_ keys: [PropertyKey], among specs: [PropertySpec]) -> [PropertyKey] {
        func rank(_ key: PropertyKey) -> Int {
            let spec = specs.first { $0.key == key }
            switch spec?.outline {
            case .from: return 0
            case .to: return 1
            default: break
            }
            switch spec?.type.storage {
            case .texts, .items: return 2
            default: return 3
            }
        }
        return keys.sorted { (rank($0), $0) < (rank($1), $1) }
    }

    enum Part: Hashable, Sendable {
        case width, tint, textColor, fontSize, fontWeight, cornerRadius, alignment, hasShadow, borderColor, borderWidth,
             opacity, pin, tintToken, textColorToken, borderColorToken, surfaceToken, spacingToken, radiusToken, textStyle,
             controlState, interaction
        case property(PropertyKey)

        static func ordered(_ parts: Set<Part>) -> [Part] {
            let before: [Part] = [.width, .tint, .tintToken, .surfaceToken, .textColor, .textColorToken, .fontSize, .textStyle,
                                  .fontWeight, .cornerRadius, .radiusToken, .spacingToken, .alignment]
            let after: [Part] = [.hasShadow, .borderColor, .borderColorToken, .borderWidth, .opacity, .pin, .controlState, .interaction]
            let keys = Set(parts.compactMap { part -> PropertyKey? in
                if case .property(let key) = part { key } else { nil }
            })
            let slots = PropertyKey.slots.filter(keys.contains)
            let others = keys.subtracting(PropertyKey.slots).sorted()
            return before.filter(parts.contains) + (slots + others).map(Part.property) + after.filter(parts.contains)
        }
    }

    var parts: Set<Part> {
        let fields: [(Part, Bool)] = [
            (.width, width != nil), (.tint, tint != nil), (.textColor, textColor != nil), (.fontSize, fontSize != nil),
            (.fontWeight, fontWeight != nil), (.cornerRadius, cornerRadius != nil), (.alignment, alignment != nil),
            (.hasShadow, hasShadow != nil), (.borderColor, borderColor != nil), (.borderWidth, borderWidth != nil),
            (.opacity, opacity != nil), (.pin, pinned != nil),
            (.tintToken, tintToken != nil), (.textColorToken, textColorToken != nil), (.borderColorToken, borderColorToken != nil),
            (.surfaceToken, surfaceToken != nil), (.spacingToken, spacingToken != nil), (.radiusToken, radiusToken != nil),
            (.textStyle, textStyle != nil),
            (.controlState, controlState != nil), (.interaction, interaction != nil || clearsInteraction),
        ]
        return Set(fields.filter(\.1).map(\.0)).union(properties.keys.map(Part.property)).union(named.keys.map(Part.property))
    }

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
            case .tintToken: look.tintToken = nil
            case .textColorToken: look.textColorToken = nil
            case .borderColorToken: look.borderColorToken = nil
            case .surfaceToken: look.surfaceToken = nil
            case .spacingToken: look.spacingToken = nil
            case .radiusToken: look.radiusToken = nil
            case .textStyle: look.textStyle = nil
            case .controlState: look.controlState = nil
            case .interaction:
                look.interaction = nil
                look.clearsInteraction = false
            }
        }
        return look
    }

    var withoutNumbers: Look {
        var look = self
        look.fontSize = nil
        look.cornerRadius = nil
        look.borderWidth = nil
        look.opacity = nil
        return look
    }
}

enum LookWords {
    static let kindWords: [(words: [String], kind: ElementKind)] = ElementKind.allCases.map { ($0.spec.writtenNames, $0) }

    static func kind(named name: String) -> ElementKind? {
        let word = name.lowercased().trimmingCharacters(in: .whitespaces)
        return kindWords.first { $0.words.contains(word) }?.kind
    }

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
            } else if word == "disabled" {
                look.controlState = .disabled
            } else if word == "error" || word == "error state" {
                look.controlState = .error
            } else if word == "selected state" {
                look.controlState = .selected
            } else if word == "normal" || word == "enabled" {
                look.controlState = .normal
            } else if word == "dismiss" {
                look.interaction = .dismiss()
            } else if word == "no interaction" || word == "clear interaction" {
                look.clearsInteraction = true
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
                look.tint = colour
            } else if let token = Self.colorToken(in: word, prefixes: ["token ", "fill token ", "colour token ", "color token "]) {
                look.tintToken = token
            } else if let token = Self.colorToken(in: word, prefixes: ["text token ", "text colour token ", "text color token "]) {
                look.textColorToken = token
            } else if let token = Self.colorToken(in: word, prefixes: ["border token ", "outline token "]) {
                look.borderColorToken = token
            } else if let surface = Self.surfaceToken(in: word) {
                look.surfaceToken = surface
            } else if let spacing = Self.spacingToken(in: word) {
                look.spacingToken = spacing
            } else if let radius = Self.radiusToken(in: word) {
                look.radiusToken = radius
            } else if let style = Self.textStyle(in: word) {
                look.textStyle = style
            } else if let colour = ColourWords.parse(word) {
                look.tint = colour
            }
        }
        return look
    }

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

    private static let namedProperties: [(name: String, property: PropertySpec)] = {
        var found: [(name: String, property: PropertySpec)] = []
        for property in ElementKind.allCases.flatMap(\.spec.properties) {
            guard case .named(let name) = property.outline, !found.contains(where: { $0.name == name }) else { continue }
            found.append((name, property))
        }
        return found.sorted { $0.name.count > $1.name.count }
    }()

    private static let bounds: (lower: PropertyKey, upper: PropertyKey)? = {
        for property in ElementKind.allCases.flatMap(\.spec.properties) {
            if case .from(let upper) = property.outline { return (property.key, upper) }
        }
        return nil
    }()

    static let pinWords = ["pin bottom", "pin to bottom", "pin to the bottom", "pin", "pinned", "pinned to bottom",
                           "pinned to the bottom"]
    static let unpinWords = ["unpin", "unpinned", "not pinned"]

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

    static let percentKeys: [PropertyKey] = {
        var keys: [PropertyKey] = []
        for property in ElementKind.allCases.flatMap(\.spec.properties)
        where property.outline == .percent && !keys.contains(property.key) {
            keys.append(property.key)
        }
        return keys
    }()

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
            case .selected, .named, .from:
                if let word = patternWord(for: property, of: node, unlessDefault: true) { words.append(word) }
            case .to, .words, .notWritten:
                break
            }
        }
        return words
    }

    static func patternWords(for node: LayerNode, keys: Set<PropertyKey>) -> [String] {
        node.kind.spec.properties.compactMap { property in
            var asked = keys.contains(property.key)
            if case .from(let upper) = property.outline, keys.contains(upper) { asked = true }
            return asked ? patternWord(for: property, of: node, unlessDefault: false) : nil
        }
    }

    private static func patternWord(for property: PropertySpec, of node: LayerNode, unlessDefault: Bool) -> String? {
        let specs = node.kind.spec.properties
        switch property.outline {
        case .selected:
            guard case .index(let list) = property.type, let value = node.content.value(of: property),
                  case .number(let index)? = property.kept(value) else { return nil }
            let listed = node.content.words(list, among: specs)
            guard !listed.isEmpty else { return nil }
            let position = Int(min(index, Double(listed.count - 1)))
            if unlessDefault, value == property.defaultValue || position == 0 { return nil }
            return "selected \(listed[position])"
        case .named(let name):
            guard let value = node.content.value(of: property), let kept = property.kept(value) else { return nil }
            if unlessDefault, value == property.defaultValue { return nil }
            return "\(name) \(property.words(for: kept))"
        case .from(let upper):
            guard let upperSpec = specs.first(where: { $0.key == upper }),
                  case .number(let low)? = node.content.value(of: property).flatMap(property.kept),
                  case .number(let high)? = node.content.value(of: upperSpec).flatMap(upperSpec.kept) else { return nil }
            let isSet = node.content[property.key] != nil && node.content.value(of: property) != property.defaultValue
                || node.content[upper] != nil && node.content.value(of: upperSpec) != upperSpec.defaultValue
            if unlessDefault, !isSet { return nil }
            return "from \(NumberWords.words(min(low, high))) to \(NumberWords.words(max(low, high)))"
        case .to, .words, .lookWords, .percent, .notWritten:
            return nil
        }
    }

    static func stripPrefix(_ line: String, _ prefixes: [String]) -> String? {
        for prefix in prefixes where line.lowercased().hasPrefix(prefix) {
            return String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    private static let largestText: Double = 1_000
    private static let largestLength: Double = 10_000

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

    private static func colorToken(in word: String, prefixes: [String]) -> ColorToken? {
        guard let rest = stripPrefix(word, prefixes) else { return nil }
        let name = rest.replacingOccurrences(of: " ", with: "")
        return ColorToken.allCases.first { $0.rawValue.lowercased() == name }
    }

    private static func surfaceToken(in word: String) -> SurfaceToken? {
        guard let rest = stripPrefix(word, ["surface ", "surface token "]) else { return nil }
        return SurfaceToken(rawValue: rest.replacingOccurrences(of: " ", with: ""))
    }

    private static func spacingToken(in word: String) -> SpacingToken? {
        guard let rest = stripPrefix(word, ["spacing ", "spacing token ", "padding token "]) else { return nil }
        let name = rest.replacingOccurrences(of: " ", with: "")
        return SpacingToken.allCases.first { $0.rawValue.lowercased() == name }
    }

    private static func radiusToken(in word: String) -> RadiusToken? {
        guard let rest = stripPrefix(word, ["radius token ", "corner token ", "corners token "]) else { return nil }
        return RadiusToken(rawValue: rest.replacingOccurrences(of: " ", with: ""))
    }

    private static func textStyle(in word: String) -> TextStyleName? {
        guard let rest = stripPrefix(word, ["text style ", "dynamic type ", "dynamic "]) else { return nil }
        let name = rest.replacingOccurrences(of: " ", with: "")
        return TextStyleName.allCases.first { $0.rawValue.lowercased() == name }
    }
}

enum ColourWords {
    static let named: [String: RGBColor] = [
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

    static func parse(_ text: String) -> RGBColor? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let colour = named[cleaned] { return colour }
        let hex = cleaned.hasPrefix("#") ? String(cleaned.dropFirst()) : cleaned
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        return RGBColor(hex: value)
    }
}
