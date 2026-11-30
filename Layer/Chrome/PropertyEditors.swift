import SwiftUI

// The Format panel's editors for plan 4's property types: a list of words edited row by row, a menu of a list's words
// for the one chosen, a number, a symbol from the Library's icon search, and a tab bar's items, each a title and a
// symbol. Each writes through `LayerNode.set(_:to:)` inside the panel's `change`.

/// What a list's editor may do: add a word up to its maximum, and remove one while more than one is left, so the list is
/// never emptied.
enum ListEditing {
    /// The word a new row starts with: "Option <count + 1>".
    static func newWord(after list: [String]) -> String {
        "Option \(list.count + 1)"
    }

    /// The item a new row of items starts as: "Tab <count + 1>", with `TabSymbols.fallback`.
    static func newItem(after items: [PropertyItem]) -> PropertyItem {
        PropertyItem(title: "Tab \(items.count + 1)", symbol: TabSymbols.fallback)
    }

    static func canAdd(_ count: Int, maximum: Int) -> Bool {
        count < maximum
    }

    /// More than one: a list is never emptied.
    static func canRemove(_ count: Int) -> Bool {
        count > 1
    }

    /// One of a list's words, as its rows are named: "Segments" gives "Segment".
    static func singular(of label: String) -> String {
        label.hasSuffix("s") ? String(label.dropLast()) : label
    }
}

/// A list of words: a field for each, named "<Word> 1", "<Word> 2", …, with Add and Remove.
struct ListEditor: View {
    let label: String
    let maximum: Int
    let words: [String]
    /// Sets the list, kept by its property's rule.
    let set: ([String]) -> Void

    private var word: String { ListEditing.singular(of: label) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
            ForEach(Array(words.enumerated()), id: \.offset) { index, written in
                HStack(spacing: 8) {
                    ListWordField(name: "\(word) \(index + 1)", word: written) { typed in
                        var list = words
                        guard list.indices.contains(index) else { return }
                        list[index] = typed
                        set(list)
                    }
                    Button {
                        var list = words
                        guard ListEditing.canRemove(list.count), list.indices.contains(index) else { return }
                        list.remove(at: index)
                        set(list)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!ListEditing.canRemove(words.count))
                    .accessibilityLabel("Remove \(word.lowercased()) \(index + 1)")
                }
            }
            Button {
                guard ListEditing.canAdd(words.count, maximum: maximum) else { return }
                set(words + [ListEditing.newWord(after: words)])
            } label: {
                Label("Add \(word.lowercased())", systemImage: "plus")
            }
            .buttonStyle(.borderless)
            .disabled(!ListEditing.canAdd(words.count, maximum: maximum))
        }
    }
}

/// One word of a list, typed over. A word is set as it is typed, but an empty one isn't: the list would lose the row being
/// typed in. Leaving it empty keeps the word it had.
private struct ListWordField: View {
    let name: String
    let word: String
    let set: (String) -> Void
    @State private var typed: String

    init(name: String, word: String, set: @escaping (String) -> Void) {
        self.name = name
        self.word = word
        self.set = set
        _typed = State(initialValue: word)
    }

    var body: some View {
        TextField(name, text: $typed)
            .accessibilityLabel(name)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 8))
            .onChange(of: typed) { _, now in
                if !now.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, now != word { set(now) }
            }
            .onChange(of: word) { _, now in
                if now != typed { typed = now }
            }
            .onSubmit {
                if typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { typed = word }
            }
    }
}

/// Which of a list's words is chosen, from a menu of them.
struct IndexMenu: View {
    let label: String
    let words: [String]
    let chosen: Int
    let choose: (Int) -> Void

    var body: some View {
        PanelRow(label) {
            Menu {
                ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                    Button(word) { choose(index) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(words.indices.contains(chosen) ? words[chosen] : "")
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote)
                }
            }
            .accessibilityLabel(label)
            .accessibilityValue(words.indices.contains(chosen) ? words[chosen] : "")
        }
    }
}

/// A number typed over in the panel's field, beside a stepper that moves it by `step`, never down past `lowest`
/// (`PropertyControl.stepped`). An optional one with none shows an empty field; typed empty, or 0, it is none again.
struct NumberEditor: View {
    let label: String
    let step: Double
    let isOptional: Bool
    /// The least its property takes.
    let lowest: Double
    let number: Double?
    /// Sets the number, kept by its property's rule; nil for none.
    let set: (Double?) -> Void

    var body: some View {
        PanelRow(label) {
            if isOptional {
                OptionalNumberField(label: label, number: number, set: set)
            } else {
                NumberField("", label: label, value: Binding(
                    get: { CGFloat(number ?? 0) },
                    set: { typed in set(Double(typed)) }
                ), range: CGFloat(-PropertySpec.largestNumber)...CGFloat(PropertySpec.largestNumber))
            }
            Stepper(label, onIncrement: { move(by: step) }, onDecrement: { move(by: -step) })
                .labelsHidden()
                .fixedSize()
        }
    }

    private func move(by delta: Double) {
        let moved = PropertyControl.stepped(number, by: delta, isOptional: isOptional, lowest: lowest)
        if moved != number { set(moved) }
    }
}

/// A number that may be none: typed, it is set as typing ends; left empty, it is none.
private struct OptionalNumberField: View {
    let label: String
    let number: Double?
    let set: (Double?) -> Void
    @State private var typed = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        TextField(label, text: $typed, prompt: Text("None"))
            .keyboardType(.numbersAndPunctuation)
            .focused($isEditing)
            .accessibilityLabel(label)
            .font(.system(size: 14).monospacedDigit())
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 10))
            .onAppear { typed = number.map(NumberWords.words) ?? "" }
            .onChange(of: number) { _, now in if !isEditing { typed = now.map(NumberWords.words) ?? "" } }
            .onSubmit(commit)
            .onChange(of: isEditing) { _, editing in if !editing { commit() } }
    }

    private func commit() {
        let words = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = NumberWords.number(words).flatMap { $0 == 0 ? nil : $0 }
        if now != number { set(now) }
        if now == nil { typed = "" }
    }
}

/// The symbols the Library's Icons tab finds.
enum SymbolSearch {
    /// The symbols the Library's Icons tab finds for `search`, in its order; the whole catalogue for "".
    static func symbols(matching search: String) -> [String] {
        AssetLibrary.matching(search, in: .icons).compactMap { asset in
            if case .symbol(let name) = asset.content { name } else { nil }
        }
    }
}

/// A symbol chosen with the Library's icon search: a search field, and the symbols it finds as buttons, each named by
/// its symbol. An optional one offers None.
struct SymbolSearchField: View {
    let label: String
    let isOptional: Bool
    let chosen: String?
    /// Sets the symbol; nil for none.
    let choose: (String?) -> Void
    @State private var search = ""

    /// As many as the panel shows at once.
    private static let shown = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(label)
                Spacer(minLength: 0)
                if let chosen {
                    Image(systemName: SystemSymbol.resolve(chosen))
                        .accessibilityLabel("\(label): \(chosen)")
                }
            }
            TextField(label, text: $search, prompt: Text("Search symbols"))
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isSearchField)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 10))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 36), spacing: 4)], spacing: 4) {
                if isOptional {
                    Button { choose(nil) } label: {
                        Image(systemName: "nosign")
                            .frame(width: 36, height: 36)
                            .background(chosen == nil ? Color.accentColor.opacity(0.15) : .clear, in: .rect(cornerRadius: 8))
                    }
                    .accessibilityLabel("None")
                }
                ForEach(Array(SymbolSearch.symbols(matching: search).prefix(Self.shown)), id: \.self) { name in
                    Button { choose(name) } label: {
                        Image(systemName: name)
                            .frame(width: 36, height: 36)
                            .background(chosen == name ? Color.accentColor.opacity(0.15) : .clear, in: .rect(cornerRadius: 8))
                    }
                    .accessibilityLabel(name)
                }
            }
            .buttonStyle(.borderless)
        }
    }
}

/// A tab bar's items: each row a title field, a button showing its symbol that opens the Library's icon search
/// (`SymbolSearchField`), and Remove; Add makes "Tab <n>" with `TabSymbols.fallback`. Never emptied.
struct ItemsEditor: View {
    let label: String
    let maximum: Int
    let items: [PropertyItem]
    /// Sets the items, kept by their property's rule.
    let set: ([PropertyItem]) -> Void
    /// The row whose symbol is being chosen.
    @State private var choosing: Int?

    private var word: String { ListEditing.singular(of: label) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(spacing: 8) {
                    Button {
                        choosing = index
                    } label: {
                        Image(systemName: SystemSymbol.resolve(item.symbol))
                            .frame(width: 32, height: 32)
                            .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 8))
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(word) \(index + 1) symbol")
                    .accessibilityValue(item.symbol)
                    .popover(isPresented: Binding(get: { choosing == index }, set: { if !$0 { choosing = nil } })) {
                        SymbolSearchField(label: "\(word) \(index + 1) symbol", isOptional: false, chosen: item.symbol) { name in
                            guard let name else { return }
                            change(index) { $0.symbol = name }
                            choosing = nil
                        }
                        .padding()
                        .frame(width: 300)
                    }
                    ListWordField(name: "\(word) \(index + 1)", word: item.title) { typed in
                        change(index) { $0.title = typed }
                    }
                    Button {
                        var list = items
                        guard ListEditing.canRemove(list.count), list.indices.contains(index) else { return }
                        list.remove(at: index)
                        set(list)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!ListEditing.canRemove(items.count))
                    .accessibilityLabel("Remove \(word.lowercased()) \(index + 1)")
                }
            }
            Button {
                guard ListEditing.canAdd(items.count, maximum: maximum) else { return }
                set(items + [ListEditing.newItem(after: items)])
            } label: {
                Label("Add \(word.lowercased())", systemImage: "plus")
            }
            .buttonStyle(.borderless)
            .disabled(!ListEditing.canAdd(items.count, maximum: maximum))
        }
    }

    /// Sets the item at `index`, changed by `edit`.
    private func change(_ index: Int, _ edit: (inout PropertyItem) -> Void) {
        var list = items
        guard list.indices.contains(index) else { return }
        edit(&list[index])
        set(list)
    }
}
