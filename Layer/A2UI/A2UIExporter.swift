import CoreGraphics
import Foundation
import OrderedJSON
import os

enum A2UIExporter {
    static func messages(for root: LayerNode, surfaceID: String, name: String? = nil,
                         deviceID: String? = nil) -> [OrderedJSON.JSONValue] {
        var writer = Writer()
        writer.write(root, id: "root", parent: nil)
        var surface: [String: Any] = ["surfaceId": surfaceID, "catalogId": LayerCatalog.id]
        var screen: [String: Any] = [:]
        if let name { screen["name"] = name }
        if let deviceID { screen["deviceID"] = deviceID }
        if !screen.isEmpty { surface["metadata"] = ["extensions": ["layer": screen]] }
        let created: [String: Any] = ["version": "1.0", "createSurface": surface]
        let updated: [String: Any] = [
            "version": "1.0",
            "updateComponents": ["surfaceId": surfaceID, "components": writer.components] as [String: Any],
        ]
        return [created, updated].map(Self.value)
    }

    static func messages(for screen: TreeScreen, surfaceID: String) -> [OrderedJSON.JSONValue] {
        messages(for: screen.root, surfaceID: surfaceID, name: screen.name, deviceID: screen.deviceID)
    }

    static func jsonLines(for root: LayerNode, surfaceID: String, name: String? = nil, deviceID: String? = nil) -> String {
        lines(messages(for: root, surfaceID: surfaceID, name: name, deviceID: deviceID))
    }

    static func jsonLines(for screen: TreeScreen, surfaceID: String) -> String {
        lines(messages(for: screen, surfaceID: surfaceID))
    }

    static func document(for screen: TreeScreen, surfaceID: String) -> Data {
        #if DEBUG
        written.withLock { $0[surfaceID, default: 0] += 1 }
        #endif
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        return (try? encoder.encode(OrderedJSON.JSONValue.array(messages(for: screen, surfaceID: surfaceID)))) ?? Data("[]".utf8)
    }

    #if DEBUG
    static func documentsWritten(for surfaceID: String) -> Int { written.withLock { $0[surfaceID] ?? 0 } }

    private static let written = OSAllocatedUnfairLock(initialState: [String: Int]())
    #endif

    private static func lines(_ messages: [OrderedJSON.JSONValue]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return messages
            .compactMap { try? encoder.encode($0) }
            .map { String(decoding: $0, as: UTF8.self) }
            .joined(separator: "\n")
    }

    private static func value(_ object: [String: Any]) -> OrderedJSON.JSONValue {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              case .value(let value) = A2UIImporter.decodeJSON(data) else { return .null }
        return value
    }

    fileprivate static func id(of node: LayerNode) -> String {
        "n_" + node.id.uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }
}

private typealias JSONObject = [String: Any]

private struct Writer {
    var components: [JSONObject] = []

    struct Parent {
        var isFree: Bool
        var axis: LayerNode.Axis?
    }

    mutating func write(_ node: LayerNode, id: String, parent: Parent?) {
        let children = node.children.filter { !$0.isHidden && $0.kind != .drawing }
        var component = self.component(for: node, id: id, children: children, parent: parent)
        let layout = node.resolvedLayout
        let own = Parent(isFree: layout == .free, axis: layout.axis)
        var extra: [JSONObject] = []
        if node.kind == .card {
            let inner = id + "_layout"
            component["child"] = inner
            extra.append(container(layout, id: inner, children: children))
        }
        for field in node.kind.spec.a2ui?.fields ?? [] {
            switch field.form {
            case .textChild:
                extra.append(text(A2UIMapping.Field.childWords(held(field, of: node)), id: id + "_label"))
            case .part(let type, let name, _):
                if let (partID, value) = part(field, of: node, id: id) {
                    extra.append(["id": partID, "component": type, name: value.foundation])
                }
            default:
                continue
            }
        }
        components.append(component)
        components += extra
        for child in children {
            write(child, id: A2UIExporter.id(of: child), parent: own)
        }
    }

    private func component(for node: LayerNode, id: String, children: [LayerNode], parent: Parent?) -> JSONObject {
        var component: JSONObject
        switch node.kind {
        case .group:
            let layout = node.resolvedLayout
            if parent == nil, !layout.isFree, layout.axis == nil {
                component = container(.stack(.init(axis: .vertical)), id: id, children: children)
            } else {
                component = container(layout, id: id, children: children)
            }
        case .card:
            component = ["id": id, "component": "Card"]
        default:
            if let mapping = node.kind.spec.a2ui {
                component = self.component(of: node, id: id, as: mapping)
            } else {
                component = ["id": id, "component": "Divider"]
            }
        }
        if let weight = weight(of: node, in: parent) { component["weight"] = weight }
        component["@metadata"] = ["extensions": ["layer": look(of: node, parent: parent)]]
        return component
    }

    private func part(_ field: A2UIMapping.Field, of node: LayerNode, id: String) -> (id: String, value: JSONValue)? {
        guard case .part = field.form, case .property(let key) = field.source, let property = node.kind.spec.property(key),
              let value = field.form.partValue(held(field, of: node), of: property.type,
                                               iconName: A2UIIcons.name(forSymbol:)) else { return nil }
        return (id + "_" + key.rawValue, value)
    }

    private func component(of node: LayerNode, id: String, as mapping: A2UIMapping) -> JSONObject {
        var component: JSONObject = ["id": id, "component": mapping.component]
        if let variant = mapping.variant { component["variant"] = variant }
        for (name, value) in mapping.marks { component[name] = value }
        for field in mapping.fields {
            if case .part = field.form {
                var children = component[field.name] as? [String] ?? []
                if let (partID, _) = part(field, of: node, id: id) { children.append(partID) }
                component[field.name] = children
            } else if case .textChild = field.form {
                component[field.name] = id + "_label"
            } else if let value = field.written(property: held(field, of: node), name: node.name,
                                                reading: { key in node.kind.spec.property(key).flatMap(node.content.value(of:)) }) {
                component[field.name] = value.foundation
            }
        }
        return component
    }

    private func held(_ field: A2UIMapping.Field, of node: LayerNode) -> PropertyValue? {
        guard case .property(let key) = field.source else { return nil }
        if field.form.writesDefault, let property = node.kind.spec.property(key) {
            return node.content.value(of: property)
        }
        return node.content[key]
    }

    private func container(_ layout: LayerNode.Layout, id: String, children: [LayerNode]) -> JSONObject {
        let ids = children.map(A2UIExporter.id(of:))
        switch layout {
        case .stack(let stack):
            let align = stack.alignment == .fill ? "stretch" : stack.alignment.rawValue
            if stack.scrolls {
                return ["id": id, "component": "List", "children": ids, "direction": "horizontal", "align": align]
            }
            return ["id": id, "component": stack.axis == .horizontal ? "Row" : "Column", "children": ids,
                    "justify": stack.justify.rawValue, "align": align]
        case .grid(let grid):
            return ["id": id, "component": "LayerGrid", "children": ids, "columns": min(max(grid.columns, 1), 12),
                    "columnSpacing": Self.length(grid.columnSpacing), "rowSpacing": Self.length(grid.rowSpacing)]
        case .overlay(let alignment):
            return ["id": id, "component": "LayerOverlay", "children": ids,
                    "horizontal": alignment.horizontal.rawValue, "vertical": alignment.vertical.rawValue]
        case .free:
            return ["id": id, "component": "LayerFree", "children": ids]
        }
    }

    private func text(_ words: String, id: String) -> JSONObject {
        ["id": id, "component": "Text", "text": words]
    }

    private func weight(of node: LayerNode, in parent: Parent?) -> Double? {
        guard let axis = parent?.axis else { return nil }
        let sizing = axis == .horizontal ? node.width : node.height
        if case .fill(let weight) = sizing.mode, weight.isFinite, weight > 0 { return Double(weight) }
        return nil
    }

    private func look(of node: LayerNode, parent: Parent?) -> JSONObject {
        var look: JSONObject = ["kind": node.kind.rawValue, "content": node.content.propertiesObject]
        if let name = node.name { look["name"] = name }
        look["style"] = Self.json(node.style)
        look["width"] = Self.json(node.width)
        look["height"] = Self.json(node.height)
        look["padding"] = Self.json(node.padding)
        if node.isContainer { look["layout"] = Self.json(node.resolvedLayout) }
        if let block = node.block { look["block"] = block.id }
        if let pin = node.pin { look["pin"] = pin.rawValue }
        if parent?.isFree == true {
            let frame = node.frame
            let numbers = [frame.origin.x, frame.origin.y, frame.size.width, frame.size.height]
            if numbers.allSatisfy(\.isFinite) { look["frame"] = numbers.map(Double.init) }
            if let rotation = node.rotation, rotation.isFinite { look["rotation"] = rotation }
        }
        return look.filter { !($0.value is NSNull) }
    }

    private static func json<Value: Encodable>(_ value: Value) -> Any {
        guard let data = try? JSONEncoder().encode(value),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return NSNull() }
        return object
    }

    private static func length(_ value: CGFloat) -> Double {
        value.isFinite ? max(Double(value), 0) : 0
    }
}

private extension JSONValue {
    var foundation: Any {
        switch self {
        case .null: NSNull()
        case .bool(let flag): flag
        case .number(let number): number
        case .string(let text): text
        case .array(let values): values.map(\.foundation)
        case .object(let fields): fields.mapValues(\.foundation)
        }
    }
}

private extension LayerNode.Layout {
    var isFree: Bool { self == .free }

    var axis: LayerNode.Axis? {
        if case .stack(let stack) = self { return stack.axis }
        return nil
    }
}
