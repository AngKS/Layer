import CoreGraphics
import Foundation

extension SwiftUICodeGenerator {
    static func tokensFile(in context: Context) -> (name: String, source: String) {
        ("DesignTokens.swift", (["import SwiftUI", "import UIKit", ""] + tokenEnum(in: context)).joined(separator: "\n"))
    }

    static func tokenEnum(in context: Context) -> [String] {
        let tokens = context.tokens
        var lines = [
            "/// The numbers this design is laid out and styled by.",
            "enum DesignTokens {",
            "    /// The steps the space between things is made of, smallest first.",
            "    static let rhythm: [CGFloat] = [\(tokens.rhythm.map(number).joined(separator: ", "))]",
            "    static let cornerRadiusSmall: CGFloat = \(number(tokens.cornerRadii.small))",
            "    static let cornerRadiusMedium: CGFloat = \(number(tokens.cornerRadii.medium))",
            "    static let cornerRadiusLarge: CGFloat = \(number(tokens.cornerRadii.large))",
            "    static let cardPadding: CGFloat = \(number(tokens.card.padding))",
            "    static let cardRadius: CGFloat = \(number(tokens.card.radius))",
            "    static let cardFill = \(adaptive(tokens.cardFillPair))",
            "    static let accent = \(adaptive(tokens.colors.accent))",
            "    static let label = \(adaptive(tokens.colors.label))",
            "    static let secondaryLabel = \(adaptive(tokens.colors.secondaryLabel))",
            "    static let background = \(adaptive(tokens.colors.background))",
            "    static let surface = \(adaptive(tokens.colors.surface))",
            "    static let separator = \(adaptive(tokens.colors.separator))",
            "    static let spacingExtraSmall: CGFloat = \(number(tokens.spacing(.extraSmall)))",
            "    static let spacingSmall: CGFloat = \(number(tokens.spacing(.small)))",
            "    static let spacingMedium: CGFloat = \(number(tokens.spacing(.medium)))",
            "    static let spacingLarge: CGFloat = \(number(tokens.spacing(.large)))",
            "    static let spacingExtraLarge: CGFloat = \(number(tokens.spacing(.extraLarge)))",
            "    static let titleSize: CGFloat = \(number(tokens.textSizes.title))",
            "    static let bodySize: CGFloat = \(number(tokens.textSizes.body))",
            "    static let textSize: CGFloat = \(number(tokens.textSizes.text))",
        ]
        let margins = context.namedValues(context.marginNames) { $0.margin }
        if !margins.isEmpty {
            lines.append("    /// The space kept round a screen's column, inside its safe area.")
            lines += margins.map { "    static let \($0.name): CGFloat = \(number($0.value))" }
        }
        let widths = context.namedValues(context.maxContentWidthNames) { $0.maxContentWidth }
        if !widths.isEmpty {
            lines.append("    /// The widest a screen's column runs.")
            lines += widths.map { "    static let \($0.name): CGFloat = \(number($0.value))" }
        }
        return lines + ["}"]
    }
}

extension SwiftUICodeGenerator.Context {
    static func names(_ base: String, for screens: [(id: TreeScreen.ID, device: DeviceFrame)],
                      value: (DeviceFrame) -> CGFloat?) -> [TreeScreen.ID: String] {
        let valued = screens.filter { value($0.device) != nil }
        guard !valued.isEmpty else { return [:] }
        if Set(valued.compactMap { value($0.device) }).count == 1 {
            return Dictionary(valued.map { ($0.id, base) }, uniquingKeysWith: { first, _ in first })
        }
        var byDevice: [String: String] = [:]
        var used: Set<String> = []
        var names: [TreeScreen.ID: String] = [:]
        for screen in valued {
            if byDevice[screen.device.id] == nil {
                let word = Self.word(for: screen.device.name)
                var name = base + word
                var number = 2
                while used.contains(name.lowercased()) {
                    name = base + word + "\(number)"
                    number += 1
                }
                used.insert(name.lowercased())
                byDevice[screen.device.id] = name
            }
            names[screen.id] = byDevice[screen.device.id]
        }
        return names
    }

    private static func word(for name: String) -> String {
        let cleaned = name.filter { $0.isLetter || $0.isNumber }
        guard let first = cleaned.first else { return "Device" }
        return first.uppercased() + cleaned.dropFirst()
    }

    func namedValues(_ names: [TreeScreen.ID: String], value: (DeviceFrame) -> CGFloat?) -> [(name: String, value: CGFloat)] {
        var found: [String: CGFloat] = [:]
        for (id, name) in names where found[name] == nil {
            if let device = devices[id], let number = value(device) { found[name] = number }
        }
        return found.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }
}

extension SwiftUICodeGenerator.ScreenWriter {
    mutating func token(_ name: String) -> String {
        usesTokens = true
        return "DesignTokens.\(name)"
    }

    mutating func gap(_ value: CGFloat) -> String {
        if let step = context.tokens.rhythm.firstIndex(of: value) { return token("rhythm[\(step)]") }
        return SwiftUICodeGenerator.number(value)
    }

    mutating func padding(_ node: LayerNode) -> [String] {
        let padding = node.laidOutPadding(tokens: context.tokens)
        let edges = [padding.top, padding.leading, padding.bottom, padding.trailing]
        if node.kind == .card, edges.allSatisfy({ $0 == context.tokens.card.padding }) {
            return ["    .padding(\(token("cardPadding")))"]
        }
        if edges.allSatisfy({ $0 == padding.top }) {
            return padding.top > 0 ? ["    .padding(\(gap(padding.top)))"] : []
        }
        var lines: [String] = []
        if padding.top == padding.bottom, padding.leading == padding.trailing {
            if padding.leading > 0 { lines.append("    .padding(.horizontal, \(gap(padding.leading)))") }
            if padding.top > 0 { lines.append("    .padding(.vertical, \(gap(padding.top)))") }
            return lines
        }
        for (edge, value) in [("top", padding.top), ("leading", padding.leading), ("bottom", padding.bottom), ("trailing", padding.trailing)]
        where value > 0 {
            lines.append("    .padding(.\(edge), \(gap(value)))")
        }
        return lines
    }

    mutating func cardBackground(_ node: LayerNode) -> (fill: String, radius: String) {
        let tokens = context.tokens
        let fill = node.style.tint ?? tokens.card.fill
        let radius = node.resolvedCornerRadius(tokens: tokens)
        let fillName: String
        if node.style.tint == nil, let tintToken = node.style.tintToken {
            fillName = token(tintToken.codeName)
        } else if node.style.tint == nil, let surface = node.style.surfaceToken {
            fillName = token("\(surface.codeName)")
        } else if node.style.tint == nil, fill == DesignTokens.standard.card.fill {
            fillName = ".background.secondary"
        } else if fill == tokens.card.fill {
            fillName = token("cardFill")
        } else {
            fillName = SwiftUICodeGenerator.color(fill)
        }
        let radiusName: String
        if node.style.cornerRadius == nil, let tokenName = node.style.radiusToken {
            radiusName = token(tokenName.codeName)
        } else {
            radiusName = radius == tokens.card.radius ? token("cardRadius") : SwiftUICodeGenerator.number(radius)
        }
        return (fillName, radiusName)
    }
}

extension ColorToken {
    var codeName: String { rawValue }
}

extension SurfaceToken {
    var codeName: String {
        switch self {
        case .background: "background"
        case .surface: "surface"
        case .card: "cardFill"
        }
    }
}

extension RadiusToken {
    var codeName: String {
        switch self {
        case .small: "cornerRadiusSmall"
        case .medium: "cornerRadiusMedium"
        case .large: "cornerRadiusLarge"
        case .card: "cardRadius"
        }
    }
}

extension SpacingToken {
    var codeName: String {
        switch self {
        case .extraSmall: "spacingExtraSmall"
        case .small: "spacingSmall"
        case .medium: "spacingMedium"
        case .large: "spacingLarge"
        case .extraLarge: "spacingExtraLarge"
        }
    }
}
