import SwiftUI

struct DescribeScreenPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var description = ""
    @State private var problem: String?
    @FocusState private var isFocused: Bool

    static let title = "Describe a Screen"
    static let symbol = "wand.and.sparkles"
    static let examples: [(name: String, description: String)] = [
        ("Recipe", "A recipe page with a large photo, a list of ingredients and a Start Cooking button"),
        ("Habit tracker", "A weekly habit tracker with a progress summary and five habits to tick off"),
        ("Checkout", "A checkout page with the order summary, a delivery address, a card and a Pay button"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(Self.title)
                .font(.headline)
            TextField("What should it show, and what can people do there?", text: $description, axis: .vertical)
                .lineLimit(3...6)
                .focused($isFocused)
                .padding(12)
                .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 12))
                .accessibilityLabel(Self.title)
            examples
            if let problem {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: generate) {
                Label("Generate", systemImage: Self.symbol)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!canGenerate)
        }
        .padding(20)
        .frame(idealWidth: 380, maxWidth: .infinity, alignment: .leading)
        .presentationDetents([.medium])
        .onAppear {
            if case .unavailable(let reason) = model.modelChoice.sketchProvider.readiness() { problem = reason }
            isFocused = true
        }
    }

    private var examples: some View {
        HStack(spacing: 8) {
            ForEach(Self.examples, id: \.name) { example in
                Button(example.name) { description = example.description }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .font(.subheadline)
                    .lineLimit(1)
                    .accessibilityHint("Fills in an example")
            }
        }
    }

    private var canGenerate: Bool {
        problem == nil && !model.isGenerating && !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func generate() {
        dismiss()
        model.generateScreen(from: description)
    }
}

struct DescribeScreenButton: View {
    @Environment(AppModel.self) private var model
    let isNamed: Bool

    var body: some View {
        if isNamed {
            Button { model.isDescribingScreen = true } label: {
                Label(DescribeScreenPanel.title, systemImage: DescribeScreenPanel.symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(Theme.accent.color, in: .capsule)
                    .frame(height: 44)
                    .contentShape(.capsule)
                    .contentShape(.hoverEffect, .capsule)
                    .hoverEffect(.highlight)
            }
            .buttonStyle(.plain)
        } else {
            ToolButton(symbol: DescribeScreenPanel.symbol, label: DescribeScreenPanel.title, isActive: model.isDescribingScreen) {
                model.isDescribingScreen = true
            }
        }
    }
}

struct DescribeScreenPrompt: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isCompactWidth, model.isWaitingForAFirstScreen {
            Button { model.isDescribingScreen = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: DescribeScreenPanel.symbol)
                        .foregroundStyle(Theme.accent.color)
                    Text("Describe a screen to start…")
                        .foregroundStyle(.secondary)
                }
                .font(.system(size: 17))
                .padding(.horizontal, 18)
                .frame(height: 44)
                .contentShape(.capsule)
                .contentShape(.hoverEffect, .capsule)
                .hoverEffect(.highlight)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular, in: .capsule)
            .accessibilityLabel("Describe a screen to start")
            .reportsChromeFrame("describe screen", to: model)
            .transition(.opacity)
        }
    }
}

extension View {
    func describesScreens(in model: AppModel) -> some View {
        popover(isPresented: Binding(get: { model.isDescribingScreen }, set: { model.isDescribingScreen = $0 }), arrowEdge: .top) {
            DescribeScreenPanel()
                .onEscape { model.escape() }
                .environment(model)
        }
    }
}
