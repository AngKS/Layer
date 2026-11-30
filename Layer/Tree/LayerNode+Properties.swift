import Foundation

// A node's content as a keyed store. The seven values a node has always held keep their stored fields, so layout and a
// node view's equality read them as they always have; any other key is held in `others`. By key, a value reads as the
// file writes it: an empty text, on, and a field with nothing in it read as no value, and what that means is the
// property's `defaultValue`.

extension LayerNode.Content {
    /// The seven fields, in `PropertyKey.slots` order.
    private enum Slot: Int, CaseIterable {
        case text, symbol, shape, imageID, isOn, value, buttonLook

        init?(_ key: PropertyKey) {
            switch key.rawValue {
            case "text": self = .text
            case "symbol": self = .symbol
            case "shape": self = .shape
            case "imageID": self = .imageID
            case "isOn": self = .isOn
            case "value": self = .value
            case "buttonLook": self = .buttonLook
            default: return nil
            }
        }

        var key: PropertyKey { PropertyKey.slots[rawValue] }
    }

    /// What `slot` holds, as the file writes it: the one rule for what is held.
    private func held(_ slot: Slot) -> PropertyValue? {
        switch slot {
        case .text: text.isEmpty ? nil : .text(text)
        case .symbol: symbol.map(PropertyValue.text)
        case .shape: shape.map(PropertyValue.shape)
        case .imageID: imageID.map(PropertyValue.image)
        case .isOn: isOn ? nil : .bool(false)
        case .value: value.map(PropertyValue.number)
        case .buttonLook: buttonLook.map { .text($0.rawValue) }
        }
    }

    /// Sets `slot` to `newValue`; nil clears it (an empty text, on, nothing). A value of the wrong case, or a choice word the
    /// field can't hold, leaves it as it is.
    private mutating func set(_ slot: Slot, to newValue: PropertyValue?) {
        switch (slot, newValue) {
        case (.text, nil): text = ""
        case (.text, .text(let words)?): text = words
        case (.symbol, nil): symbol = nil
        case (.symbol, .text(let name)?): symbol = name
        case (.shape, nil): shape = nil
        case (.shape, .shape(let kind)?): shape = kind
        case (.imageID, nil): imageID = nil
        case (.imageID, .image(let id)?): imageID = id
        case (.isOn, nil): isOn = true
        case (.isOn, .bool(let on)?): isOn = on
        case (.value, nil): self.value = nil
        case (.value, .number(let amount)?): self.value = amount
        case (.buttonLook, nil): buttonLook = nil
        case (.buttonLook, .text(let word)?): if let look = ButtonLook(rawValue: word) { buttonLook = look }
        default: break
        }
    }

    /// The value held for `key`, nil when none is. Setting a slot writes its field; nil clears it (an empty text, on,
    /// nil). A value of the wrong case for a slot, or a choice word its field can't hold, is ignored.
    subscript(key: PropertyKey) -> PropertyValue? {
        get {
            if let slot = Slot(key) { held(slot) } else { others[key] }
        }
        set {
            if let slot = Slot(key) { set(slot, to: newValue) } else { others[key] = newValue }
        }
    }

    /// Every key holding a value: the slots in `PropertyKey.slots` order, then `others` by key.
    var heldKeys: [PropertyKey] {
        Slot.allCases.compactMap { held($0) == nil ? nil : $0.key } + others.keys.sorted()
    }

    /// What `spec` reads as here: the value held, else its default.
    func value(of spec: PropertySpec) -> PropertyValue? {
        self[spec.key] ?? spec.defaultValue
    }

    /// Each held value with its key, in `heldKeys` order.
    func forEachHeld(_ body: (PropertyKey, PropertyValue) throws -> Void) rethrows {
        for slot in Slot.allCases {
            if let value = held(slot) { try body(slot.key, value) }
        }
        for key in others.keys.sorted() {
            if let value = others[key] { try body(key, value) }
        }
    }
}

extension LayerNode.Content {
    /// Keeps `specs`' values to each other: bounds in order (swapped), each `within` number between them, each index
    /// within its list (held, else default). A number or index that isn't finite is removed. A `within` number not held
    /// whose default falls outside its bounds holds the bound it is kept to, so every surface reads the same number:
    /// a new stepper "from 5 to 10" has value 5 to the canvas and the code, and to Get Design Layout and A2UI too.
    mutating func keepToEachOther(_ specs: [PropertySpec]) {
        for spec in specs {
            switch spec.type {
            case .number, .index:
                if case .number(let amount)? = self[spec.key], !amount.isFinite { self[spec.key] = nil }
            default:
                break
            }
        }
        for spec in specs {
            guard let bounds = spec.within else { continue }
            let lower = number(bounds.lower, among: specs), upper = number(bounds.upper, among: specs)
            if let low = lower, let high = upper, low > high {
                self[bounds.lower] = .number(high)
                self[bounds.upper] = .number(low)
            }
            if case .number(let amount)? = self[spec.key] {
                let (low, high) = (min(lower ?? amount, upper ?? amount), max(lower ?? amount, upper ?? amount))
                self[spec.key] = .number(min(max(amount, low), high))
            } else if case .number(let amount)? = spec.defaultValue, amount.isFinite {
                let (low, high) = (min(lower ?? amount, upper ?? amount), max(lower ?? amount, upper ?? amount))
                let kept = min(max(amount, low), high)
                if kept != amount { self[spec.key] = .number(kept) }
            }
        }
        for spec in specs {
            guard case .index(let listKey) = spec.type, case .number(let index)? = self[spec.key] else { continue }
            let last = max(count(listKey, among: specs) - 1, 0)
            self[spec.key] = .number(max(min(index.rounded(), Double(last)), 0))
        }
    }

    /// Sets `key` among `specs`, kept by its rule, then to the others: a bound set past the other moves the other to
    /// meet it; a `.text` word for an index is the position of that word in its list, ignoring case. False, and nothing
    /// changes, when `specs` has no such key or the value can't be kept.
    @discardableResult mutating func set(_ key: PropertyKey, to value: PropertyValue?, among specs: [PropertySpec]) -> Bool {
        guard let property = specs.first(where: { $0.key == key }) else { return false }
        guard var value else {
            self[key] = nil
            keepToEachOther(specs)
            return true
        }
        if case .index(let listKey) = property.type, case .text(let word) = value {
            guard let index = words(listKey, among: specs).firstIndex(where: {
                $0.caseInsensitiveCompare(word.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
            }) else { return false }
            value = .number(Double(index))
        }
        guard let kept = property.kept(value) else { return false }
        if case .number(let amount) = kept {
            for spec in specs {
                guard let bounds = spec.within else { continue }
                if bounds.lower == key, let upper = number(bounds.upper, among: specs), amount > upper {
                    store(.number(amount), for: bounds.upper, among: specs)
                }
                if bounds.upper == key, let lower = number(bounds.lower, among: specs), amount < lower {
                    store(.number(amount), for: bounds.lower, among: specs)
                }
            }
        }
        store(kept, for: key, among: specs)
        keepToEachOther(specs)
        return true
    }

    /// Stores `value` for `key`: a property beyond the seven set to its default is cleared instead, so that `none` is
    /// never written (plan 3, call 13).
    private mutating func store(_ value: PropertyValue, for key: PropertyKey, among specs: [PropertySpec]) {
        let isDefault = specs.first { $0.key == key }?.defaultValue == value
        self[key] = isDefault && !PropertyKey.slots.contains(key) ? nil : value
    }

    /// The number `key` reads as among `specs`: held, else its default; nil for none, or one that isn't finite.
    private func number(_ key: PropertyKey, among specs: [PropertySpec]) -> Double? {
        let value = self[key] ?? specs.first { $0.key == key }?.defaultValue
        guard case .number(let amount)? = value, amount.isFinite else { return nil }
        return amount
    }

    /// The words of the list `key` reads as among `specs`, held else default: a list's words, or its items' titles.
    func words(_ key: PropertyKey, among specs: [PropertySpec]) -> [String] {
        switch self[key] ?? specs.first(where: { $0.key == key })?.defaultValue {
        case .texts(let words)?: words
        case .items(let items)?: items.map(\.title)
        default: []
        }
    }

    private func count(_ key: PropertyKey, among specs: [PropertySpec]) -> Int {
        words(key, among: specs).count
    }
}

extension LayerNode {
    /// Sets a property the node's kind has, kept by its rule (`PropertySpec.kept`) and to its others
    /// (`Content.set(_:to:among:)`); leaves a key the kind doesn't have alone, and a value the rule can't keep (not a
    /// number, a word that isn't one of its words). Nil clears it, and so does a property beyond the seven set to its
    /// default, so that `none` is never written (plan 3, call 13). Whether it set anything.
    @discardableResult mutating func set(_ key: PropertyKey, to value: PropertyValue?) -> Bool {
        content.set(key, to: value, among: kind.spec.properties)
    }
}

extension LayerNode {
    /// The rule `key` is held to here: its block's property when this is a block's container, else its kind's, else the
    /// first the catalogue declares (`Catalogue.anyProperty`), so a value left where nothing has the property is still
    /// held to its key's rule. A stat row's count is its 2 to 4 stats, not a gallery's 1 to 24 images. Nil for a key
    /// nothing declares.
    func propertySpec(_ key: PropertyKey) -> PropertySpec? {
        block?.property(key)?.spec ?? kind.spec.property(key) ?? Catalogue.anyProperty(key)
    }

    /// The words its words key holds (`ComponentSpec.wordsKey`), as the outline and the canvas picture write them:
    /// its text, or a symbol's name; a list's words as `PropertySpec.words(for:)` writes them, held else its default;
    /// "" when none.
    var writtenWords: String {
        let spec = kind.spec
        if let property = spec.property(spec.wordsKey) {
            switch property.type {
            case .texts, .items:
                return content.value(of: property).map(property.words(for:)) ?? ""
            case .text, .bool, .fraction, .symbol, .shape, .image, .choice, .number, .index:
                break
            }
        }
        if case .text(let words)? = content[spec.wordsKey] { return words } else { return "" }
    }

    /// Sets its words key from `words` (`PropertySpec.value(fromWords:replacing:)`), kept to its other properties.
    /// False when it has no words property, or nothing is left.
    @discardableResult mutating func setWords(_ words: String) -> Bool {
        let spec = kind.spec
        guard let property = spec.property(spec.wordsKey),
              let value = property.value(fromWords: words, replacing: content.value(of: property)) else { return false }
        return set(property.key, to: value)
    }
}
