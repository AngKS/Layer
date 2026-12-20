import CoreGraphics
import Foundation
@testable import Layer
import Testing

@Suite struct TokenBindingTests {
    private static func roundTrip(_ content: TreeContent) throws -> TreeContent {
        try TreeManifest.decode(TreeManifest.encode(content, fileName: nil)).content
    }

    @Test func aBoundFillFollowsTheTokenAndAnOverrideWins() {
        var tokens = DesignTokens.standard
        tokens.colors.accent.light = RGBColor(hex: 0x112233)
        var node = LayerNode(kind: .button)
        node.style.tintToken = .accent
        #expect(node.resolvedTint(tokens: tokens, scheme: .light) == RGBColor(hex: 0x112233))
        node.style.tint = RGBColor(hex: 0xFF0000)
        #expect(node.resolvedTint(tokens: tokens, scheme: .light) == RGBColor(hex: 0xFF0000))
        tokens.colors.accent.light = RGBColor(hex: 0x445566)
        #expect(node.resolvedTint(tokens: tokens, scheme: .light) == RGBColor(hex: 0xFF0000))
        node.style.tint = nil
        #expect(node.resolvedTint(tokens: tokens, scheme: .light) == RGBColor(hex: 0x445566))
    }

    @Test func darkSchemeReadsTheDarkHalfOfAToken() {
        var tokens = DesignTokens.standard
        tokens.colors.label.light = RGBColor(hex: 0x010101)
        tokens.colors.label.dark = RGBColor(hex: 0xFEFEFE)
        tokens.card.fill = RGBColor(hex: 0xF2F2F7)
        tokens.card.fillDark = RGBColor(hex: 0x1C1C1E)
        var title = LayerNode(kind: .title)
        title.style.textColorToken = .label
        #expect(title.resolvedTextColor(tokens: tokens, scheme: .light) == RGBColor(hex: 0x010101))
        #expect(title.resolvedTextColor(tokens: tokens, scheme: .dark) == RGBColor(hex: 0xFEFEFE))
        var card = LayerNode(kind: .card)
        #expect(card.resolvedFill(tokens: tokens, scheme: .light) == RGBColor(hex: 0xF2F2F7))
        #expect(card.resolvedFill(tokens: tokens, scheme: .dark) == RGBColor(hex: 0x1C1C1E))
        #expect(tokens.background(for: .dark) == tokens.colors.background.dark)
    }

    @Test func aDynamicTypeStyleSetsTheMeasuredSizeUntilAPointSizeOverridesIt() {
        var node = LayerNode(kind: .text)
        node.style.textStyle = .title2
        #expect(node.resolvedFontSize(tokens: .standard) == 22)
        #expect(node.usesDynamicType)
        node.style.fontSize = 19
        #expect(node.resolvedFontSize(tokens: .standard) == 19)
        #expect(!node.usesDynamicType)
    }

    @Test func radiusAndSpacingTokensFollowTheBoard() {
        var tokens = DesignTokens.standard
        tokens.cornerRadii.medium = 20
        tokens.rhythm = [4, 8, 10, 14, 18]
        var node = LayerNode(kind: .button)
        node.style.radiusToken = .medium
        node.style.spacingToken = .large
        #expect(node.resolvedCornerRadius(tokens: tokens) == 20)
        #expect(node.laidOutPadding(tokens: tokens) == LayerNode.Padding(all: 14))
        node.style.cornerRadius = 3
        node.padding = LayerNode.Padding(all: 6)
        #expect(node.resolvedCornerRadius(tokens: tokens) == 3)
        #expect(node.laidOutPadding(tokens: tokens) == LayerNode.Padding(all: 6))
    }

    @Test func existingV4DocumentsDecodeWithoutTokensOrAScheme() throws {
        var content = TreeContent()
        var screen = TreeScreen(name: "Home", origin: .zero, scale: 1, deviceID: nil)
        var title = LayerNode(kind: .title)
        title.content.text = "Hello"
        title.style.fontSize = 28
        title.style.textColor = RGBColor(hex: 0x111111)
        screen.root.children = [title]
        content.screens = [screen]
        let data = try TreeManifest.encode(content, fileName: "Home")
        let json = String(decoding: data, as: UTF8.self)
        #expect(!json.contains("tintToken"))
        #expect(!json.contains("colorScheme"))
        #expect(!json.contains("fillDark"))
        let back = try TreeManifest.decode(data).content
        #expect(back.screens[0].colorScheme == nil)
        #expect(back.screens[0].resolvedColorScheme == .light)
        #expect(back.screens[0].root.children[0].style.fontSize == 28)
        #expect(back.screens[0].root.children[0].style.textColor == RGBColor(hex: 0x111111))
        #expect(back.settings.tokens.card.fill == DesignTokens.standard.card.fill)
        #expect(back.settings.tokens.card.fillDark == DesignTokens.standard.card.fillDark)
        #expect(back.settings.tokens.colors == DesignTokens.standard.colors)
    }

    @Test func lightOnlyCardFillGetsADarkDefault() throws {
        let json = Data(#"{"padding":16,"radius":16,"fill":{"red":0.95,"green":0.95,"blue":0.97}}"#.utf8)
        let card = try JSONDecoder().decode(DesignTokens.Card.self, from: json)
        #expect(card.fill == RGBColor(hex: 0xF2F2F7) || abs(card.fill.red - 0.95) < 0.001)
        #expect(card.fillDark == RGBColor(hex: 0x1C1C1E))
        let rgb = try JSONDecoder().decode(AdaptiveColor.self, from: Data(#"{"red":1,"green":1,"blue":1}"#.utf8))
        #expect(rgb.light == RGBColor(hex: 0xFFFFFF))
        #expect(rgb.dark == RGBColor(hex: 0x1C1C1E))
    }

    @Test func tokenBindingsAndAScreenSchemeRoundTrip() throws {
        var content = TreeContent()
        var screen = TreeScreen(name: "Night", origin: .zero, scale: 1, deviceID: nil)
        screen.colorScheme = .dark
        var button = LayerNode(kind: .button)
        button.content.text = "Go"
        button.style.tintToken = .accent
        button.style.radiusToken = .large
        button.style.textStyle = .headline
        var title = LayerNode(kind: .title)
        title.style.textColorToken = .label
        title.style.textStyle = .largeTitle
        screen.root.children = [title, button]
        content.screens = [screen]
        content.settings.tokens.colors.accent.dark = RGBColor(hex: 0xABCDEF)
        let back = try Self.roundTrip(content)
        #expect(back.screens[0].colorScheme == .dark)
        #expect(back.screens[0].root.children[0].style.textColorToken == .label)
        #expect(back.screens[0].root.children[0].style.textStyle == .largeTitle)
        #expect(back.screens[0].root.children[1].style.tintToken == .accent)
        #expect(back.screens[0].root.children[1].style.radiusToken == .large)
        #expect(back.settings.tokens.colors.accent.dark == RGBColor(hex: 0xABCDEF))
    }

    @Test func generatedCodeNamesTokensDynamicTypeAndTheScreenScheme() {
        var content = TreeContent()
        var screen = TreeScreen(name: "Night", origin: .zero, scale: 1, deviceID: nil)
        screen.colorScheme = .dark
        screen.root.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 16))
        var title = LayerNode(kind: .title)
        title.content.text = "Hello"
        title.style.textStyle = .title
        title.style.textColorToken = .label
        var button = LayerNode(kind: .button)
        button.content.text = "Continue"
        button.style.tintToken = .accent
        button.style.radiusToken = .medium
        screen.root.children = [title, button]
        content.screens = [screen]
        let code = SwiftUICodeGenerator.code(for: screen, in: SwiftUICodeGenerator.Context(content), settings: CodeSettings())
        #expect(code.contains(".font(.title") || code.contains(".font(.title.bold())") || code.contains(".font(.title)"))
        #expect(code.contains("DesignTokens.label"))
        #expect(code.contains("DesignTokens.accent"))
        #expect(code.contains("DesignTokens.cornerRadiusMedium"))
        #expect(code.contains(".preferredColorScheme(.dark)"))
        let tokens = SwiftUICodeGenerator.tokensFile(in: SwiftUICodeGenerator.Context(content)).source
        #expect(tokens.contains("static let accent"))
        #expect(tokens.contains("userInterfaceStyle"))
        var changed = content
        changed.settings.tokens.colors.accent.light = RGBColor(hex: 0x123456)
        let rewritten = SwiftUICodeGenerator.tokensFile(in: SwiftUICodeGenerator.Context(changed)).source
        #expect(rewritten.contains("0.07") || rewritten.contains("0.070") || rewritten != tokens)
        #expect(rewritten != tokens)
    }

    @Test func lookWordsBindTokensAndTextStyles() {
        var node = LayerNode(kind: .button)
        node.content.text = "Go"
        LookWords.look(from: ["token accent", "text token label", "radius token medium", "text style headline", "spacing large"])
            .apply(to: &node)
        #expect(node.style.tintToken == .accent)
        #expect(node.style.tint == nil)
        #expect(node.style.textColorToken == .label)
        #expect(node.style.radiusToken == .medium)
        #expect(node.style.textStyle == .headline)
        #expect(node.style.spacingToken == .large)
        LookWords.look(from: ["#FF0000", "18pt", "radius 4"]).apply(to: &node)
        #expect(node.style.tint == RGBColor(hex: 0xFF0000))
        #expect(node.style.fontSize == 18)
        #expect(node.style.cornerRadius == 4)
        #expect(node.resolvedTint(tokens: .standard, scheme: .light) == RGBColor(hex: 0xFF0000))
    }
}
