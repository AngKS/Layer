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

extension LayerNode {
    /// Sets a property the node's kind has, kept by its rule (`PropertySpec.kept`); leaves a key the kind doesn't have
    /// alone, and a value the rule can't keep (not a number, a word that isn't one of its words). Nil clears it, and so
    /// does a property beyond the seven set to its default, so that `none` is never written (plan 3, call 13).
    /// Whether it set anything.
    @discardableResult mutating func set(_ key: PropertyKey, to value: PropertyValue?) -> Bool {
        guard let property = kind.spec.property(key) else { return false }
        guard let value else {
            content[key] = nil
            return true
        }
        guard let kept = property.kept(value) else { return false }
        content[key] = kept == property.defaultValue && !PropertyKey.slots.contains(key) ? nil : kept
        return true
    }
}

extension LayerNode {
    /// The words its words key holds (`ComponentSpec.wordsKey`), as the outline and the canvas picture write them:
    /// its text, or a symbol's name; "" when none.
    var writtenWords: String {
        if case .text(let words)? = content[kind.spec.wordsKey] { words } else { "" }
    }
}
