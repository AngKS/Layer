import SwiftUI

// The Format panel's property section: one control for each of the node's kind's properties that has one, built from
// the property rather than decided kind by kind: an on/off switch, a progress slider, a button's style, a list of words,
// a menu of a list's words, a number, words of a property's own and a symbol from the icon search.

/// One property's control in the Format panel.
enum PropertyControl: Equatable {
    case toggle(label: String)
    case percentSlider(label: String)
    /// Each choice word capitalised: "Filled".
    case segmented(label: String, options: [String])
    /// Rows of fields, with Add and Remove (`ListEditor`).
    case list(label: String, maximum: Int)
    /// A menu of the list's words (`IndexMenu`).
    case indexMenu(label: String, into: PropertyKey)
    /// A number field beside a stepper moving by `step` (`NumberEditor`). Optional: an empty field is none.
    case number(label: String, step: Double, isOptional: Bool)
    /// Words of their own, beside the node's text: a list row's detail.
    case textField(label: String)
    /// The Library's icon search (`SymbolSearchField`); "None" when optional.
    case symbolSearch(label: String, isOptional: Bool)
    /// Rows of a title and a symbol, with Add and Remove (`ItemsEditor`).
    case items(label: String, maximum: Int)

    /// A fraction from the panel's slider, to the nearest hundredth, as today.
    static func panelFraction(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    /// What the stepper beside a number (`NumberEditor`) sets it to, moved `delta` from `number` (nil for none), where
    /// `lowest` is the least its property takes: nil for none. It never goes down past `lowest`, where its rule would
    /// land it on that least (a step of 1 down to 0.001): an optional number with none stays none going down, and goes
    /// to none below its least, as typing 0 makes it; another stays where it is. Going up from none starts at one step.
    static func stepped(_ number: Double?, by delta: Double, isOptional: Bool, lowest: Double) -> Double? {
        if isOptional, number == nil, delta < 0 { return nil }
        let moved = (number ?? 0) + delta
        guard delta < 0, moved < lowest else { return moved }
        return isOptional ? nil : number
    }
}

extension PropertySpec {
    /// Its control in the panel's property section; nil for its text (its own section), and for shape and image (none
    /// yet).
    var formatControl: PropertyControl? {
        switch type {
        case .bool: .toggle(label: label)
        case .fraction: .percentSlider(label: label)
        case .choice(let words): .segmented(label: label, options: words.map(\.capitalized))
        case .texts(let maximum): .list(label: label, maximum: maximum)
        case .index(let list): .indexMenu(label: label, into: list)
        case .number(_, let step): .number(label: label, step: step ?? 1, isOptional: defaultValue == nil)
        // A text keyed `text` stays in the panel's text section.
        case .text: key == .text ? nil : .textField(label: label)
        case .symbol: .symbolSearch(label: label, isOptional: placeholder == nil)
        case .shape, .image: nil
        case .items(let maximum): .items(label: label, maximum: maximum)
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
        case .list(let label, let maximum):
            ListEditor(label: label, maximum: maximum, words: words(of: property.key)) { list in
                change { $0.set(property.key, to: .texts(list)) }
            }
        case .indexMenu(let label, let list):
            IndexMenu(label: label, words: words(of: list), chosen: index(of: property)) { index in
                change { $0.set(property.key, to: .number(Double(index))) }
            }
        case .number(let label, let step, let isOptional):
            NumberEditor(label: label, step: step, isOptional: isOptional, lowest: lowest(of: property),
                         number: number(of: property)) { number in
                change { $0.set(property.key, to: number.map(PropertyValue.number)) }
            }
        case .textField(let label):
            PanelRow(label) {
                TextField(label, text: Binding(
                    get: { if case .text(let words)? = node.content[property.key] { words } else { "" } },
                    set: { words in change { $0.set(property.key, to: words.isEmpty ? nil : .text(words)) } }
                ))
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 10))
            }
        case .symbolSearch(let label, let isOptional):
            SymbolSearchField(label: label, isOptional: isOptional,
                              chosen: node.content[property.key].flatMap { if case .text(let name) = $0 { name } else { nil } }) { name in
                change { $0.set(property.key, to: name.map(PropertyValue.text)) }
            }
        case .items(let label, let maximum):
            ItemsEditor(label: label, maximum: maximum, items: items(of: property)) { items in
                change { $0.set(property.key, to: .items(items)) }
            }
        }
    }

    /// The items a property reads as: held, else its default.
    private func items(of property: PropertySpec) -> [PropertyItem] {
        if case .items(let items)? = node.content.value(of: property) { items } else { [] }
    }

    /// The least a number property takes.
    private func lowest(of property: PropertySpec) -> Double {
        if case .number(let range, _) = property.type { range.lowerBound } else { -PropertySpec.largestNumber }
    }

    /// The number a property reads as, kept by its rule; nil for none.
    private func number(of property: PropertySpec) -> Double? {
        guard let value = node.content.value(of: property), case .number(let amount)? = property.kept(value) else { return nil }
        return amount
    }

    /// The words of the list `key` reads as: held, else its default.
    private func words(of key: PropertyKey) -> [String] {
        node.content.words(key, among: node.kind.spec.properties)
    }

    /// The position an index property reads as, kept within its list.
    private func index(of property: PropertySpec) -> Int {
        guard case .index(let list) = property.type, case .number(let index)? = node.content.value(of: property),
              index.isFinite else { return 0 }
        return Int(min(max(index.rounded(), 0), Double(max(words(of: list).count - 1, 0))))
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
/// (spec §8; plan 3, Task 5). A kind that stays pinned (a tab bar) shows it on and can't turn it off (plan 4, call 20).
struct PinToBottomToggle: View {
    @Environment(AppModel.self) private var model
    let node: LayerNode
    /// The panel's change: one undoable adjustment to the node.
    let change: ((inout LayerNode) -> Void) -> Void

    var body: some View {
        if model.store.isOnScreenItself(node.id) {
            let staysPinned = node.kind.spec.staysPinned
            Toggle("Pin to bottom", isOn: Binding(
                get: { staysPinned || node.pin != nil },
                set: { pinned in change { $0.pin = pinned ? .bottom : nil } }
            ))
            .disabled(staysPinned)
        }
    }
}
