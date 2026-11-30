import CoreGraphics
import Foundation
import Testing
@testable import Layer

// Pinning in A2UI and Get Design Layout (plan 3, Task 5): Layer's look carries a pin, Get Design Layout tells it, and
// only a screen's own child can be pinned.

@MainActor
@Suite struct PinSurfacesTests {
    private static func generated(_ kind: ElementKind, _ words: String) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.content.text = words
        (node.width, node.height) = NaturalSize.defaultSizing(for: kind)
        return node
    }

    private static let column = LayerNode.Layout.stack(LayerNode.Stack(axis: .vertical, spacing: 24, alignment: .start))

    /// A column screen of a title, a "Back" button and a pinned "Pay" button, laid out by the rules.
    private static func checkout() -> (content: TreeContent, back: UUID, pay: UUID) {
        let back = generated(.button, "Back")
        var pay = generated(.button, "Pay")
        pay.pin = .bottom
        var screen = TreeScreen(name: "Checkout", origin: .zero, scale: 1, deviceID: nil)
        screen.root.layout = column
        screen.root.children = [generated(.title, "Checkout"), back, pay]
        var content = TreeContent()
        content.screens = [screen]
        TreeRules.apply(to: &content, after: nil)
        return (content, back.id, pay.id)
    }

    @Test func aPinGoesThroughA2UI() throws {
        let (content, _, _) = Self.checkout()
        let lines = A2UIExporter.jsonLines(for: content.screens[0], surfaceID: "checkout")
        let payLine = try #require(lines.split(separator: "\n").first { $0.contains(#""Pay""#) })
        #expect(payLine.contains(#""pin":"bottom""#), "\(payLine)")

        let result = A2UIImporter.importJSON(Data(lines.utf8))
        var imported = TreeContent()
        let screen = try #require(result.screens.first)
        imported.screens = [TreeScreen(name: "Checkout", origin: .zero, scale: 1, deviceID: nil, root: screen.root)]
        TreeRules.apply(to: &imported, after: nil)
        let root = imported.screens[0].root
        let pay = try #require(root.children.first { $0.kind == .button && $0.content.text == "Pay" })
        #expect(pay.pin == .bottom)
        #expect(root.children.last?.id == pay.id, "the pinned button is its root's own child, after the others")
        #expect(root.children.first { $0.content.text == "Back" }?.pin == nil)
    }

    @Test func getDesignLayoutTellsAPin() throws {
        let (content, back, pay) = Self.checkout()
        let json = DesignLayoutWriter.json(for: DesignSnapshot(id: "design", name: "Checkout", content: content, modified: nil))
        let layout = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let screen = try #require((layout["screens"] as? [[String: Any]])?.first)
        let elements = try #require(screen["elements"] as? [[String: Any]])
        func entry(_ id: UUID) throws -> [String: Any] {
            try #require(elements.first { ($0["id"] as? String)?.hasSuffix(id.uuidString) == true })
        }
        #expect(try entry(pay)["pin"] as? String == "bottom")
        #expect(try entry(back)["pin"] == nil)
    }

    @Test func onlyAScreensOwnChildCanBePinned() throws {
        let inCard = Self.generated(.text, "Inside")
        var card = LayerNode(kind: .card)
        card.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 8))
        (card.width, card.height) = (LayerNode.Sizing(.fill(weight: 1)), LayerNode.Sizing(.fit))
        card.children = [inCard]
        let onRoot = Self.generated(.button, "Go")
        var screen = TreeScreen(name: "Screen", origin: .zero, scale: 1, deviceID: nil)
        screen.root.layout = Self.column
        screen.root.children = [card, onRoot]
        var loose = LayerNode(kind: .text)
        loose.content.text = "Loose"
        loose.frame = CGRect(x: 600, y: 600, width: 100, height: 24)
        loose.scale = 1
        var content = TreeContent()
        content.screens = [screen]
        content.canvas = [loose]
        TreeRules.apply(to: &content, after: nil)
        let store = DesignStore(content: content)

        #expect(store.isOnScreenItself(onRoot.id))
        #expect(store.isOnScreenItself(card.id))
        #expect(!store.isOnScreenItself(inCard.id))
        #expect(!store.isOnScreenItself(loose.id))
        #expect(!store.isOnScreenItself(UUID()))
    }
}
