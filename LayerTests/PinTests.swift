import CoreGraphics
import Foundation
import Testing
@testable import Layer

// A child of a screen's root can be pinned to the bottom (plan 3, Task 1): a flat key an older build keeps, kept by the
// rules to a root's own children and after the others, undone in its place, and never arranged by the structure pass.

@MainActor
@Suite struct PinTests {
    private static func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private static func leaf(_ kind: ElementKind, _ text: String = "", pinned: Bool = false,
                             frame: CGRect = CGRect(x: 20, y: 100, width: 120, height: 44)) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.content.text = text
        node.frame = frame
        if pinned { node.pin = .bottom }
        return node
    }

    private static func screen(layout: LayerNode.Layout? = nil, _ children: [LayerNode]) -> TreeScreen {
        var screen = TreeScreen(name: "Screen", origin: .zero, scale: 1, deviceID: nil)
        screen.root.layout = layout
        screen.root.children = children
        return screen
    }

    private static let column = LayerNode.Layout.stack(LayerNode.Stack(axis: .vertical, spacing: 24, alignment: .start))

    // MARK: - The file

    @Test func aPinIsWrittenAsAFlatKeyAndReadBack() throws {
        let pinned = Self.leaf(.button, "Pay", pinned: true)
        let written = try Self.json(pinned)
        #expect(written.contains("\"pin\":\"bottom\""))
        let read = try JSONDecoder().decode(LayerNode.self, from: Data(written.utf8))
        #expect(read == pinned)
        #expect(read.pin == .bottom)

        let plain = Self.leaf(.button, "Pay")
        #expect(!(try Self.json(plain)).contains("\"pin\""))
        #expect(LayerNode.ownKeys.contains("pin"))
    }

    @Test func aPinThisBuildDoesntKnowKeepsTheNodeWhole() throws {
        let child = UUID()
        let json = """
        {"id":"\(UUID().uuidString)","kind":"group","children":[\
        {"id":"\(UUID().uuidString)","kind":"text","text":"Hi"},\
        {"id":"\(child.uuidString)","kind":"button","pin":"top"}]}
        """
        let group = try JSONDecoder().decode(LayerNode.self, from: Data(json.utf8))
        #expect(group.children.count == 1)
        #expect(group.unreadChildren.count == 1)
        #expect(group.unreadChildren.first?.index == 1)
        #expect(try Self.json(group).contains("\"pin\":\"top\""))
    }

    // MARK: - The rules

    @Test func aPinOffTheScreenRootIsRemoved() throws {
        let inCard = Self.leaf(.button, "In a card", pinned: true)
        var card = LayerNode(kind: .card)
        card.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 8))
        card.frame = CGRect(x: 20, y: 200, width: 300, height: 120)
        card.children = [inCard, Self.leaf(.text, "Beside it")]
        let rootChild = Self.leaf(.button, "On the root", pinned: true)
        var screen = Self.screen([card, rootChild])
        screen.root.pin = .bottom

        var loose = Self.leaf(.text, "Loose", pinned: true)
        loose.scale = 1
        var group = LayerNode(kind: .group)
        group.frame = CGRect(x: 600, y: 600, width: 300, height: 200)
        group.scale = 1
        let inGroup = Self.leaf(.text, "In a group", pinned: true, frame: CGRect(x: 0, y: 0, width: 100, height: 20))
        group.children = [inGroup, Self.leaf(.text, "Its neighbour", frame: CGRect(x: 0, y: 60, width: 100, height: 20))]

        var content = TreeContent()
        content.screens = [screen]
        content.canvas = [loose, group]
        TreeRules.apply(to: &content, after: nil)

        let root = content.screens[0].root
        #expect(root.pin == nil, "a root is never pinned")
        let keptCard = try #require(root.children.first { $0.id == card.id })
        #expect(keptCard.children.allSatisfy { $0.pin == nil }, "a card's child isn't pinned")
        #expect(root.children.first { $0.id == rootChild.id }?.pin == .bottom, "a root's own child keeps its pin")
        #expect(content.canvas.first { $0.id == loose.id }?.pin == nil, "nothing on the canvas is pinned")
        let keptGroup = try #require(content.canvas.first { $0.id == group.id })
        #expect(keptGroup.children.allSatisfy { $0.pin == nil }, "nothing in a canvas group is pinned")
    }

    @Test func pinnedChildrenComeLast() throws {
        let a = Self.leaf(.text, "A", pinned: true), b = Self.leaf(.text, "B")
        let c = Self.leaf(.text, "C", pinned: true), d = Self.leaf(.text, "D")
        var content = TreeContent()
        content.screens = [Self.screen([a, b, c, d])]
        TreeRules.apply(to: &content, after: nil)
        #expect(content.screens[0].root.children.map(\.id) == [b.id, d.id, a.id, c.id])

        let once = content
        TreeRules.apply(to: &content, after: nil)
        #expect(content == once, "applying the rules again changes nothing")

        var root = LayerNode(kind: .group)
        root.children = [a, b, c]
        root.unreadChildren = [LayerNode.UnreadChild(index: 1, raw: .object(["kind": .string("future")]))]
        Pinning.keepToScreenRoot(&root)
        #expect(root.children.map(\.id) == [b.id, a.id, c.id])
        #expect(root.unreadChildren.map(\.index) == [1], "an unread child keeps its index")
    }

    @Test func undoOfAPinPutsItBackInItsPlace() throws {
        let a = Self.leaf(.text, "A"), b = Self.leaf(.button, "B"), c = Self.leaf(.text, "C")
        var content = TreeContent()
        content.screens = [Self.screen(layout: Self.column, [a, b, c])]
        TreeRules.apply(to: &content, after: nil)
        let store = DesignStore(content: content)
        let undo = UndoManager()
        undo.groupsByEvent = false
        store.undoManager = undo
        func order() -> [UUID] { store.tree.screens[0].root.children.map(\.id) }
        func pin() -> LayerNode.Pin? { store.tree.screens[0].root.children.first { $0.id == b.id }?.pin }

        store.update(b.id) { $0.pin = .bottom }
        #expect(order() == [a.id, c.id, b.id])
        #expect(pin() == .bottom)

        undo.undo()
        #expect(order() == [a.id, b.id, c.id])
        #expect(pin() == nil)

        undo.redo()
        #expect(order() == [a.id, c.id, b.id])
        #expect(pin() == .bottom)
    }

    @Test func aPinnedChildIsNeverArranged() {
        var text = Self.leaf(.text, "Free")
        #expect(text.isArrangeable)
        text.pin = .bottom
        #expect(!text.isArrangeable)
    }
}
