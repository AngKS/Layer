import CoreGraphics
import Foundation

extension VoiceToolbox {
    func batchEdit(operations: [BatchEditOperation]) -> String {
        forCommand {
            guard let model else { return gone }
            guard !operations.isEmpty else { return failed("batchEdit needs at least one operation.") }
            let store = model.store
            let before = store.tree
            let selection = model.selection
            let linesBefore = lines.count
            let failuresBefore = failures.count
            let held = store.beginHeldEdit(named: DesignStore.commandStepName)
            let wasGuarding = guardsRepeats
            guardsRepeats = false
            defer {
                guardsRepeats = wasGuarding
                store.endHeldEdit()
            }
            return store.act(for: held) {
                for (index, operation) in operations.enumerated() {
                    rewindReports(linesTo: linesBefore, failuresTo: failuresBefore)
                    let line = apply(operation)
                    if lastFailed {
                        if store.tree != before { store.apply { $0 = before } }
                        model.selection = selection
                        rewindReports(linesTo: linesBefore, failuresTo: failuresBefore)
                        return failed("Operation \(index + 1) failed: \(line) Nothing was changed.")
                    }
                }
                rewindReports(linesTo: linesBefore, failuresTo: failuresBefore)
                return done(Self.compactDelta(from: before, to: store.tree, handles: handles))
            }
        }
    }

    func batchEdit(argumentsJSON json: String) -> String {
        switch BatchEditArguments.operations(fromJSON: json) {
        case .failure(let refusal): return failed(refusal.line)
        case .success(let operations): return batchEdit(operations: operations)
        }
    }

    private func apply(_ operation: BatchEditOperation) -> String {
        switch operation.op.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "add":
            guard let kind = operation.kind, !kind.trimmingCharacters(in: .whitespaces).isEmpty else {
                return failed("add needs a kind.")
            }
            return addElement(
                screen: operation.screen, kind: kind, text: operation.text, look: operation.look,
                relation: operation.relation, target: operation.target
            )
        case "update":
            guard let element = operation.element, !element.isEmpty else { return failed("update needs an element.") }
            if let text = operation.text { return setText(element: element, text: text) }
            if let look = operation.look { return styleElement(element: element, look: look) }
            return failed("update needs text or look.")
        case "restyle", "style":
            guard let element = operation.element, !element.isEmpty else { return failed("restyle needs an element.") }
            guard let look = operation.look, !look.trimmingCharacters(in: .whitespaces).isEmpty else {
                return failed("restyle needs look.")
            }
            return styleElement(element: element, look: look)
        case "move":
            guard let element = operation.element, !element.isEmpty else { return failed("move needs an element.") }
            return moveElement(
                element: element, x: operation.x, y: operation.y, width: operation.width, height: operation.height,
                takeOut: operation.takeOut
            )
        case "delete":
            if let element = operation.element, !element.isEmpty {
                return deleteElement(element: element, named: operation.named ?? element)
            }
            if let screen = operation.screen, !screen.isEmpty {
                return deleteScreen(screen: screen, named: operation.named ?? screen)
            }
            return failed("delete needs an element or a screen.")
        case "rename":
            guard let screen = operation.screen, !screen.isEmpty else { return failed("rename needs a screen.") }
            guard let name = operation.name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return failed("rename needs a name.")
            }
            return renameScreen(screen: screen, name: name)
        default:
            return failed("I can add, update, move, delete, restyle or rename, not “\(operation.op)”.")
        }
    }

    static func compactDelta(from before: TreeContent, to after: TreeContent, handles: VoiceHandles) -> String {
        var bits: [String] = []
        let oldScreens = Dictionary(uniqueKeysWithValues: before.screens.map { ($0.id, $0) })
        let newScreens = Dictionary(uniqueKeysWithValues: after.screens.map { ($0.id, $0) })
        for screen in after.screens {
            let handle = handles.handle(forScreen: screen.id)
            guard let old = oldScreens[screen.id] else {
                bits.append("added \(handle) “\(screen.name)”")
                bits.append(contentsOf: addedNodes(in: screen.root, handles: handles))
                continue
            }
            if old.name != screen.name { bits.append("renamed \(handle) to “\(screen.name)”") }
            bits.append(contentsOf: nodeDelta(from: old.root, to: screen.root, handles: handles))
        }
        for screen in before.screens where newScreens[screen.id] == nil {
            bits.append("deleted \(handles.handle(forScreen: screen.id))")
        }
        bits.append(contentsOf: canvasDelta(from: before.canvas, to: after.canvas, handles: handles))
        return bits.isEmpty ? "Nothing changed." : bits.joined(separator: "; ")
    }

    private static func addedNodes(in root: LayerNode, handles: VoiceHandles) -> [String] {
        nodes(in: root).values.sorted { handles.handle(forNode: $0.id) < handles.handle(forNode: $1.id) }.map {
            addedLine($0, handles: handles)
        }
    }

    private static func nodeDelta(from before: LayerNode, to after: LayerNode, handles: VoiceHandles) -> [String] {
        let old = nodes(in: before)
        let new = nodes(in: after)
        var bits: [String] = []
        for node in after.leavesAndContainers where old[node.id] == nil {
            bits.append(addedLine(node, handles: handles))
        }
        for node in before.leavesAndContainers where new[node.id] == nil {
            bits.append("deleted \(handles.handle(forNode: node.id))")
        }
        for node in after.leavesAndContainers {
            guard let previous = old[node.id], previous != node else { continue }
            bits.append(changedLine(from: previous, to: node, handles: handles))
        }
        return bits
    }

    private static func canvasDelta(from before: [LayerNode], to after: [LayerNode], handles: VoiceHandles) -> [String] {
        let old = Dictionary(uniqueKeysWithValues: before.flatMap { [$0] + $0.leavesAndContainers }.map { ($0.id, $0) })
        let new = Dictionary(uniqueKeysWithValues: after.flatMap { [$0] + $0.leavesAndContainers }.map { ($0.id, $0) })
        var bits: [String] = []
        for node in after.flatMap({ [$0] + $0.leavesAndContainers }) where old[node.id] == nil {
            bits.append(addedLine(node, handles: handles))
        }
        for node in before.flatMap({ [$0] + $0.leavesAndContainers }) where new[node.id] == nil {
            bits.append("deleted \(handles.handle(forNode: node.id))")
        }
        for node in after.flatMap({ [$0] + $0.leavesAndContainers }) {
            guard let previous = old[node.id], previous != node else { continue }
            bits.append(changedLine(from: previous, to: node, handles: handles))
        }
        return bits
    }

    private static func nodes(in root: LayerNode) -> [UUID: LayerNode] {
        Dictionary(uniqueKeysWithValues: root.leavesAndContainers.map { ($0.id, $0) })
    }

    private static func addedLine(_ node: LayerNode, handles: VoiceHandles) -> String {
        let handle = handles.handle(forNode: node.id)
        let words = node.writtenWords.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = node.kind.layerName.lowercased()
        return words.isEmpty ? "\(handle) added \(kind)" : "\(handle) added \(kind) “\(words)”"
    }

    private static func changedLine(from before: LayerNode, to after: LayerNode, handles: VoiceHandles) -> String {
        let handle = handles.handle(forNode: after.id)
        var parts: [String] = []
        if before.writtenWords != after.writtenWords {
            parts.append("text “\(after.writtenWords.trimmingCharacters(in: .whitespacesAndNewlines))”")
        }
        if before.frame != after.frame { parts.append("moved") }
        if before.style != after.style || before.lookSignature != after.lookSignature { parts.append("restyled") }
        if before.name != after.name, let name = after.name { parts.append("named “\(name)”") }
        if parts.isEmpty { parts.append("changed") }
        return "\(handle) \(parts.joined(separator: ", "))"
    }
}

private extension LayerNode {
    var leavesAndContainers: [LayerNode] {
        children.flatMap { [$0] + $0.leavesAndContainers }
    }

    var lookSignature: String {
        "\(style)|\(String(describing: content))|\(width)|\(height)|\(String(describing: rotation))|\(isHidden)|\(isLocked)"
    }
}
