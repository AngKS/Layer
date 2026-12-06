import CoreGraphics
import Foundation
import Testing
@testable import Layer

@MainActor
private func makeStore(_ tree: TreeContent) -> (store: DesignStore, undo: UndoManager) {
    var tree = tree
    TreeRules.apply(to: &tree, after: nil)
    let undo = UndoManager()
    undo.groupsByEvent = false
    let store = DesignStore(content: tree)
    store.undoManager = undo
    return (store, undo)
}

private func leaf(_ frame: CGRect, text: String) -> LayerNode {
    var node = LayerNode(kind: .text)
    node.frame = frame
    node.content.text = text
    return node
}

private func group(_ children: [LayerNode]) -> LayerNode {
    var node = LayerNode(kind: .group)
    node.width = LayerNode.Sizing(.fit)
    node.height = LayerNode.Sizing(.fit)
    node.children = children
    return node
}

private func design(_ children: [LayerNode], origin: CGPoint = .zero, scale: CGFloat = 1) -> TreeContent {
    var screen = TreeScreen(name: "Screen", origin: origin, scale: scale, deviceID: nil)
    screen.root.children = children
    var content = TreeContent()
    content.screens = [screen]
    return content
}

@Suite("Undo among other edits on the tree")
@MainActor
struct UndoAmongEditsTests {
    private func place(of id: UUID, in store: DesignStore) -> CGRect? {
        store.index[id]?.hostShape.rect
    }

    @Test func aNodePutInAGroupTheAppMadeStaysOnItsScreenWhenBothAreUndone() throws {
        let x = leaf(CGRect(x: 40, y: 300, width: 60, height: 40), text: "X")
        let (store, undo) = makeStore(design([x], origin: CGPoint(x: 400, y: 0), scale: 0.5))
        let start = store.tree
        let screenID = try #require(start.screens.first?.id)
        let y1 = leaf(CGRect(x: 20, y: 250, width: 30, height: 30), text: "Y1")
        let y2 = leaf(CGRect(x: 150, y: 400, width: 30, height: 30), text: "Y2")
        let k = group([y1, y2])

        let app = store.beginEdit(by: .app)
        store.act(for: app) { #expect(store.add(k, to: .screen(screenID))) }
        #expect(store.move(x.id, to: .node(k.id)))
        store.act(for: app) { store.update(y1.id) { $0.content.text = "Renamed" } }
        store.endEdit(app)
        #expect(store.parent(of: x.id) == .node(k.id))

        undo.undo()
        #expect(store.tree.canvas.isEmpty)
        undo.undo()

        #expect(store.tree.canvas.isEmpty)
        #expect(store.tree == start)
    }

    @Test func aStepThatMadeAGroupStaysBelowOneThatPutSomethingInIt() throws {
        let x = leaf(CGRect(x: 40, y: 300, width: 60, height: 40), text: "X")
        let (store, undo) = makeStore(design([x], origin: CGPoint(x: 400, y: 0), scale: 0.5))
        let start = store.tree
        let screenID = try #require(start.screens.first?.id)
        let k = group([leaf(CGRect(x: 20, y: 250, width: 30, height: 30), text: "Y1"),
                       leaf(CGRect(x: 150, y: 400, width: 30, height: 30), text: "Y2")])

        let app = store.beginEdit(by: .app)
        store.act(for: app) { #expect(store.add(k, to: .screen(screenID))) }
        #expect(store.move(x.id, to: .node(k.id)))
        store.endEdit(app)
        #expect(!store.isLastStep(app))

        undo.undo()
        #expect(store.parent(of: x.id) == .screen(screenID))
        #expect(store.node(k.id) != nil)
        undo.undo()

        #expect(store.tree == start)
    }

    @Test func undoingADragThatRefittedAGroupKeepsAnotherEditToASibling() throws {
        let y = leaf(CGRect(x: 100, y: 100, width: 50, height: 50), text: "Y")
        let x = leaf(CGRect(x: 150, y: 150, width: 50, height: 50), text: "X")
        let g = group([y, x])
        let (store, undo) = makeStore(design([g]))
        #expect(place(of: g.id, in: store) == CGRect(x: 100, y: 100, width: 100, height: 100))

        let app = store.beginEdit(by: .app)
        store.act(for: app) { store.update(y.id) { $0.content.text = "Named" } }
        let drag = store.beginEdit()
        store.act(for: drag) { store.update(x.id) { $0.frame.origin.x = -50 } }
        #expect(place(of: x.id, in: store) == CGRect(x: 50, y: 150, width: 50, height: 50))
        #expect(store.node(y.id)?.frame.origin == CGPoint(x: 50, y: 0))
        store.act(for: app) { store.update(y.id) { $0.frame.size = CGSize(width: 80, height: 80) } }
        store.endEdit(drag)
        store.endEdit(app)
        #expect(store.isLastStep(drag))

        undo.undo()

        #expect(place(of: x.id, in: store) == CGRect(x: 150, y: 150, width: 50, height: 50))
        #expect(place(of: y.id, in: store) == CGRect(x: 100, y: 100, width: 80, height: 80))
        #expect(store.node(y.id)?.content.text == "Named")
        #expect(place(of: g.id, in: store) == CGRect(x: 100, y: 100, width: 100, height: 100))
    }

    @Test func siriTakesBackAMoveAfterASiblingWasDragged() throws {
        let y = leaf(CGRect(x: 100, y: 100, width: 50, height: 50), text: "Y")
        let x = leaf(CGRect(x: 150, y: 150, width: 50, height: 50), text: "X")
        let (store, _) = makeStore(design([group([y, x])]))

        let before = store.content
        store.asOwnStep { store.update(y.id) { $0.frame.origin.x += 10 } }
        let after = store.content
        #expect(place(of: y.id, in: store) == CGRect(x: 110, y: 100, width: 50, height: 50))
        store.update(x.id) { $0.frame.origin.x = -60 }
        #expect(place(of: x.id, in: store) == CGRect(x: 50, y: 150, width: 50, height: 50))

        store.asOwnStep { store.apply { $0.takeBack(after, to: before) } }

        #expect(place(of: y.id, in: store) == CGRect(x: 100, y: 100, width: 50, height: 50))
        #expect(place(of: x.id, in: store) == CGRect(x: 50, y: 150, width: 50, height: 50))
    }
}
