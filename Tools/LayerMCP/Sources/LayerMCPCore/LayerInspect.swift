import Foundation

enum LayerInspect {
    static func report(_ content: TreeContent, handles: LayerHandles) -> String {
        guard !content.screens.isEmpty || !content.canvas.isEmpty else { return "The canvas has no screens yet." }
        var lines: [String] = []
        if !content.screens.isEmpty {
            lines.append("Screens in order (S1 is the first, the last is the newest):")
            for screen in content.screens {
                let handle = handles.handle(forScreen: screen.id)
                let device = content.device(of: screen)
                lines.append("\(handle) “\(screen.name)” \(Int(device.size.width))x\(Int(device.size.height))")
                tell(screen.root.children, handles: handles, indent: "  ", into: &lines)
            }
        }
        if !content.canvas.isEmpty {
            lines.append("Loose on the canvas:")
            tell(content.canvas, handles: handles, indent: "  ", into: &lines)
        }
        return lines.joined(separator: "\n")
    }

    private static func tell(_ nodes: [LayerNode], handles: LayerHandles, indent: String, into lines: inout [String]) {
        for node in nodes where node.kind != .drawing {
            let handle = handles.handle(forNode: node.id)
            let words = node.writtenWords.trimmingCharacters(in: .whitespacesAndNewlines)
            var line = "\(indent)\(handle) \(node.kind.layerName.lowercased())"
            if !words.isEmpty { line += " “\(words)”" }
            line += " x\(Int(node.frame.minX)) y\(Int(node.frame.minY)) w\(Int(node.frame.width)) h\(Int(node.frame.height))"
            lines.append(line)
            if node.isContainer { tell(node.children, handles: handles, indent: indent + "  ", into: &lines) }
        }
    }
}
