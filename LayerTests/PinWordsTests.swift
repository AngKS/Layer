import CoreGraphics
import Foundation
import Testing
@testable import Layer

// Pin bottom and unpin are look words (plan 3, Task 4): voice pins a screen's own child, or a row whole, and says why it
// won't pin anything else or move a pinned one up or down, and the canvas picture marks what is pinned.

@MainActor
@Suite struct PinWordsTests {
    @MainActor private struct Bench {
        let app: AppModel
        let handles: VoiceHandles
        let box: VoiceToolbox

        func handle(_ id: UUID) -> String { handles.handle(forNode: id) }
        func node(_ id: UUID) -> LayerNode? { app.store.node(id) }
        func root() -> LayerNode { app.store.tree.screens[0].root }
    }

    /// A call on a design of one iPhone screen, as `VoiceToolsTests` builds one.
    private static func bench(layout: LayerNode.Layout?, _ children: [LayerNode]) -> Bench {
        let app = AppModel(document: LayerDocument())
        app.phoneLine = PhoneLine()
        var screen = TreeScreen(name: "Form", origin: CGPoint(x: 4000, y: 4000), scale: 0.6, deviceID: nil)
        screen.root.layout = layout
        screen.root.children = children
        _ = app.store.addScreen(screen)
        let undo = UndoManager()
        undo.groupsByEvent = false
        app.store.undoManager = undo
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        return Bench(app: app, handles: handles, box: VoiceToolbox(model: app, handles: handles))
    }

    private static func generated(_ kind: ElementKind, _ words: String) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.content.text = words
        (node.width, node.height) = NaturalSize.defaultSizing(for: kind)
        return node
    }

    private static func fixed(_ kind: ElementKind, _ words: String, _ frame: CGRect) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.content.text = words
        node.frame = frame
        return node
    }

    private static let column = LayerNode.Layout.stack(LayerNode.Stack(axis: .vertical, spacing: 24, alignment: .start))

    // MARK: - The words

    @Test func pinWordsSetThePin() {
        let pins = ["pin bottom", "pin to bottom", "pin to the bottom", "pin", "pinned", "pinned to bottom", "pinned to the bottom"]
        for word in pins {
            var button = LayerNode(kind: .button)
            LookWords.look(from: [word]).apply(to: &button)
            #expect(button.pin == .bottom, "\(word)")
        }
        for word in ["unpin", "unpinned", "not pinned"] {
            var button = LayerNode(kind: .button)
            button.pin = .bottom
            LookWords.look(from: [word]).apply(to: &button)
            #expect(button.pin == nil, "\(word)")
        }
        #expect(LookWords.look(from: ["pin bottom", "28pt"]).withoutNumbers.pinned == true)
        #expect(LookWords.look(from: ["blue"]).pinned == nil)
    }

    // MARK: - Voice

    @Test func voicePinsAThingOnTheScreenItself() throws {
        let title = Self.generated(.title, "Checkout"), button = Self.generated(.button, "Pay"), note = Self.generated(.text, "Thanks")
        let bench = Self.bench(layout: Self.column, [title, button, note])
        _ = bench.box.styleElement(element: bench.handle(button.id), look: "pin bottom")
        #expect(bench.node(button.id)?.pin == .bottom)
        #expect(bench.root().children.last?.id == button.id)

        _ = bench.box.styleElement(element: bench.handle(button.id), look: "unpin")
        #expect(bench.node(button.id)?.pin == nil)
    }

    @Test func voicePinsARowItselfNotWhatItHolds() throws {
        var row = LayerNode(kind: .group)
        row.layout = .stack(LayerNode.Stack(axis: .horizontal, spacing: 12))
        (row.width, row.height) = (LayerNode.Sizing(.fill(weight: 1)), LayerNode.Sizing(.fit))
        row.children = [Self.generated(.button, "Back"), Self.generated(.button, "Pay")]
        let bench = Self.bench(layout: Self.column, [Self.generated(.title, "Checkout"), row])
        _ = bench.box.styleElement(element: bench.handle(row.id), look: "pin bottom")
        let pinned = try #require(bench.node(row.id))
        #expect(pinned.pin == .bottom)
        #expect(pinned.children.allSatisfy { $0.pin == nil })
    }

    @Test func voiceWontPinWhatIsntOnTheScreenItself() throws {
        let button = Self.generated(.button, "Pay")
        var card = LayerNode(kind: .card)
        card.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 8))
        (card.width, card.height) = (LayerNode.Sizing(.fill(weight: 1)), LayerNode.Sizing(.fit))
        card.padding = LayerNode.Padding(all: 16)
        card.children = [Self.generated(.text, "Total"), button]
        let bench = Self.bench(layout: Self.column, [card])
        let handle = bench.handle(button.id)
        let refusal = "\(handle) isn't directly on a screen, so it can't be pinned to the bottom."
        let before = bench.app.store.tree

        #expect(bench.box.styleElement(element: handle, look: "pin bottom") == refusal)
        #expect(bench.app.store.tree == before)

        let reply = bench.box.styleElement(element: handle, look: "blue, pin bottom")
        #expect(bench.node(button.id)?.style.tint == ColourWords.parse("blue"))
        #expect(bench.node(button.id)?.pin == nil)
        #expect(reply.contains(refusal))
    }

    @Test func voiceMovesAPinnedChildOnlySideways() throws {
        var button = Self.fixed(.button, "Go", CGRect(x: 40, y: 300, width: 200, height: 50))
        button.pin = .bottom
        let bench = Self.bench(layout: nil, [Self.fixed(.title, "Welcome", CGRect(x: 20, y: 80, width: 228, height: 40)), button])
        #expect(bench.node(button.id)?.frame.origin == CGPoint(x: 40, y: 748))

        let reply = bench.box.moveElement(element: bench.handle(button.id), x: "60", y: "100", width: nil, height: nil, takeOut: nil)
        #expect(bench.node(button.id)?.frame.origin == CGPoint(x: 60, y: 748))
        #expect(reply.contains("is pinned to the bottom, so it moves only sideways"))
    }

    @Test func voiceSaysAPinAsPin() {
        #expect(VoiceToolbox.words(for: [.look(.pin)]) == ["pin"])
    }

    // MARK: - The canvas picture

    @Test func thePictureTellsAPin() throws {
        var pinned = Self.generated(.button, "Pay")
        pinned.pin = .bottom
        let plain = Self.generated(.button, "Back")
        let bench = Self.bench(layout: Self.column, [Self.generated(.title, "Checkout"), plain, pinned])
        let handles = VoiceHandles()
        let lines = CanvasPicture.capture(from: bench.app, handles: handles).text(.full).split(separator: "\n").map(String.init)
        let pinnedLine = try #require(lines.first { $0.contains(#""Pay""#) })
        let plainLine = try #require(lines.first { $0.contains(#""Back""#) })
        #expect(pinnedLine.hasSuffix("[pinned]"), "\(pinnedLine)")
        #expect(!plainLine.contains("[pinned]"), "\(plainLine)")
    }
}
