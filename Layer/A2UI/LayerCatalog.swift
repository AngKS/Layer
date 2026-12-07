import A2UICore
import A2UIJSON
import BasicCatalog
import Foundation
import JSONSchema

enum LayerCatalog {
    static let id = "urn:layer:a2ui:catalog:1"

    static var basicID: String { BasicCatalog.catalogURI(version: .v10) }

    static let componentNames = layerComponents.map(\.name)

    static let catalog: AnyCatalog = {
        let basic = BasicCatalog.makeCatalog(version: .v10)
        let kept = basic.components.keys.map { DerivedCatalogEntry<AnyComponentAPI>.keep($0) }
        do {
            let added = layerComponents + blocks.map(component(for:)) + flatKinds.map(flatComponent(for:))
            return try basic.derive(id: id, components: kept + added.map { .add($0) })
        } catch {
            preconditionFailure("Layer's A2UI catalogue can't be built: \(error)")
        }
    }()

    private static let layerComponents = handWritten + kindComponents

    private static let kindComponents: [AnyComponentAPI] = {
        let basic = Set(BasicCatalog.makeCatalog(version: .v10).components.keys)
        let written = Set(handWritten.map(\.name))
        var seen: Set<String> = []
        return ElementKind.allCases.compactMap { kind in
            guard let name = kind.spec.a2ui?.component, !basic.contains(name), !written.contains(name),
                  seen.insert(name).inserted else { return nil }
            return component(for: kind)
        }
    }()

    private static let handWritten = [
        component("LayerGrid", "Children in a grid of equal columns, filled row by row.",
                  required: ["children", "columns"], properties: """
            "children": { "$ref": "\(ref("ChildList"))" },
            "columns": { "type": "integer", "minimum": 1, "maximum": 12 },
            "columnSpacing": { "type": "number", "minimum": 0 },
            "rowSpacing": { "type": "number", "minimum": 0 }
            """),
        component("LayerOverlay", "Children stacked back to front, each aligned in the overlay.",
                  required: ["children"], properties: """
            "children": { "$ref": "\(ref("ChildList"))" },
            "horizontal": { "type": "string", "enum": ["start", "center", "end"], "default": "center" },
            "vertical": { "type": "string", "enum": ["start", "center", "end"], "default": "center" }
            """),
        component("LayerFree", "Children placed where they were put, as in a sketch.",
                  required: ["children"], properties: """
            "children": { "$ref": "\(ref("ChildList"))" }
            """),
        component("LayerToggle", "An on/off switch with a label.",
                  required: ["label", "value"], properties: """
            "label": { "$ref": "\(ref("DynamicString"))" },
            "value": { "$ref": "\(ref("DynamicBoolean"))" }
            """),
        component("LayerRadio", "A radio button with a label: one choice of several.",
                  required: ["label", "value"], properties: """
            "label": { "$ref": "\(ref("DynamicString"))" },
            "value": { "$ref": "\(ref("DynamicBoolean"))" }
            """),
        component("LayerProgress", "A progress bar, from 0 (none) to 1 (done).",
                  required: ["value"], properties: """
            "value": { "type": "number", "minimum": 0, "maximum": 1 }
            """),
        component("LayerSymbol", "An SF Symbol, by name.",
                  required: ["name"], properties: """
            "name": { "type": "string" }
            """),
        component("LayerShape", "A shape that stretches to fill its frame.",
                  required: ["shape"], properties: """
            "shape": { "type": "string", "enum": [\(quoted(ShapeKind.allCases.map(\.rawValue)))] },
            "filled": { "type": "boolean" }
            """),
    ]

    static func component(for kind: ElementKind) -> AnyComponentAPI {
        api(kind.spec.a2ui?.component ?? kind.rawValue, schema(for: kind))
    }

    static var blocks: [BlockSpec] { Catalogue.blocks(exposedTo: .screenPrompt) }

    static var flatKinds: [ElementKind] { ElementKind.allCases.filter { $0.spec.a2ui?.flatComponent != nil } }

    static func block(named name: String) -> BlockSpec? {
        blocks.first { $0.a2uiComponent == name }
    }

    static func kind(flatNamed name: String) -> ElementKind? {
        flatKinds.first { $0.spec.a2ui?.flatComponent == name }
    }

    static func component(for block: BlockSpec) -> AnyComponentAPI {
        api(block.a2uiComponent, flatSchema(block.a2uiComponent, description: block.modelDescription,
                                            properties: block.propertySpecs, holdsChildren: true))
    }

    static func flatComponent(for kind: ElementKind) -> AnyComponentAPI {
        let name = kind.spec.a2ui?.flatComponent ?? kind.rawValue
        return api(name, flatSchema(name, description: kind.spec.modelDescription, properties: kind.spec.properties,
                                    holdsChildren: false))
    }

    private static func api(_ name: String, _ schema: [String: Any]) -> AnyComponentAPI {
        do {
            let data = try JSONSerialization.data(withJSONObject: schema, options: [.sortedKeys])
            return AnyComponentAPI(
                name: name, schema: try Schema(instance: String(decoding: data, as: UTF8.self),
                                               remoteSchemas: A2UICommonSchema.allSchemas))
        } catch {
            preconditionFailure("The \(name) schema can't be made: \(error)")
        }
    }

    private static func flatSchema(_ name: String, description: String?, properties specs: [PropertySpec],
                                   holdsChildren: Bool) -> [String: Any] {
        var properties: [String: Any] = [
            "component": ["const": name],
            "weight": ["type": "number"],
        ]
        if holdsChildren { properties["children"] = ["$ref": ref("ChildList")] }
        for property in specs {
            var schema = settingSchema(property)
            if !property.modelDescription.isEmpty { schema["description"] = property.modelDescription }
            properties[property.key.rawValue] = schema
        }
        var schema: [String: Any] = [
            "type": "object",
            "properties": properties,
            "required": ["component"],
            "unevaluatedProperties": false,
        ]
        if let description { schema["description"] = description }
        return schema
    }

    private static func settingSchema(_ property: PropertySpec) -> [String: Any] {
        switch property.type {
        case .number(let range, let step) where step == 1:
            return ["type": "integer", "minimum": range.lowerBound, "maximum": range.upperBound]
        case .choice(let values):
            return ["type": "string", "enum": values]
        case .bool:
            return ["type": "boolean"]
        default:
            return fieldSchema(property)
        }
    }

    static func schema(for kind: ElementKind) -> [String: Any] {
        let spec = kind.spec
        var properties: [String: Any] = [
            "component": ["const": spec.a2ui?.component ?? kind.rawValue],
            "weight": ["type": "number"],
        ]
        for field in spec.a2ui?.fields ?? [] {
            guard case .property(let key) = field.source, let property = spec.property(key) else { continue }
            var schema = fieldSchema(property)
            if !property.modelDescription.isEmpty { schema["description"] = property.modelDescription }
            properties[field.name] = schema
        }
        var schema: [String: Any] = [
            "type": "object",
            "properties": properties,
            "required": ["component"],
            "unevaluatedProperties": false,
        ]
        if let description = spec.modelDescription { schema["description"] = description }
        return schema
    }

    private static func fieldSchema(_ property: PropertySpec) -> [String: Any] {
        switch property.type {
        case .text, .symbol, .choice:
            return ["$ref": ref("DynamicString")]
        case .bool:
            return ["$ref": ref("DynamicBoolean")]
        case .fraction:
            return ["type": "number", "minimum": 0, "maximum": 1]
        case .number(let range, _):
            return range.lowerBound > 0 ? ["type": "number", "exclusiveMinimum": 0] : ["$ref": ref("DynamicNumber")]
        case .index:
            return ["type": "integer", "minimum": 0]
        case .texts(let maximum):
            return ["type": "array", "items": ["type": "string"], "maxItems": maximum]
        case .items(let maximum):
            return ["type": "array", "maxItems": maximum, "items": [
                "type": "object", "required": ["title", "symbol"], "additionalProperties": false,
                "properties": ["title": ["type": "string"], "symbol": ["type": "string"]],
            ]]
        case .shape:
            return ["type": "string", "enum": ShapeKind.allCases.map(\.rawValue)]
        case .image:
            return ["type": "string"]
        }
    }

    private static func component(
        _ name: String, _ description: String, required: [String], properties: String
    ) -> AnyComponentAPI {
        let schema = """
            {
              "type": "object",
              "description": "\(description)",
              "properties": {
                "component": { "const": "\(name)" },
                \(properties),
                "weight": { "type": "number" }
              },
              "required": [\(quoted(["component"] + required))],
              "unevaluatedProperties": false
            }
            """
        do {
            return AnyComponentAPI(
                name: name, schema: try Schema(instance: schema, remoteSchemas: A2UICommonSchema.allSchemas))
        } catch {
            preconditionFailure("The \(name) schema can't be read: \(error)")
        }
    }

    private static func ref(_ name: String) -> String {
        A2UICommonSchema.v10URI(for: name)
    }

    private static func quoted(_ strings: [String]) -> String {
        strings.map { "\"\($0)\"" }.joined(separator: ", ")
    }
}
