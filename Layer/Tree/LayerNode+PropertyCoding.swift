import Foundation

extension LayerNode.Content {
    init(properties decoder: any Decoder, types: [PropertyKey: PropertyType] = Catalogue.propertyTypes) throws {
        self.init()
        let container = try decoder.container(keyedBy: PropertyKey.self)
        for (key, type) in types {
            if let value = try Self.read(key, as: type, in: container) { self[key] = value }
        }
    }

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
