import SwiftUI

// The Format panel's property section: one control for each of the node's kind's properties that has one, built from
// the property rather than decided kind by kind. Today that is an on/off switch, a progress slider and a button's style.

/// One property's control in the Format panel.
enum PropertyControl: Equatable {
    case toggle(label: String)
    case percentSlider(label: String)
    /// Each choice word capitalised: "Filled".
    case segmented(label: String, options: [String])

    /// A fraction from the panel's slider, to the nearest hundredth, as today.
    static func panelFraction(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }
}

extension PropertySpec {
    /// Its control in the panel's property section; nil for text (its own section), for symbol, shape and image (none
    /// yet), and for plan 4's four types until the first kind that uses each.
    var formatControl: PropertyControl? {
        switch type {
        case .bool: .toggle(label: label)
        case .fraction: .percentSlider(label: label)
        case .choice(let words): .segmented(label: label, options: words.map(\.capitalized))
        case .text, .symbol, .shape, .image: nil
        // Plan 4: lists and selections get theirs with the segmented control (Task 5), numbers with the slider
        // (Task 6), items with the tab bar (Task 9).
        case .texts, .items, .number, .index: nil
        }
    }
}

/// The property section's controls for `node`, in its kind's order, where the three controls were. Each sets through
/// `LayerNode.set(_:to:)`, inside the panel's own `change`.
struct PropertyControls: View {
    let node: LayerNode
    /// The panel's change: one undoable adjustment to the node.
    let change: ((inout LayerNode) -> Void) -> Void

    var body: some View {
        ForEach(node.kind.spec.properties, id: \.key) { property in
            if let control = property.formatControl {
                self.control(control, for: property)
            }
        }
    }

    @ViewBuilder
    private func control(_ control: PropertyControl, for property: PropertySpec) -> some View {
        switch control {
        case .toggle(let label):
            Toggle(label, isOn: Binding(
                get: { node.content.value(of: property) == .bool(true) },
                set: { on in change { $0.set(property.key, to: .bool(on)) } }
            ))
        case .percentSlider(let label):
            let amount = fraction(of: property)
            PanelRow(label) {
                Slider(value: Binding(
                    get: { amount },
                    set: { value in change { $0.set(property.key, to: .number(PropertyControl.panelFraction(value))) } }
                ), in: 0...1)
                Text(amount, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
            }
        case .segmented(let label, _):
            if case .choice(let words) = property.type {
                Picker(label, selection: Binding(
                    get: { chosen(of: property) ?? words.first ?? "" },
                    set: { word in change { $0.set(property.key, to: .text(word)) } }
                )) {
                    ForEach(words, id: \.self) { word in
                        Text(word.capitalized).tag(word)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
    }

    /// What a fraction property reads as, kept by its rule: 0...1, and none for a number that isn't one.
    private func fraction(of property: PropertySpec) -> Double {
        guard let value = node.content.value(of: property), case .number(let amount)? = property.kept(value) else { return 0 }
        return amount
    }

    /// The word a choice property reads as.
    private func chosen(of property: PropertySpec) -> String? {
        if case .text(let word)? = node.content.value(of: property) { word } else { nil }
    }
}

/// "Pin to bottom": shown for a screen root's own child, leaf or container; sets `node.pin` in the panel's `change`
/// (spec §8; plan 3, Task 5).
struct PinToBottomToggle: View {
    @Environment(AppModel.self) private var model
    let node: LayerNode
    /// The panel's change: one undoable adjustment to the node.
    let change: ((inout LayerNode) -> Void) -> Void

    var body: some View {
        if model.store.isOnScreenItself(node.id) {
            Toggle("Pin to bottom", isOn: Binding(
                get: { node.pin != nil },
                set: { pinned in change { $0.pin = pinned ? .bottom : nil } }
            ))
        }
    }
}
