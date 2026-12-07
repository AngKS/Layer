import CoreGraphics
import Foundation
@testable import Layer
import Testing

enum KindRoundTrip {
    static func firstLeaf(in node: LayerNode) -> LayerNode? {
        if !node.isContainer { return node }
        for child in node.children {
            if let leaf = firstLeaf(in: child) { return leaf }
        }
        return nil
    }

    static func read(_ line: String) -> LayerNode? {
        firstLeaf(in: Outline.parse(line, isComplete: true))
    }

    static func showcase(_ kind: ElementKind) throws -> LayerNode {
        try #require(ComponentShowcase.leaves().first { $0.kind == kind })
    }

    static func exported(_ leaf: LayerNode) throws -> (lines: String, components: [[String: Any]]) {
        let root = LayerNode.container(layout: .stack(LayerNode.Stack(axis: .vertical, spacing: 12, alignment: .start)),
                                       children: [leaf])
        let lines = A2UIExporter.jsonLines(for: root, surfaceID: "s")
        let components = try lines.split(separator: "\n").flatMap { line -> [[String: Any]] in
            let message = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            return ((message["updateComponents"] as? [String: Any])?["components"] as? [[String: Any]]) ?? []
        }
        return (lines, components)
    }

    static func imported(_ lines: String, trusting: Bool) throws -> (leaf: LayerNode, diagnostics: [A2UIDiagnostic]) {
        let result = A2UIImporter.importJSON(Data(lines.utf8), tokens: .standard, trustsLayerLook: trusting)
        let root = try #require(result.screens.first?.root)
        return (try #require(firstLeaf(in: root)), result.diagnostics)
    }

    static func foreign(_ components: String) -> String {
        """
        {"version":"1.0","createSurface":{"surfaceId":"s","catalogId":"\(LayerCatalog.id)"}}
        {"version":"1.0","updateComponents":{"surfaceId":"s","components":[{"id":"root","component":"Column","children":["it"]},\(components)]}}
        """
    }

    static func code(_ node: LayerNode) -> [String] {
        SwiftUICodeGenerator.positionedLeaf(SwiftUICodeGenerator.Leaf(
            node: node, frame: node.frame, rotation: nil, tokens: .standard)).map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
