import SwiftUI
import UIKit

struct PanelMenu<Choice: Hashable, Choices: View>: View {
    let label: String
    let shown: String
    @Binding var selection: Choice
    @ViewBuilder var choices: Choices

    init(_ label: String, shown: String, selection: Binding<Choice>, @ViewBuilder choices: () -> Choices) {
        self.label = label
        self.shown = shown
        _selection = selection
        self.choices = choices()
    }

    var body: some View {
        Menu {
            Picker(label, selection: $selection) { choices }
                .pickerStyle(.inline)
                .labelsHidden()
        } label: {
            HStack(spacing: 4) {
                Text(shown)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote)
            }
            .foregroundStyle(.tint)
            .frame(minHeight: 32)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(shown)
    }
}

@MainActor
enum PanelSegments {
    static let room: CGFloat = 264
    private static let inset: CGFloat = 20

    static func fit(_ titles: [String], in room: CGFloat = room) -> Bool {
        let font = UIFont.systemFont(ofSize: UIFont.systemFontSize, weight: .semibold)
        let widest = titles.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return (widest + inset) * CGFloat(titles.count) <= room
    }
}

extension View {
    func onEscape(_ action: @escaping () -> Void) -> some View {
        onKeyPress(.escape) {
            action()
            return .handled
        }
        .background {
            Button("Close", action: action)
                .keyboardShortcut(.escape, modifiers: [])
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
