import Foundation

// A node's properties in the file: each a flat key among the node's own, written as the typed field always wrote it (a
// string, a bool, a number, a shape's name or an identifier), and left out when nothing is held.

extension LayerNode.Content {
    /// Reads each key of `types` present in the object `decoder` reads. A value of the wrong shape, or a choice word not
    /// among its words, throws, as a typed field does, so the node is kept whole as unread. `ink` is never read.
    init(properties decoder: any Decoder, types: [PropertyKey: PropertyType] = Catalogue.propertyTypes) throws {
        self.init()
        let container = try decoder.container(keyedBy: PropertyKey.self)
        for (key, type) in types {
            if let value = try Self.read(key, as: type, in: container) { self[key] = value }
        }
    }

    /// A key is read by its storage (call 2): one way wherever it is declared. A choice word must be among its words.
    private static func read(_ key: PropertyKey, as type: PropertyType,
                             in container: KeyedDecodingContainer<PropertyKey>) throws -> PropertyValue? {
        if case .choice(let words) = type {
            guard let word = try container.decodeIfPresent(String.self, forKey: key) else { return nil }
            guard words.contains(word) else {
                throw DecodingError.dataCorruptedError(forKey: key, in: container,
                                                       debugDescription: "Unknown \(key.rawValue) \(word)")
            }
            return .text(word)
        }
        switch type.storage {
        case .text:
            return try container.decodeIfPresent(String.self, forKey: key).map(PropertyValue.text)
        case .bool:
            return try container.decodeIfPresent(Bool.self, forKey: key).map(PropertyValue.bool)
        case .number:
            return try container.decodeIfPresent(Double.self, forKey: key).map(PropertyValue.number)
        case .shape:
            return try container.decodeIfPresent(ShapeKind.self, forKey: key).map(PropertyValue.shape)
        case .image:
            return try container.decodeIfPresent(UUID.self, forKey: key).map(PropertyValue.image)
        case .texts:
            return try container.decodeIfPresent([String].self, forKey: key).map(PropertyValue.texts)
        case .items:
            return try container.decodeIfPresent([PropertyItem].self, forKey: key).map(PropertyValue.items)
        }
    }

    /// Writes every held value as a flat key of the object `encoder` writes.
    func encodeProperties(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: PropertyKey.self)
        try forEachHeld { key, value in
            switch value {
            case .text(let words): try container.encode(words, forKey: key)
            case .bool(let on): try container.encode(on, forKey: key)
            case .number(let amount): try container.encode(amount, forKey: key)
            case .shape(let kind): try container.encode(kind, forKey: key)
            case .image(let id): try container.encode(id, forKey: key)
            case .texts(let words): try container.encode(words, forKey: key)
            case .items(let items): try container.encode(items, forKey: key)
            }
        }
    }
}

extension LayerNode.Content {
    /// What `encodeProperties(to:)` writes, as A2UI's `@metadata.extensions.layer.content`; a number that isn't finite is
    /// left out. Held values are written as the file writes them: a shape by its name, a picture by its identifier.
    var propertiesObject: [String: Any] {
        var object: [String: Any] = [:]
        forEachHeld { key, value in
            switch value {
            case .text(let words): object[key.rawValue] = words
            case .bool(let on): object[key.rawValue] = on
            case .number(let amount): if amount.isFinite { object[key.rawValue] = amount }
            case .shape(let kind): object[key.rawValue] = kind.rawValue
            case .image(let id): object[key.rawValue] = id.uuidString
            case .texts(let words): object[key.rawValue] = words
            case .items(let items): object[key.rawValue] = items.map { ["symbol": $0.symbol, "title": $0.title] }
            }
        }
        return object
    }
}
