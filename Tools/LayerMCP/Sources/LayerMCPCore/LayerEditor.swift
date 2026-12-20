import CoreGraphics
import Foundation

enum LayerEditor {
    struct Operation {
        var op: String
        var screen: String?
        var element: String?
        var kind: String?
        var text: String?
        var look: String?
        var x: String?
        var y: String?
        var width: String?
        var height: String?
        var name: String?
    }

    struct Failure: Error {
        var line: String
    }

    static func apply(_ operations: [Operation], to content: inout TreeContent, handles: LayerHandles) throws -> String {
        guard !operations.isEmpty else { throw Failure(line: "batchEdit needs at least one operation.") }
        assign(content, handles: handles)
        let before = content
        do {
            for (index, operation) in operations.enumerated() {
                do {
                    try apply(operation, to: &content, handles: handles)
                    TreeRules.apply(to: &content, after: before)
                    assign(content, handles: handles)
                } catch let failure as Failure {
                    content = before
                    throw Failure(line: "Operation \(index + 1) failed: \(failure.line) Nothing was changed.")
                }
            }
        } catch {
            content = before
            throw error
        }
        return compactDelta(from: before, to: content, handles: handles)
    }

    static func operations(from object: [String: Any]) throws -> [Operation] {
        guard let items = object["operations"] as? [Any] else { throw Failure(line: "batchEdit needs an operations array.") }
        return try items.map { item in
            guard let fields = item as? [String: Any] else { throw Failure(line: "Each operation must be a JSON object.") }
            guard let op = text(fields["op"]), !op.isEmpty else { throw Failure(line: "Each operation needs an op.") }
            return Operation(
                op: op, screen: text(fields["screen"]), element: text(fields["element"]), kind: text(fields["kind"]),
                text: text(fields["text"]), look: text(fields["look"]), x: text(fields["x"]), y: text(fields["y"]),
                width: text(fields["width"]), height: text(fields["height"]), name: text(fields["name"])
            )
        }
    }

    static func assign(_ content: TreeContent, handles: LayerHandles) {
        for screen in content.screens {
            _ = handles.handle(forScreen: screen.id)
            walk(screen.root.children, handles: handles)
        }
        walk(content.canvas, handles: handles)
    }

    private static func walk(_ nodes: [LayerNode], handles: LayerHandles) {
        for node in nodes where node.kind != .drawing {
            _ = handles.handle(forNode: node.id)
            walk(node.children, handles: handles)
        }
    }

    private static func apply(_ operation: Operation, to content: inout TreeContent, handles: LayerHandles) throws {
        switch operation.op.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "add":
            try add(operation, to: &content, handles: handles)
        case "update":
            try update(operation, in: &content, handles: handles)
        case "restyle", "style":
            try restyle(operation, in: &content, handles: handles)
        case "move":
            try move(operation, in: &content, handles: handles)
        case "delete":
            try delete(operation, in: &content, handles: handles)
        case "rename":
            try rename(operation, in: &content, handles: handles)
        default:
            throw Failure(line: "I can add, update, move, delete, restyle or rename, not “\(operation.op)”.")
        }
    }

    private static func add(_ operation: Operation, to content: inout TreeContent, handles: LayerHandles) throws {
        guard let kindName = operation.kind, let kind = LookWords.kind(named: kindName), kind.belongsOnScreens else {
            throw Failure(line: "add needs a kind.")
        }
        let screenID = try screenID(operation.screen, in: content, handles: handles)
        guard let index = content.screens.firstIndex(where: { $0.id == screenID }) else {
            throw Failure(line: "There is no screen to add to.")
        }
        var node = LayerNode(kind: kind)
        node.frame = CGRect(origin: .zero, size: ElementLayout.size(for: kind, sketch: .zero))
        node.content.text = kind.placeholder
        node.style.tint = kind.spec.tint
        if kind.hasText, let words = operation.text, !words.isEmpty {
            node.content.text = words
        } else if kind != .symbol, let words = operation.text, !words.isEmpty {
            node.setWords(words)
        }
        if let look = operation.look { LookWords.look(from: look.components(separatedBy: ",")).apply(to: &node) }
        let visible = content.screens[index].root.children.filter { !$0.isHidden }.map(\.frame)
        if content.screens[index].root.resolvedLayout == .free {
            node.frame = ElementLayout.newElementFrame(for: kind, on: content.device(of: content.screens[index]), below: visible)
        }
        content.screens[index].root.children.append(node)
        _ = handles.handle(forNode: node.id)
    }

    private static func update(_ operation: Operation, in content: inout TreeContent, handles: LayerHandles) throws {
        guard operation.element != nil else { throw Failure(line: "update needs an element.") }
        if let text = operation.text {
            try change(operation.element, in: &content, handles: handles) { node in
                if node.kind.hasText { node.content.text = text } else { _ = node.setWords(text) }
            }
            return
        }
        if operation.look != nil {
            try restyle(operation, in: &content, handles: handles)
            return
        }
        throw Failure(line: "update needs text or look.")
    }

    private static func restyle(_ operation: Operation, in content: inout TreeContent, handles: LayerHandles) throws {
        guard let look = operation.look, !look.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw Failure(line: "restyle needs look.")
        }
        try change(operation.element, in: &content, handles: handles) { node in
            LookWords.look(from: look.components(separatedBy: ",")).apply(to: &node)
        }
    }

    private static func move(_ operation: Operation, in content: inout TreeContent, handles: LayerHandles) throws {
        if operation.x == nil, operation.y == nil, operation.width == nil, operation.height == nil {
            throw Failure(line: "move needs x, y, width or height.")
        }
        try change(operation.element, in: &content, handles: handles) { node in
            if let x = number(operation.x) { node.frame.origin.x = x }
            if let y = number(operation.y) { node.frame.origin.y = y }
            if let width = number(operation.width) { node.frame.size.width = width }
            if let height = number(operation.height) { node.frame.size.height = height }
        }
    }

    private static func delete(_ operation: Operation, in content: inout TreeContent, handles: LayerHandles) throws {
        if let element = operation.element, let tidy = LayerHandles.tidied(element), let id = handles.node(tidy) {
            var found = false
            for index in content.screens.indices {
                content.screens[index].root.children = remove(id, from: content.screens[index].root.children, found: &found)
            }
            content.canvas = remove(id, from: content.canvas, found: &found)
            guard found else { throw Failure(line: "There is no \(tidy).") }
            return
        }
        if let screen = operation.screen, let tidy = LayerHandles.tidied(screen), let id = handles.screen(tidy) {
            let before = content.screens.count
            content.screens.removeAll { $0.id == id }
            guard content.screens.count != before else { throw Failure(line: "There is no \(tidy).") }
            return
        }
        throw Failure(line: "delete needs an element or a screen.")
    }

    private static func rename(_ operation: Operation, in content: inout TreeContent, handles: LayerHandles) throws {
        guard let name = operation.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            throw Failure(line: "rename needs a name.")
        }
        let id = try screenID(operation.screen, in: content, handles: handles)
        guard let index = content.screens.firstIndex(where: { $0.id == id }) else { throw Failure(line: "There is no screen.") }
        content.screens[index].name = name
    }

    private static func change(_ handle: String?, in content: inout TreeContent, handles: LayerHandles, _ body: (inout LayerNode) -> Void) throws {
        guard let handle, let tidy = LayerHandles.tidied(handle), let id = handles.node(tidy) else {
            throw Failure(line: "There is no \(handle ?? "element").")
        }
        var found = false
        for index in content.screens.indices {
            content.screens[index].root.children = map(id, in: content.screens[index].root.children, found: &found, body)
        }
        content.canvas = map(id, in: content.canvas, found: &found, body)
        guard found else { throw Failure(line: "There is no \(tidy).") }
    }

    private static func map(_ id: UUID, in nodes: [LayerNode], found: inout Bool, _ body: (inout LayerNode) -> Void) -> [LayerNode] {
        nodes.map { node in
            var node = node
            if node.id == id {
                found = true
                body(&node)
            }
            node.children = map(id, in: node.children, found: &found, body)
            return node
        }
    }

    private static func remove(_ id: UUID, from nodes: [LayerNode], found: inout Bool) -> [LayerNode] {
        nodes.compactMap { node in
            if node.id == id {
                found = true
                return nil
            }
            var node = node
            node.children = remove(id, from: node.children, found: &found)
            return node
        }
    }

    private static func screenID(_ handle: String?, in content: TreeContent, handles: LayerHandles) throws -> TreeScreen.ID {
        if let handle, let tidy = LayerHandles.tidied(handle), let id = handles.screen(tidy) { return id }
        if handle == nil || handle?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            guard let newest = content.screens.last else { throw Failure(line: "There is no screen to add to yet.") }
            return newest.id
        }
        throw Failure(line: "There is no \(handle ?? "screen").")
    }

    private static func compactDelta(from before: TreeContent, to after: TreeContent, handles: LayerHandles) -> String {
        var bits: [String] = []
        let oldScreens = Dictionary(uniqueKeysWithValues: before.screens.map { ($0.id, $0) })
        let newScreens = Dictionary(uniqueKeysWithValues: after.screens.map { ($0.id, $0) })
        for screen in after.screens {
            let handle = handles.handle(forScreen: screen.id)
            guard let old = oldScreens[screen.id] else {
                bits.append("added \(handle) “\(screen.name)”")
                continue
            }
            if old.name != screen.name { bits.append("renamed \(handle) to “\(screen.name)”") }
            bits.append(contentsOf: nodeDelta(from: old.root, to: screen.root, handles: handles))
        }
        for screen in before.screens where newScreens[screen.id] == nil {
            bits.append("deleted \(handles.handle(forScreen: screen.id))")
        }
        return bits.isEmpty ? "Nothing changed." : bits.joined(separator: "; ")
    }

    private static func nodeDelta(from before: LayerNode, to after: LayerNode, handles: LayerHandles) -> [String] {
        let old = Dictionary(uniqueKeysWithValues: flatten(before).map { ($0.id, $0) })
        let new = Dictionary(uniqueKeysWithValues: flatten(after).map { ($0.id, $0) })
        var bits: [String] = []
        for node in flatten(after) where old[node.id] == nil {
            let words = node.writtenWords.trimmingCharacters(in: .whitespacesAndNewlines)
            let handle = handles.handle(forNode: node.id)
            bits.append(words.isEmpty ? "\(handle) added \(node.kind.layerName.lowercased())" : "\(handle) added \(node.kind.layerName.lowercased()) “\(words)”")
        }
        for node in flatten(before) where new[node.id] == nil {
            bits.append("deleted \(handles.handle(forNode: node.id))")
        }
        for node in flatten(after) {
            guard let previous = old[node.id], previous != node else { continue }
            var parts: [String] = []
            if previous.writtenWords != node.writtenWords {
                parts.append("text “\(node.writtenWords.trimmingCharacters(in: .whitespacesAndNewlines))”")
            }
            if previous.frame != node.frame { parts.append("moved") }
            if previous.style != node.style { parts.append("restyled") }
            if parts.isEmpty { parts.append("changed") }
            bits.append("\(handles.handle(forNode: node.id)) \(parts.joined(separator: ", "))")
        }
        return bits
    }

    private static func flatten(_ root: LayerNode) -> [LayerNode] {
        root.children.flatMap { [$0] + flatten($0) }
    }

    private static func text(_ value: Any?) -> String? {
        switch value {
        case let text as String: text
        case let number as NSNumber: number.stringValue
        default: nil
        }
    }

    private static func number(_ text: String?) -> CGFloat? {
        guard let text, let value = Double(text.trimmingCharacters(in: .whitespaces)) else { return nil }
        return CGFloat(value)
    }
}
