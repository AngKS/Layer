import CoreGraphics
import Foundation
import OrderedJSON
import os

/// Writes a screen's tree as A2UI 1.0 (spec §6, "A2UI export"): the import table read backwards.
///
/// - A node becomes a Basic Catalog component wherever one fits, so another A2UI renderer can
///   show the screen: Column, Row, Card, Text, Button, TextField, CheckBox, Image and Divider.
///   Layer's own components (`LayerGrid`, `LayerOverlay`, `LayerFree`, `LayerToggle`, `LayerRadio`,
///   `LayerProgress`, `LayerSymbol`, `LayerShape`) cover what the Basic Catalog has none for.
/// - A card is a `Card` whose `child` is the container for its own layout, holding the card's
///   children: one extra component, but no extra node, and the importer reads it back as one card.
/// - A free screen root is a `LayerFree`, and any other root a `Column`, which the importer reads
///   as the screen root; a root that is a grid or an overlay is a Column whose `layout` says so.
/// - Layer's own look is in every component's `@metadata.extensions.layer`, in the shapes
///   `LayerNode` is saved in. A Column or Row has no spacing, so a container's `layout` is there
///   too, and a node's `frame` (as `[x, y, width, height]`) and `rotation` when its parent is free.
///   A block's container adds `block`, its block's id, beside its properties in `content`, so that
///   Layer reads it back as the block and other renderers see plain components.
/// - Hidden nodes and drawings are left out. A button's action is an inert event that is never run.
/// - A screen's name and device, when given, are in `createSurface.metadata.extensions.layer`,
///   which the importer reads back.
///
/// It is plain values, so it runs off the main actor.
enum A2UIExporter {
    /// `createSurface` (catalogue `LayerCatalog.id`, and the screen's `name` and `deviceID` in its
    /// metadata when given), then one `updateComponents` holding every component.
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

    /// A screen's messages: its root, with its name and device.
    static func messages(for screen: TreeScreen, surfaceID: String) -> [OrderedJSON.JSONValue] {
        messages(for: screen.root, surfaceID: surfaceID, name: screen.name, deviceID: screen.deviceID)
    }

    /// The same messages, one on each line.
    static func jsonLines(for root: LayerNode, surfaceID: String, name: String? = nil, deviceID: String? = nil) -> String {
        lines(messages(for: root, surfaceID: surfaceID, name: name, deviceID: deviceID))
    }

    /// A screen's messages, one on each line.
    static func jsonLines(for screen: TreeScreen, surfaceID: String) -> String {
        lines(messages(for: screen, surfaceID: surfaceID))
    }

    /// The screen's messages as one JSON array, pretty-printed: a file the importer, and other A2UI tools,
    /// read whole. It carries the screen's name and deviceID.
    static func document(for screen: TreeScreen, surfaceID: String) -> Data {
        #if DEBUG
        written.withLock { $0[surfaceID, default: 0] += 1 }
        #endif
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        return (try? encoder.encode(OrderedJSON.JSONValue.array(messages(for: screen, surfaceID: surfaceID)))) ?? Data("[]".utf8)
    }

    #if DEBUG
    /// Documents written for this surface id, counted under a lock: tests count per surface.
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

    /// Plain Foundation JSON as the SDK's value, read back as every A2UI text is read
    /// (`A2UIImporter.decodeJSON`). Every number put in is finite, so this can't fail.
    private static func value(_ object: [String: Any]) -> OrderedJSON.JSONValue {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              case .value(let value) = A2UIImporter.decodeJSON(data) else { return .null }
        return value
    }

    /// The id of every component but the root: "n_" and the node's UUID in lower-case hex.
    fileprivate static func id(of node: LayerNode) -> String {
        "n_" + node.id.uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }
}

private typealias JSONObject = [String: Any]

private struct Writer {
    /// In the order they are written: each node's component, then what it holds.
    var components: [JSONObject] = []

    /// What a parent tells its child: where it is placed, and along which axis a weight counts.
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
            // The card's layout is its child's component, which holds the card's children.
            let inner = id + "_layout"
            component["child"] = inner
            extra.append(container(layout, id: inner, children: children))
        }
        for field in node.kind.spec.a2ui?.fields ?? [] {
            switch field.form {
            case .textChild:
                // The words are a Text child's, as the Basic Catalog's Button has it.
                extra.append(text(A2UIMapping.Field.childWords(held(field, of: node)), id: id + "_label"))
            case .part(let type, let name, _):
                // A part is a child component of its own: a list row's symbol, words, detail and chevron.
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

    // MARK: Components

    private func component(for node: LayerNode, id: String, children: [LayerNode], parent: Parent?) -> JSONObject {
        var component: JSONObject
        switch node.kind {
        case .group:
            // A screen root is a Column or a LayerFree, which the importer reads as the screen root.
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
                // Never written: drawings are filtered out. A node in its place keeps this total.
                component = ["id": id, "component": "Divider"]
            }
        }
        if let weight = weight(of: node, in: parent) { component["weight"] = weight }
        component["@metadata"] = ["extensions": ["layer": look(of: node, parent: parent)]]
        return component
    }

    /// A `.part` field's child of `node`, written as `id`: its id and what its field says; nil when it is left out.
    private func part(_ field: A2UIMapping.Field, of node: LayerNode, id: String) -> (id: String, value: JSONValue)? {
        guard case .part = field.form, case .property(let key) = field.source, let property = node.kind.spec.property(key),
              let value = field.form.partValue(held(field, of: node), of: property.type,
                                               iconName: A2UIIcons.name(forSymbol:)) else { return nil }
        return (id + "_" + key.rawValue, value)
    }

    /// A leaf as its kind's mapping writes it: its component and variant, then each field. Parts are listed in its
    /// `children`, in field order.
    private func component(of node: LayerNode, id: String, as mapping: A2UIMapping) -> JSONObject {
        var component: JSONObject = ["id": id, "component": mapping.component]
        if let variant = mapping.variant { component["variant"] = variant }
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

    /// What `node` holds for the property `field` writes, if it writes one; what it reads as, held else its default,
    /// for a form that writes the default (a list and its choice).
    private func held(_ field: A2UIMapping.Field, of node: LayerNode) -> PropertyValue? {
        guard case .property(let key) = field.source else { return nil }
        if field.form.writesDefault, let property = node.kind.spec.property(key) {
            return node.content.value(of: property)
        }
        return node.content[key]
    }

    /// The component a layout is written as, holding `children`.
    private func container(_ layout: LayerNode.Layout, id: String, children: [LayerNode]) -> JSONObject {
        let ids = children.map(A2UIExporter.id(of:))
        switch layout {
        case .stack(let stack):
            return ["id": id, "component": stack.axis == .horizontal ? "Row" : "Column", "children": ids,
                    "justify": stack.justify.rawValue, "align": stack.alignment == .fill ? "stretch" : stack.alignment.rawValue]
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

    /// A child's weight in a row or column: its share along the axis, when it fills.
    private func weight(of node: LayerNode, in parent: Parent?) -> Double? {
        guard let axis = parent?.axis else { return nil }
        let sizing = axis == .horizontal ? node.width : node.height
        if case .fill(let weight) = sizing.mode, weight.isFinite, weight > 0 { return Double(weight) }
        return nil
    }

    // MARK: Layer's look

    /// `@metadata.extensions.layer`, in the shapes `LayerNode` is saved in. A value that can't be
    /// written as JSON (a number that isn't finite) is left out, and the importer's default stands.
    private func look(of node: LayerNode, parent: Parent?) -> JSONObject {
        var look: JSONObject = ["kind": node.kind.rawValue, "content": node.content.propertiesObject]
        if let name = node.name { look["name"] = name }
        look["style"] = Self.json(node.style)
        look["width"] = Self.json(node.width)
        look["height"] = Self.json(node.height)
        look["padding"] = Self.json(node.padding)
        if node.isContainer { look["layout"] = Self.json(node.resolvedLayout) }
        // A block's container says which block it is; its properties are among its content (spec §9).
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

    /// A spacing that is a number and not negative; anything else is 0.
    private static func length(_ value: CGFloat) -> Double {
        value.isFinite ? max(Double(value), 0) : 0
    }

}

private extension JSONValue {
    /// The value as Foundation's JSON, for `JSONSerialization`.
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

    /// The axis of a row or column; nil for grids, overlays and free groups.
    var axis: LayerNode.Axis? {
        if case .stack(let stack) = self { return stack.axis }
        return nil
    }
}
