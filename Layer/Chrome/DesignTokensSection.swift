import SwiftUI

struct DesignTokensSection: View {
    @Environment(AppModel.self) private var model
    @State private var rhythmDraft = ""
    @FocusState private var isTypingRhythm: Bool

    var body: some View {
        let tokens = model.store.tree.settings.tokens
        VStack(alignment: .leading, spacing: 0) {
            PanelSection {
                Text("Design Tokens")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                PanelRow("Rhythm") {
                    TextField("8, 12, 16, 24, 32", text: $rhythmDraft)
                        .keyboardType(.numbersAndPunctuation)
                        .focused($isTypingRhythm)
                        .onSubmit { isTypingRhythm = false }
                        .font(.system(size: 14).monospacedDigit())
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 10))
                        .accessibilityLabel("Rhythm")
                }
            }

            PanelSection {
                PanelRow("Card") {
                    size("P", "Card padding", \.card.padding, of: tokens)
                    size("R", "Card radius", \.card.radius, of: tokens)
                    ColorField(label: "Card fill", color: Binding(
                        get: { tokens.card.fill },
                        set: { fill in Self.edit(model) { $0.card.fill = fill } }
                    ))
                    ColorField(label: "Card fill dark", color: Binding(
                        get: { tokens.card.fillDark },
                        set: { fill in Self.edit(model) { $0.card.fillDark = fill } }
                    ))
                }
                PanelRow("Accent") {
                    ColorField(label: "Accent", color: Binding(
                        get: { tokens.colors.accent.light },
                        set: { colour in Self.edit(model) { $0.colors.accent.light = colour } }
                    ))
                    ColorField(label: "Accent dark", color: Binding(
                        get: { tokens.colors.accent.dark },
                        set: { colour in Self.edit(model) { $0.colors.accent.dark = colour } }
                    ))
                }
                PanelRow("Label") {
                    ColorField(label: "Label", color: Binding(
                        get: { tokens.colors.label.light },
                        set: { colour in Self.edit(model) { $0.colors.label.light = colour } }
                    ))
                    ColorField(label: "Label dark", color: Binding(
                        get: { tokens.colors.label.dark },
                        set: { colour in Self.edit(model) { $0.colors.label.dark = colour } }
                    ))
                }
                PanelRow("Background") {
                    ColorField(label: "Background", color: Binding(
                        get: { tokens.colors.background.light },
                        set: { colour in Self.edit(model) { $0.colors.background.light = colour } }
                    ))
                    ColorField(label: "Background dark", color: Binding(
                        get: { tokens.colors.background.dark },
                        set: { colour in Self.edit(model) { $0.colors.background.dark = colour } }
                    ))
                }
                PanelRow("Text") {
                    size("T", "Title size", \.textSizes.title, of: tokens)
                    size("B", "Body size", \.textSizes.body, of: tokens)
                    size("Aa", "Text size", \.textSizes.text, of: tokens)
                }
                let isStandard = tokens == Self.standard(keeping: tokens)
                Button("Reset Tokens", systemImage: "arrow.counterclockwise") { Self.reset(model) }
                    .foregroundStyle(isStandard ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.tint))
                    .disabled(isStandard)
            }
        }
        .numberFieldsOfAForm(model)
        .onAppear { rhythmDraft = Self.text(of: tokens.rhythm) }
        .onChange(of: tokens.rhythm) { _, rhythm in
            if !isTypingRhythm { rhythmDraft = Self.text(of: rhythm) }
        }
        .onChange(of: isTypingRhythm) { _, typing in
            if !typing { keepRhythm(typed: rhythmDraft, over: tokens.rhythm) }
        }
        .onDisappear {
            if isTypingRhythm { keepRhythm(typed: rhythmDraft, over: tokens.rhythm) }
        }
    }

    private func keepRhythm(typed text: String, over rhythm: [CGFloat]) {
        let read = Self.rhythm(typed: text)
        if read != rhythm { Self.edit(model) { $0.rhythm = read } }
        rhythmDraft = Self.text(of: read)
    }

    private func size(_ unit: String, _ label: String, _ keyPath: WritableKeyPath<DesignTokens, CGFloat>,
                      of tokens: DesignTokens) -> some View {
        NumberField(unit, label: label, value: Binding(
            get: { tokens[keyPath: keyPath] },
            set: { value in Self.edit(model) { $0[keyPath: keyPath] = value } }
        ), range: 1...400)
    }

    static func edit(_ model: AppModel, _ change: (inout DesignTokens) -> Void) {
        model.adjusting {
            model.store.updateCanvas { settings in
                change(&settings.tokens)
                settings.tokens = settings.tokens.asRead
            }
        }
    }

    static func reset(_ model: AppModel) {
        edit(model) { $0 = standard(keeping: $0) }
    }

    private static func standard(keeping tokens: DesignTokens) -> DesignTokens {
        var standard = DesignTokens.standard
        standard.unknownKeys = tokens.unknownKeys
        return standard
    }

    static func text(of rhythm: [CGFloat]) -> String {
        rhythm.map { $0 == $0.rounded() && abs($0) < 1e15 ? String(Int($0)) : String(Double($0)) }.joined(separator: ", ")
    }

    static func rhythm(typed text: String) -> [CGFloat] {
        let numbers = text.split { $0 == "," || $0.isWhitespace }.compactMap { Double($0) }.map { CGFloat($0) }
        return DesignTokens.reading(rhythm: numbers)
    }
}
