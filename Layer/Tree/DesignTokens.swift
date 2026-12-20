import CoreGraphics
import Foundation

struct DesignTokens: Equatable, Sendable, Codable {
    struct CornerRadii: Equatable, Sendable, Codable {
        var small: CGFloat = 8
        var medium: CGFloat = 12
        var large: CGFloat = 16
    }

    struct Card: Equatable, Sendable, Codable {
        var padding: CGFloat = 16
        var radius: CGFloat = 16
        var fill = RGBColor(hex: 0xF2F2F7)
        var fillDark = RGBColor(hex: 0x1C1C1E)
    }

    struct Colors: Equatable, Sendable, Codable {
        var accent = AdaptiveColor(light: RGBColor(hex: 0xCD6C57), dark: RGBColor(hex: 0xE08A78))
        var label = AdaptiveColor(light: RGBColor(hex: 0x000000), dark: RGBColor(hex: 0xFFFFFF))
        var secondaryLabel = AdaptiveColor(light: RGBColor(hex: 0x8E8E93), dark: RGBColor(hex: 0x8E8E93))
        var background = AdaptiveColor(light: RGBColor(hex: 0xFFFFFF), dark: RGBColor(hex: 0x000000))
        var surface = AdaptiveColor(light: RGBColor(hex: 0xF2F2F7), dark: RGBColor(hex: 0x1C1C1E))
        var separator = AdaptiveColor(light: RGBColor(hex: 0xC6C6C8), dark: RGBColor(hex: 0x38383A))
    }

    struct TextSizes: Equatable, Sendable, Codable {
        var title: CGFloat = 28
        var body: CGFloat = 15
        var text: CGFloat = 17
    }

    var rhythm: [CGFloat] = [8, 12, 16, 24, 32]
    var cornerRadii = CornerRadii()
    var card = Card()
    var textSizes = TextSizes()
    var colors = Colors()
    var unknownKeys = UnknownKeys()

    static let standard = DesignTokens()

    func spacing(nearest standard: CGFloat) -> CGFloat {
        Self.step(nearest: standard, in: rhythm)
    }

    static func step(nearest value: CGFloat, in rhythm: [CGFloat]) -> CGFloat {
        var best = value
        var distance = CGFloat.infinity
        for step in rhythm.sorted() {
            let gap = abs(step - value)
            if gap < distance { best = step; distance = gap }
        }
        return best
    }

    enum CodingKeys: String, CodingKey {
        case rhythm, cornerRadii, card, textSizes, colors
    }

    init() {}

    static let largestStep: CGFloat = 4_000

    static func reading(rhythm: [CGFloat]) -> [CGFloat] {
        let kept = Array(Set(rhythm.filter { $0.isFinite && $0 > 0 && $0 <= largestStep })).sorted()
        return kept.isEmpty ? standard.rhythm : kept
    }

    static func reading(size: CGFloat, standard: CGFloat) -> CGFloat {
        size.isFinite && size > 0 ? size : standard
    }

    static let textSizeRange: ClosedRange<CGFloat> = 1...1_000

    static func reading(textSize size: CGFloat, standard: CGFloat) -> CGFloat {
        size.isFinite && textSizeRange.contains(size) ? size : standard
    }

    var asRead: DesignTokens {
        let standard = Self.standard
        var tokens = self
        tokens.rhythm = Self.reading(rhythm: rhythm)
        tokens.cornerRadii.small = Self.reading(size: cornerRadii.small, standard: standard.cornerRadii.small)
        tokens.cornerRadii.medium = Self.reading(size: cornerRadii.medium, standard: standard.cornerRadii.medium)
        tokens.cornerRadii.large = Self.reading(size: cornerRadii.large, standard: standard.cornerRadii.large)
        tokens.card.padding = Self.reading(size: card.padding, standard: standard.card.padding)
        tokens.card.radius = Self.reading(size: card.radius, standard: standard.card.radius)
        tokens.textSizes.title = Self.reading(textSize: textSizes.title, standard: standard.textSizes.title)
        tokens.textSizes.body = Self.reading(textSize: textSizes.body, standard: standard.textSizes.body)
        tokens.textSizes.text = Self.reading(textSize: textSizes.text, standard: standard.textSizes.text)
        tokens.colors = colors.asRead
        tokens.card.fillDark = card.fillDark
        return tokens
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let standard = DesignTokens.standard
        let steps = ((try? container.decodeIfPresent([CGFloat].self, forKey: .rhythm))) ?? standard.rhythm
        rhythm = Self.reading(rhythm: steps)
        cornerRadii = ((try? container.decodeIfPresent(CornerRadii.self, forKey: .cornerRadii))) ?? standard.cornerRadii
        card = ((try? container.decodeIfPresent(Card.self, forKey: .card))) ?? standard.card
        textSizes = ((try? container.decodeIfPresent(TextSizes.self, forKey: .textSizes))) ?? standard.textSizes
        colors = ((try? container.decodeIfPresent(Colors.self, forKey: .colors))) ?? standard.colors
        unknownKeys = try UnknownKeys(from: decoder, besides: CodingKeys.self)
    }

    func encode(to encoder: any Encoder) throws {
        try unknownKeys.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(rhythm, forKey: .rhythm)
        try container.encode(cornerRadii, forKey: .cornerRadii)
        try container.encode(card, forKey: .card)
        try container.encode(textSizes, forKey: .textSizes)
        if colors != DesignTokens.standard.colors { try container.encode(colors, forKey: .colors) }
    }
}

private extension KeyedDecodingContainer {
    func size(_ key: Key, standard: CGFloat) -> CGFloat {
        guard let value = (try? decodeIfPresent(CGFloat.self, forKey: key)) else { return standard }
        return DesignTokens.reading(size: value, standard: standard)
    }

    func textSize(_ key: Key, standard: CGFloat) -> CGFloat {
        guard let value = (try? decodeIfPresent(CGFloat.self, forKey: key)) else { return standard }
        return DesignTokens.reading(textSize: value, standard: standard)
    }
}

extension DesignTokens.CornerRadii {
    enum CodingKeys: String, CodingKey { case small, medium, large }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let standard = Self()
        small = container.size(.small, standard: standard.small)
        medium = container.size(.medium, standard: standard.medium)
        large = container.size(.large, standard: standard.large)
    }
}

extension DesignTokens.Card {
    enum CodingKeys: String, CodingKey { case padding, radius, fill, fillDark }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let standard = Self()
        padding = container.size(.padding, standard: standard.padding)
        radius = container.size(.radius, standard: standard.radius)
        fill = ((try? container.decodeIfPresent(RGBColor.self, forKey: .fill))) ?? standard.fill
        fillDark = ((try? container.decodeIfPresent(RGBColor.self, forKey: .fillDark))) ?? AdaptiveColor.higDark(matching: fill)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(padding, forKey: .padding)
        try container.encode(radius, forKey: .radius)
        try container.encode(fill, forKey: .fill)
        if fillDark != AdaptiveColor.higDark(matching: fill) { try container.encode(fillDark, forKey: .fillDark) }
    }
}

extension DesignTokens.TextSizes {
    enum CodingKeys: String, CodingKey { case title, body, text }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let standard = Self()
        title = container.textSize(.title, standard: standard.title)
        body = container.textSize(.body, standard: standard.body)
        text = container.textSize(.text, standard: standard.text)
    }
}

extension DesignTokens: KeepsUnknownKeys {}

enum ColorSchemeChoice: String, Codable, Sendable, CaseIterable {
    case light, dark
}

struct AdaptiveColor: Equatable, Sendable, Codable {
    var light: RGBColor
    var dark: RGBColor

    init(light: RGBColor, dark: RGBColor) {
        self.light = light
        self.dark = dark
    }

    init(light: RGBColor) {
        self.light = light
        dark = Self.higDark(matching: light)
    }

    func resolved(_ scheme: ColorSchemeChoice) -> RGBColor {
        scheme == .dark ? dark : light
    }

    static func higDark(matching light: RGBColor) -> RGBColor {
        let luma = light.red * 0.299 + light.green * 0.587 + light.blue * 0.114
        if luma > 0.85 { return RGBColor(hex: 0x1C1C1E) }
        return light
    }

    enum CodingKeys: String, CodingKey { case light, dark }

    init(from decoder: any Decoder) throws {
        if let rgb = try? RGBColor(from: decoder) {
            light = rgb
            dark = Self.higDark(matching: rgb)
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decoded = ((try? container.decodeIfPresent(RGBColor.self, forKey: .light))) ?? RGBColor(hex: 0x000000)
        light = decoded
        dark = ((try? container.decodeIfPresent(RGBColor.self, forKey: .dark))) ?? Self.higDark(matching: decoded)
    }
}

enum ColorToken: String, Codable, Sendable, CaseIterable {
    case accent, label, secondaryLabel, background, surface, cardFill, separator
}

enum SurfaceToken: String, Codable, Sendable, CaseIterable {
    case background, surface, card
}

enum SpacingToken: String, Codable, Sendable, CaseIterable {
    case extraSmall, small, medium, large, extraLarge

    var rhythmIndex: Int {
        switch self {
        case .extraSmall: 0
        case .small: 1
        case .medium: 2
        case .large: 3
        case .extraLarge: 4
        }
    }
}

enum RadiusToken: String, Codable, Sendable, CaseIterable {
    case small, medium, large, card
}

enum TextStyleName: String, Codable, Sendable, CaseIterable {
    case largeTitle, title, title2, title3, headline, subheadline, body, callout, footnote, caption, caption2

    var defaultSize: CGFloat {
        switch self {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline: 17
        case .subheadline: 15
        case .body: 17
        case .callout: 16
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        }
    }

    var fontName: String { rawValue }
}

extension DesignTokens.Colors {
    var asRead: Self { self }

    func value(_ token: ColorToken, cardFill: AdaptiveColor) -> AdaptiveColor {
        switch token {
        case .accent: accent
        case .label: label
        case .secondaryLabel: secondaryLabel
        case .background: background
        case .surface: surface
        case .cardFill: cardFill
        case .separator: separator
        }
    }
}

extension DesignTokens {
    var cardFillPair: AdaptiveColor { AdaptiveColor(light: card.fill, dark: card.fillDark) }

    func color(_ token: ColorToken, scheme: ColorSchemeChoice) -> RGBColor {
        colors.value(token, cardFill: cardFillPair).resolved(scheme)
    }

    func surface(_ token: SurfaceToken, scheme: ColorSchemeChoice) -> RGBColor {
        switch token {
        case .background: colors.background.resolved(scheme)
        case .surface: colors.surface.resolved(scheme)
        case .card: cardFillPair.resolved(scheme)
        }
    }

    func spacing(_ token: SpacingToken) -> CGFloat {
        let steps = rhythm.isEmpty ? Self.standard.rhythm : rhythm
        return steps[min(token.rhythmIndex, steps.count - 1)]
    }

    func radius(_ token: RadiusToken) -> CGFloat {
        switch token {
        case .small: cornerRadii.small
        case .medium: cornerRadii.medium
        case .large: cornerRadii.large
        case .card: card.radius
        }
    }

    func background(for scheme: ColorSchemeChoice) -> RGBColor {
        colors.background.resolved(scheme)
    }
}

extension DesignTokens.Colors {
    enum CodingKeys: String, CodingKey {
        case accent, label, secondaryLabel, background, surface, separator
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let standard = Self()
        accent = ((try? container.decodeIfPresent(AdaptiveColor.self, forKey: .accent))) ?? standard.accent
        label = ((try? container.decodeIfPresent(AdaptiveColor.self, forKey: .label))) ?? standard.label
        secondaryLabel = ((try? container.decodeIfPresent(AdaptiveColor.self, forKey: .secondaryLabel))) ?? standard.secondaryLabel
        background = ((try? container.decodeIfPresent(AdaptiveColor.self, forKey: .background))) ?? standard.background
        surface = ((try? container.decodeIfPresent(AdaptiveColor.self, forKey: .surface))) ?? standard.surface
        separator = ((try? container.decodeIfPresent(AdaptiveColor.self, forKey: .separator))) ?? standard.separator
    }
}
