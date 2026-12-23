import SwiftUI

enum PropertyControl: Equatable {
    case toggle(label: String)
    case percentSlider(label: String)
    case segmented(label: String, options: [String])
    case list(label: String, maximum: Int)
    case indexMenu(label: String, into: PropertyKey)
    case number(label: String, step: Double, isOptional: Bool)
    case textField(label: String)
    case symbolSearch(label: String, isOptional: Bool)
    case items(label: String, maximum: Int)

    static func panelFraction(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    static func stepped(_ number: Double?, by delta: Double, isOptional: Bool, lowest: Double) -> Double? {
        if isOptional, number == nil, delta < 0 { return nil }
        let moved = (number ?? 0) + delta
        guard delta < 0, moved < lowest else { return moved }
        return isOptional ? nil : number
    }
}

extension PropertySpec {
    static func choiceName(_ word: String) -> String {
        word.prefix(1).uppercased() + word.dropFirst()
    }

    var formatControl: PropertyControl? {
        switch type {
        case .bool: .toggle(label: label)
        case .fraction: .percentSlider(label: label)
        case .choice(let words): .segmented(label: label, options: words.map(PropertySpec.choiceName))
        case .texts(let maximum): .list(label: label, maximum: maximum)
        case .index(let list): .indexMenu(label: label, into: list)
        case .number(_, let step): .number(label: label, step: step ?? 1, isOptional: defaultValue == nil)
        case .text: key == .text ? nil : .textField(label: label)
        case .symbol: .symbolSearch(label: label, isOptional: placeholder == nil)
        case .shape, .image: nil
        case .items(let maximum): .items(label: label, maximum: maximum)
        }
    }
}

struct PropertyControls: View {
    let node: LayerNode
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
                let word = Binding(
                    get: { chosen(of: property) ?? words.first ?? "" },
                    set: { word in change { $0.set(property.key, to: .text(word)) } }
                )
                let choices = ForEach(words, id: \.self) { Text(PropertySpec.choiceName($0)).tag($0) }
                if PanelSegments.fit(words.map(PropertySpec.choiceName)) {
                    Picker(label, selection: word) { choices }
                        .pickerStyle(.segmented)
                } else {
                    PanelRow(label) {
                        PanelMenu(label, shown: PropertySpec.choiceName(word.wrappedValue), selection: word) { choices }
                    }
                }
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

    private func items(of property: PropertySpec) -> [PropertyItem] {
        if case .items(let items)? = node.content.value(of: property) { items } else { [] }
    }

    private func lowest(of property: PropertySpec) -> Double {
        if case .number(let range, _) = property.type { range.lowerBound } else { -PropertySpec.largestNumber }
    }

    private func number(of property: PropertySpec) -> Double? {
        guard let value = node.content.value(of: property), case .number(let amount)? = property.kept(value) else { return nil }
        return amount
    }

    private func words(of key: PropertyKey) -> [String] {
        node.content.words(key, among: node.kind.spec.properties)
    }

    private func index(of property: PropertySpec) -> Int {
        guard case .index(let list) = property.type, case .number(let index)? = node.content.value(of: property),
              index.isFinite else { return 0 }
        return Int(min(max(index.rounded(), 0), Double(max(words(of: list).count - 1, 0))))
    }

    private func fraction(of property: PropertySpec) -> Double {
        guard let value = node.content.value(of: property), case .number(let amount)? = property.kept(value) else { return 0 }
        return amount
    }

    private func chosen(of property: PropertySpec) -> String? {
        if case .text(let word)? = node.content.value(of: property) { word } else { nil }
    }
}

struct PinToBottomToggle: View {
    @Environment(AppModel.self) private var model
    let node: LayerNode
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
