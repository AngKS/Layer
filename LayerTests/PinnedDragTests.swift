import CoreGraphics
import Foundation
import Testing
@testable import Layer

// Dragging a pinned child (plan 3, Task 6): sideways along the bottom, loose only when it goes up by more than its own
// height, on a sketched screen and lifted out of a column screen alike, in one undo step.

/// An iPhone screen at (0, 0), drawn at full size, the view at zoom 1, with snapping to guides and grid off.
@MainActor
private struct Board {
    let model: AppModel
    let undo = UndoManager()
    let screen: TreeScreen.ID
    let drags = CanvasDrags()

    var store: DesignStore { model.store }

    init(layout: LayerNode.Layout? = nil, _ children: [LayerNode]) {
        model = AppModel(document: LayerDocument())
        model.canvasSize = CGSize(width: 1210, height: 834)
        model.viewport = Viewport(offset: .zero, scale: 1)
        var made = TreeScreen(name: "Form", origin: .zero, scale: 1, deviceID: nil)
        made.root.layout = layout
        made.root.children = children
        screen = model.store.addScreen(made)!
        model.store.updateCanvas {
            $0.snapsToGuides = false
            $0.snapsToGrid = false
        }
        model.tool = .select
        model.drags = drags
        undo.groupsByEvent = false
        model.store.undoManager = undo
    }

    var root: LayerNode { store.tree.screens.first { $0.id == screen }!.root }

    func node(_ id: UUID) -> LayerNode? { store.node(id) }
}

/// A finger's drag of one thing, as `SelectionLayer`'s gesture makes it (`CanvasDragLandingTests`' touch), with a
/// vertical translation too. It lands on the thing's middle.
@MainActor
private struct Touch {
    let ref: NodeRef
    let start: CGPoint
    let owner = CanvasDrags.Owner()

    init(_ id: UUID, on board: Board) {
        ref = board.store.ref(of: id)!
        let frame = board.store.placed(ref)!.frame
        start = CGPoint(x: frame.midX, y: frame.midY)
    }

    /// The finger has moved `translation` across the glass since it landed.
    func move(_ board: Board, by translation: CGSize) {
        board.drags.moveNode(ref, by: translation, startingAt: start, findsNewHome: true, owner: owner, model: board.model) { placed in
            board.drags.moveRule(for: placed, model: board.model)
        }
    }

    /// Its `onEnded`.
    func lift(_ board: Board) {
        board.drags.dropElement(ref, findsNewHome: true, owner: owner, model: board.model)
    }
}

@MainActor
@Suite struct PinnedDragTests {
    private static func pinnedButton(at frame: CGRect = CGRect(x: 40, y: 300, width: 200, height: 50)) -> LayerNode {
        var button = LayerNode(kind: .button)
        button.content.text = "Go"
        button.frame = frame
        button.pin = .bottom
        return button
    }

    private static func generated(_ kind: ElementKind, _ words: String) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.content.text = words
        (node.width, node.height) = NaturalSize.defaultSizing(for: kind)
        return node
    }

    @Test func comesLooseOnlyPastItsOwnHeight() {
        #expect(!Pinning.comesLoose(by: CGSize(width: 0, height: -50), height: 50, staysPinned: false))
        #expect(Pinning.comesLoose(by: CGSize(width: 0, height: -51), height: 50, staysPinned: false))
        #expect(!Pinning.comesLoose(by: CGSize(width: 300, height: 0), height: 50, staysPinned: false))
        #expect(!Pinning.comesLoose(by: CGSize(width: 0, height: -200), height: 50, staysPinned: true))
        #expect(ElementKind.allCases.allSatisfy { !$0.spec.staysPinned }, "no kind stays pinned until plan 4's tab bar")
    }

    @Test func aPinnedChildOnAFreeRootIsDraggedSideways() throws {
        let button = Self.pinnedButton()
        let board = Board([button])
        #expect(board.node(button.id)?.frame == CGRect(x: 40, y: 748, width: 200, height: 50))
        let touch = Touch(button.id, on: board)

        touch.move(board, by: CGSize(width: 30, height: -10))
        touch.move(board, by: CGSize(width: 60, height: -30))
        let moved = try #require(board.node(button.id))
        #expect(moved.frame.origin == CGPoint(x: 100, y: 748))
        #expect(moved.pin == .bottom)

        touch.lift(board)
        #expect(board.node(button.id)?.frame.origin == CGPoint(x: 100, y: 748))
        #expect(board.node(button.id)?.pin == .bottom)
        board.undo.undo()
        #expect(board.node(button.id)?.frame.origin == CGPoint(x: 40, y: 748))
    }

    @Test func draggedUpPastItsHeightItComesLoose() throws {
        let button = Self.pinnedButton()
        let board = Board([button])
        let touch = Touch(button.id, on: board)

        touch.move(board, by: CGSize(width: 0, height: -120))
        #expect(board.node(button.id)?.pin == nil)
        #expect(board.node(button.id)?.frame.minY == 628)

        touch.move(board, by: CGSize(width: 0, height: -20))
        #expect(board.node(button.id)?.pin == .bottom)
        #expect(board.node(button.id)?.frame.minY == 748)

        touch.move(board, by: CGSize(width: 0, height: -120))
        touch.lift(board)
        #expect(board.node(button.id)?.pin == nil)
        #expect(board.node(button.id)?.frame.minY == 628)

        board.undo.undo()
        #expect(board.node(button.id)?.pin == .bottom)
        #expect(board.node(button.id)?.frame.minY == 748)
    }

    @Test func whilePinnedNoRowTakesIt() throws {
        var column = LayerNode(kind: .group)
        column.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 8))
        column.frame = CGRect(x: 20, y: 640, width: 353, height: 180)
        column.children = [Self.generated(.text, "One"), Self.generated(.text, "Two")]
        let button = Self.pinnedButton()
        let board = Board([column, button])
        let touch = Touch(button.id, on: board)

        for step in 1...6 {
            touch.move(board, by: CGSize(width: CGFloat(step) * 10, height: -CGFloat(step) * 8))
            #expect(board.node(button.id)?.pin == .bottom)
            if case .insert? = board.drags.dropTarget { Issue.record("a row, column or grid took the pinned button at step \(step)") }
        }
        touch.lift(board)
        #expect(board.root.children.contains { $0.id == button.id }, "the button is still the root's own child")
        #expect(board.node(button.id)?.pin == .bottom)
    }

    @Test func aPinnedChildLiftedOutOfAColumnScreen() throws {
        let title = Self.generated(.title, "Checkout"), body = Self.generated(.body, "Two items")
        var button = Self.generated(.button, "Pay")
        button.width = LayerNode.Sizing(.fill(weight: 1))
        button.pin = .bottom
        let column = LayerNode.Layout.stack(LayerNode.Stack(axis: .vertical, spacing: 24, alignment: .start))

        let board = Board(layout: column, [title, body, button])
        let titleFrame = try #require(board.node(title.id)?.frame)
        let touch = Touch(button.id, on: board)
        let up = titleFrame.maxY - titleFrame.height / 4 - touch.start.y
        #expect(up < -50)
        touch.move(board, by: CGSize(width: 0, height: up / 2))
        touch.move(board, by: CGSize(width: 0, height: up))
        touch.lift(board)
        #expect(board.node(button.id)?.pin == nil)
        #expect(board.root.children.map(\.id) == [title.id, button.id, body.id])

        let again = Board(layout: column, [title, body, button])
        let small = Touch(button.id, on: again)
        small.move(again, by: CGSize(width: 0, height: -10))
        small.move(again, by: CGSize(width: 0, height: -20))
        small.lift(again)
        #expect(again.node(button.id)?.pin == .bottom)
        #expect(again.root.children.last?.id == button.id)
    }
}
