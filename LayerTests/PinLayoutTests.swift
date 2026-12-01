import CoreGraphics
import Foundation
import Testing
@testable import Layer

// Pinned children laid out on both kinds of root (plan 3, Task 2). On iPhone screens, 393 × 852 with safe areas of 59
// and 34 and a margin of 20, a column root's content box is (20, 79, 353, 719), and its bottom is 798.

@MainActor
@Suite struct PinLayoutTests {
    private static let bottom: CGFloat = 798

    /// A node as generation makes one: its words, and its kind's starting sizing.
    private static func generated(_ kind: ElementKind, _ words: String = "", pinned: Bool = false) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.content.text = words
        (node.width, node.height) = NaturalSize.defaultSizing(for: kind)
        if pinned { node.pin = .bottom }
        return node
    }

    /// A button that fills across and fits down.
    private static func button(_ words: String, pinned: Bool = true) -> LayerNode {
        var node = generated(.button, words, pinned: pinned)
        (node.width, node.height) = (LayerNode.Sizing(.fill(weight: 1)), LayerNode.Sizing(.fit))
        return node
    }

    private static func fixed(_ kind: ElementKind, _ frame: CGRect, pinned: Bool = false) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.frame = frame
        node.content.text = kind == .button ? "Go" : ""
        if pinned { node.pin = .bottom }
        return node
    }

    private static func column(spacing: CGFloat = 24, alignment: LayerNode.CrossAlignment = .start,
                               justify: LayerNode.Justify = .start) -> LayerNode.Layout {
        .stack(LayerNode.Stack(axis: .vertical, spacing: spacing, alignment: alignment, justify: justify))
    }

    private static func screen(device: String? = nil, layout: LayerNode.Layout?, _ children: [LayerNode]) -> TreeScreen {
        var screen = TreeScreen(name: "Screen", origin: .zero, scale: 1, deviceID: device)
        screen.root.layout = layout
        screen.root.children = children
        return screen
    }

    private static func laidOut(_ screen: TreeScreen) -> (root: LayerNode, diagnostics: [LayoutDiagnostic]) {
        var content = TreeContent()
        content.screens = [screen]
        let diagnostics = TreeRules.apply(to: &content, after: nil)
        return (content.screens[0].root, diagnostics)
    }

    private static func frame(of id: UUID, in root: LayerNode) throws -> CGRect {
        try #require(root.children.first { $0.id == id }).frame
    }

    private static func isFinite(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite && rect.origin.y.isFinite && rect.width.isFinite && rect.height.isFinite
    }

    // MARK: - A column screen

    @Test func aPinnedChildSitsAtTheBottomOfAColumnScreen() throws {
        let title = Self.generated(.title, "Checkout"), pay = Self.button("Pay")
        let root = Self.laidOut(Self.screen(layout: Self.column(), [title, pay])).root
        #expect(try Self.frame(of: pay.id, in: root) == CGRect(x: 20, y: 748, width: 353, height: 50))
        #expect(try Self.frame(of: title.id, in: root).minY == 79)
    }

    @Test func severalPinnedChildrenStackUpwardInOrder() throws {
        let title = Self.generated(.title, "Sign in"), a = Self.button("Continue")
        var b = Self.generated(.textField, "Email", pinned: true)
        b.width = LayerNode.Sizing(.fill(weight: 1))
        let root = Self.laidOut(Self.screen(layout: Self.column(), [title, a, b])).root
        let first = try Self.frame(of: a.id, in: root), second = try Self.frame(of: b.id, in: root)
        #expect(second.height == 48)
        #expect(second.maxY == Self.bottom)
        #expect(first.maxY == second.minY - 24)
    }

    @Test func theOthersShareTheRoomAboveThePins() throws {
        let title = Self.generated(.title, "Title"), body = Self.generated(.body, "Some words"), pay = Self.button("Pay")
        let spread = Self.laidOut(Self.screen(layout: Self.column(justify: .spaceBetween), [title, body, pay])).root
        #expect(try Self.frame(of: body.id, in: spread).maxY == 748 - 24)

        var card = LayerNode(kind: .card)
        card.layout = Self.column(spacing: 8)
        (card.width, card.height) = (LayerNode.Sizing(.fill(weight: 1)), LayerNode.Sizing(.fill(weight: 1)))
        let filled = Self.laidOut(Self.screen(layout: Self.column(), [Self.generated(.title, "Title"), card, Self.button("Pay")])).root
        #expect(try Self.frame(of: card.id, in: filled).maxY == 748 - 24)
    }

    @Test func aPinnedChildKeepsTheRootsSides() throws {
        let text = Self.generated(.text, "Terms apply", pinned: true)
        let filled = Self.laidOut(Self.screen(layout: Self.column(alignment: .fill), [Self.generated(.title, "T"), text])).root
        let frame = try Self.frame(of: text.id, in: filled)
        #expect(frame.minX == 20)
        #expect(frame.width == 353)

        let pay = Self.button("Pay")
        let desktop = Self.laidOut(Self.screen(device: "macbook-air", layout: Self.column(), [Self.generated(.title, "T"), pay])).root
        let box = desktop.frame.width - desktop.padding.leading - desktop.padding.trailing
        let button = try Self.frame(of: pay.id, in: desktop)
        #expect(button.minX == desktop.padding.leading)
        #expect(button.width == box)
    }

    // MARK: - A free screen

    @Test func aPinnedChildOnAFreeRootSitsAboveTheBottom() throws {
        let image = Self.fixed(.image, CGRect(x: 20, y: 100, width: 353, height: 200))
        let button = Self.fixed(.button, CGRect(x: 40, y: 300, width: 200, height: 50), pinned: true)
        let root = Self.laidOut(Self.screen(layout: nil, [image, button])).root
        #expect(try Self.frame(of: button.id, in: root) == CGRect(x: 40, y: 748, width: 200, height: 50))
        #expect(try Self.frame(of: image.id, in: root) == CGRect(x: 20, y: 100, width: 353, height: 200))
    }

    @Test func severalPinnedOnAFreeRootStackUpward() throws {
        let a = Self.fixed(.button, CGRect(x: 20, y: 200, width: 200, height: 50), pinned: true)
        let b = Self.fixed(.button, CGRect(x: 20, y: 300, width: 200, height: 44), pinned: true)
        let root = Self.laidOut(Self.screen(layout: nil, [a, b])).root
        let first = try Self.frame(of: a.id, in: root), second = try Self.frame(of: b.id, in: root)
        #expect(second.maxY == Self.bottom)
        #expect(first.maxY == second.minY - 12)
        #expect(Pinning.spacingOnAFreeRoot(.standard) == 12)
    }

    @Test func aHiddenPinnedChildTakesNoRoom() throws {
        var a = Self.fixed(.button, CGRect(x: 20, y: 200, width: 200, height: 50), pinned: true)
        var b = Self.fixed(.button, CGRect(x: 20, y: 300, width: 200, height: 44), pinned: true)
        b.isHidden = true
        let free = Self.laidOut(Self.screen(layout: nil, [a, b])).root
        #expect(try Self.frame(of: a.id, in: free).maxY == Self.bottom)

        a = Self.button("Continue")
        b = Self.button("Hidden")
        b.isHidden = true
        let column = Self.laidOut(Self.screen(layout: Self.column(), [Self.generated(.title, "T"), a, b])).root
        #expect(try Self.frame(of: a.id, in: column).maxY == Self.bottom)
    }

    @Test func pinnedChildrenTallerThanTheScreenOverflowWithoutTrapping() throws {
        var card = LayerNode(kind: .card)
        card.layout = Self.column(spacing: 8)
        card.width = LayerNode.Sizing(.fill(weight: 1))
        card.height = LayerNode.Sizing(.fixed)
        card.frame = CGRect(x: 20, y: 100, width: 353, height: 900)
        card.pin = .bottom
        card.children = [Self.generated(.text, "Inside")]
        let (column, diagnostics) = Self.laidOut(Self.screen(layout: Self.column(), [Self.generated(.title, "T"), card]))
        func frames(_ node: LayerNode) -> [CGRect] { [node.frame] + node.children.flatMap(frames) }
        #expect(frames(column).allSatisfy(Self.isFinite))
        #expect(try Self.frame(of: card.id, in: column).maxY == Self.bottom)
        #expect(diagnostics.contains(LayoutDiagnostic(node: column.id, kind: .overflow)))

        let free = Self.laidOut(Self.screen(layout: nil, [Self.fixed(.text, CGRect(x: 20, y: 100, width: 100, height: 20)), card])).root
        let onFree = try Self.frame(of: card.id, in: free)
        #expect(Self.isFinite(onFree))
        #expect(onFree.maxY == Self.bottom)
    }

    @Test func aPinnedChildFollowsItsScreenToAnotherDevice() throws {
        let freeButton = Self.fixed(.button, CGRect(x: 40, y: 300, width: 200, height: 50), pinned: true)
        let free = Self.screen(layout: nil, [Self.fixed(.text, CGRect(x: 20, y: 100, width: 200, height: 20)), freeButton])
        let columnButton = Self.button("Pay")
        var column = Self.screen(layout: Self.column(), [Self.generated(.title, "T"), columnButton])
        column.origin = CGPoint(x: 600, y: 0)
        var content = TreeContent()
        content.screens = [free, column]
        TreeRules.apply(to: &content, after: nil)
        let store = DesignStore(content: content)
        let iPad = DeviceFrame.named("ipad")
        #expect(Pinning.bottom(on: iPad) == CGFloat(1180 - 20 - 32))

        store.setDevice(of: free.id, to: "ipad")
        store.setDevice(of: column.id, to: "ipad")

        for (screenID, button) in [(free.id, freeButton.id), (column.id, columnButton.id)] {
            let root = try #require(store.tree.screens.first { $0.id == screenID }?.root)
            let node = try #require(root.children.first { $0.id == button })
            #expect(node.pin == .bottom)
            #expect(node.frame.maxY == Pinning.bottom(on: iPad))
        }
    }

    @Test func aNewElementGoesBelowWhatIsThereNotBelowThePins() throws {
        let title = Self.fixed(.title, CGRect(x: 20, y: 100, width: 228, height: 40))
        let button = Self.fixed(.button, CGRect(x: 40, y: 300, width: 200, height: 50), pinned: true)
        let screen = Self.screen(layout: nil, [title, button])
        var content = TreeContent()
        content.screens = [screen]
        TreeRules.apply(to: &content, after: nil)
        let store = DesignStore(content: content)
        let placed = try #require(store.tree.screens[0].root.children.first { $0.id == button.id })
        #expect(placed.frame.minY == 748)
        let frame = try #require(store.newElementFrame(.text, on: screen.id))
        #expect(frame.minY >= 140)
        #expect(frame.maxY < 748)
    }
}
