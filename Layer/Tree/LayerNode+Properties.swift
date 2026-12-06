import Foundation

extension LayerNode.Content {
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

    subscript(key: PropertyKey) -> PropertyValue? {
        get {
            if let slot = Slot(key) { held(slot) } else { others[key] }
        }
        set {
            if let slot = Slot(key) { set(slot, to: newValue) } else { others[key] = newValue }
        }
    }

    var heldKeys: [PropertyKey] {
        Slot.allCases.compactMap { held($0) == nil ? nil : $0.key } + others.keys.sorted()
    }

    func value(of spec: PropertySpec) -> PropertyValue? {
        self[spec.key] ?? spec.defaultValue
    }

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

    private mutating func store(_ value: PropertyValue, for key: PropertyKey, among specs: [PropertySpec]) {
        let isDefault = specs.first { $0.key == key }?.defaultValue == value
        self[key] = isDefault && !PropertyKey.slots.contains(key) ? nil : value
    }

    private func number(_ key: PropertyKey, among specs: [PropertySpec]) -> Double? {
        let value = self[key] ?? specs.first { $0.key == key }?.defaultValue
        guard case .number(let amount)? = value, amount.isFinite else { return nil }
        return amount
    }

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
    @discardableResult mutating func set(_ key: PropertyKey, to value: PropertyValue?) -> Bool {
        content.set(key, to: value, among: kind.spec.properties)
    }
}

extension LayerNode {
    func propertySpec(_ key: PropertyKey) -> PropertySpec? {
        block?.property(key)?.spec ?? kind.spec.property(key) ?? Catalogue.anyProperty(key)
    }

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

    @discardableResult mutating func setWords(_ words: String) -> Bool {
        let spec = kind.spec
        guard let property = spec.property(spec.wordsKey),
              let value = property.value(fromWords: words, replacing: content.value(of: property)) else { return false }
        return set(property.key, to: value)
    }
}
