import CoreGraphics
import Foundation
import UIKit
import Testing
@testable import Layer

@Suite("Rotation geometry")
struct RotationGeometryTests {
    private func element() -> LayerNode {
        .leaf(.button, frame: CGRect(x: 20, y: 40, width: 100, height: 30), text: "Go", tint: Theme.accent)
    }

    @Test func anglesAreKeptBetweenZeroAnd360() {
        #expect(Rotation.normalized(-90) == 270)
        #expect(Rotation.normalized(450) == 90)
        #expect(Rotation.normalized(360) == 0)
        #expect(Rotation.normalized(0) == 0)
    }

    @Test func anAngleOfZeroIsNotSaved() {
        var item = element()
        item.setRotation(360)
        #expect(item.rotation == nil)
        item.setRotation(-30)
        #expect(item.rotation == 330)
    }

    @Test func anAngleSnapsToThe45sWhenClose() {
        #expect(Rotation.snapped(43) == (45, true))
        #expect(Rotation.snapped(40) == (40, false))
        #expect(Rotation.snapped(358) == (0, true))
        #expect(Rotation.snapped(-3) == (0, true))
    }

    @Test func aTurnedBoxHoldsItsMiddleButNotItsEmptyCorners() {
        let shape = TurnedRect(rect: CGRect(x: 0, y: 0, width: 100, height: 20), degrees: 45)
        #expect(shape.contains(CGPoint(x: 50, y: 10)))
        #expect(!shape.contains(CGPoint(x: 2, y: 2)))
    }

    @Test func aQuarterTurnStandsABoxOnItsEnd() {
        let shape = TurnedRect(rect: CGRect(x: 0, y: 0, width: 100, height: 20), degrees: 90)
        let bounds = shape.bounds
        #expect(abs(bounds.minX - 40) < 0.001 && abs(bounds.minY + 40) < 0.001)
        #expect(abs(bounds.width - 20) < 0.001 && abs(bounds.height - 100) < 0.001)
        #expect(abs(shape.down.dx + 1) < 0.001 && abs(shape.down.dy) < 0.001)
    }

    @Test func theBoxRoundTurnedBoxesAtTheirAngleHoldsThemAll() throws {
        let first = TurnedRect(rect: CGRect(x: 0, y: 0, width: 80, height: 30), degrees: 30)
        let second = TurnedRect(rect: CGRect(x: 120, y: 90, width: 50, height: 60), degrees: 30)
        let box = try #require(TurnedRect.enclosing([first, second], at: 30))
        #expect(box.degrees == 30)
        for point in first.corners + second.corners {
            #expect(box.contains(point))
        }
        #expect(TurnedRect.enclosing([], at: 30) == nil)
    }

    @Test func anAngleIsSavedAndReadBackAndAnUprightOneIsNotWritten() throws {
        var turned = element()
        turned.setRotation(30)
        let back = try JSONDecoder().decode(LayerNode.self, from: JSONEncoder().encode(turned))
        #expect(back.rotation == 30)

        let upright = try JSONEncoder().encode(element())
        #expect(!String(decoding: upright, as: UTF8.self).contains("\"rotation\""))
        #expect(try JSONDecoder().decode(LayerNode.self, from: upright).rotation == nil)
    }

    @Test func anAngleReadFromAFileIsKeptAsAnyOther() throws {
        var turned = element()
        turned.setRotation(30)
        let saved = String(decoding: try JSONEncoder().encode(turned), as: UTF8.self)
        try #require(saved.contains("\"rotation\":30"))
        func read(_ value: String) throws -> Double? {
            let decoder = JSONDecoder()
            decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
            let file = saved.replacingOccurrences(of: "\"rotation\":30", with: "\"rotation\":\(value)")
            return try decoder.decode(LayerNode.self, from: Data(file.utf8)).rotation
        }
        #expect(try read("720") == nil)
        #expect(try read("-30") == 330)
        #expect(try read("390") == 30)
        #expect(try read("\"nan\"") == nil)
        #expect(try read("\"-inf\"") == nil)
    }
}

private func element(_ kind: ElementKind, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> LayerNode {
    .leaf(kind, frame: CGRect(x: x, y: y, width: width, height: height), text: kind.placeholder, tint: Theme.accent)
}

@MainActor
private struct TurnBoard {
    let model: AppModel
    let screen: TreeScreen.ID
    let title: NodeRef
    let body: NodeRef
    let button: NodeRef
    let note: NodeRef
    let undo = UndoManager()

    var store: DesignStore { model.store }

    init(settings: UserDefaults = AppSettings.defaults) {
        model = AppModel(document: LayerDocument(), settings: settings)
        model.canvasSize = CGSize(width: 1210, height: 834)
        let nodes = [
            element(.title, 80, 100, 228, 40),
            element(.body, 40, 200, 300, 60),
            element(.button, 28, 700, 337, 60),
        ]
        let store = model.store
        let screenID = store.addFreeScreen(nodes, origin: CGPoint(x: 100, y: 50), scale: 0.5)
        screen = screenID
        let placed = nodes.map { NodeRef(host: .screen(screenID), node: $0.id) }
        (title, body, button) = (placed[0], placed[1], placed[2])
        note = store.addOnCanvas(element(.stickyNote, 500, 100, 140, 130), scale: 1)
        undo.groupsByEvent = false
        model.store.undoManager = undo
    }

    func canvasFrame(_ ref: NodeRef) -> CGRect {
        store.canvasFrame(of: .element(ref)) ?? .null
    }

    func turn(_ ref: NodeRef, to degrees: Double) {
        store.update(ref.node) { $0.rotation = Rotation.kept(degrees) }
    }

    func rotation(of ref: NodeRef) -> Double? {
        store.placed(ref).flatMap { Rotation.kept($0.degrees) }
    }
}

@MainActor
@Suite("Turned things on the board")
struct TurnedThingsOnTheBoardTests {
    @Test func aTapInTheEmptyCornerOfATurnedElementMissesIt() throws {
        let board = TurnBoard()
        board.turn(board.button, to: 45)
        let found = try #require(board.store.placed(board.button))
        let upright = found.placement.canvasRect(for: found.frame)
        let corner = board.model.viewport.viewPoint(for: CGPoint(x: upright.minX + 4, y: upright.minY + 4))
        #expect(board.model.hoverTarget(at: corner) == .screen(board.screen))
        let middle = board.model.viewport.viewPoint(for: CGPoint(x: upright.midX, y: upright.midY))
        #expect(board.model.hoverTarget(at: middle) == .element(board.button))
    }

    @Test func aLassoRoundATurnedShapePicksIt() throws {
        let board = TurnBoard()
        board.turn(board.button, to: 45)
        let shape = try #require(board.store.canvasShape(of: .element(board.button)))
        #expect(board.store.things(enclosedBy: shape.corners) == [.element(board.button)])
    }

    @Test func aLassoRoundOnlyTheEmptyCornersDoesNot() throws {
        let board = TurnBoard()
        board.turn(board.button, to: 45)
        let frame = TurnedRect(rect: try #require(board.store.canvasShape(of: .element(board.button))).rect, degrees: 0)
        #expect(board.store.things(enclosedBy: frame.corners).isEmpty)
    }

    @Test func aTurnedElementTakesUpTheBoxRoundItsShape() throws {
        let board = TurnBoard()
        let rect = board.canvasFrame(board.note)
        board.turn(board.note, to: 30)
        #expect(board.canvasFrame(board.note) == TurnedRect(rect: rect, degrees: 30).bounds)
    }

    @Test func whatTheDesignCoversTakesInATurnedShape() throws {
        let board = TurnBoard()
        board.turn(board.note, to: 45)
        let shape = try #require(board.store.canvasShape(of: .element(board.note)))
        let covered = try #require(board.store.contentBounds)
        #expect(covered.contains(shape.bounds), "\(covered) crops the turned note's \(shape.bounds)")
    }

    @Test func movingSeveralThingsMovesATurnedOneByItsBox() throws {
        let board = TurnBoard()
        board.turn(board.note, to: 30)
        let noteBox = board.canvasFrame(board.note)
        let titleBox = board.canvasFrame(board.title)
        board.store.position([
            .element(board.note): CGPoint(x: noteBox.minX + 10, y: noteBox.minY + 10),
            .element(board.title): CGPoint(x: titleBox.minX + 10, y: titleBox.minY + 10),
        ])
        let moved = board.canvasFrame(board.note)
        #expect(abs(moved.minX - noteBox.minX - 10) <= 1 && abs(moved.minY - noteBox.minY - 10) <= 1)
        #expect(board.store.placed(board.note)?.degrees == 30)
    }

    @Test func aligningLinesUpTheTurnedShapesBoxes() throws {
        let board = TurnBoard()
        let long = board.store.addOnCanvas(element(.button, 500, 300, 200, 40), scale: 1)
        board.turn(long, to: 90)
        let second = board.store.addOnCanvas(element(.stickyNote, 300, 100, 140, 130), scale: 1)
        board.store.align(.several([.element(long), .element(second)]), .left)
        #expect(abs(board.canvasFrame(long).minX - 300) <= 1)
        #expect(abs(board.canvasFrame(second).minX - 300) <= 1)
    }
}

@MainActor
@Suite("Turning one element")
struct TurningOneElementTests {
    @Test func resizingATurnedBoxKeepsTheOppositeCornerInPlace() {
        let frame = CGRect(x: 100, y: 100, width: 200, height: 50)
        let resized = ElementLayout.resizedTurned(frame, degrees: 30, from: .bottomRight, by: CGSize(width: 40, height: 30), kind: .stickyNote)
        let before = TurnedRect(rect: frame, degrees: 30).corner(.topLeft)
        let after = TurnedRect(rect: resized, degrees: 30).corner(.topLeft)
        #expect(abs(after.x - before.x) <= 0.01 && abs(after.y - before.y) <= 0.01)
        #expect(resized.size == CGSize(width: 250, height: 56))
    }

    @Test func resizingAnUprightBoxIsAsBefore() {
        let frame = CGRect(x: 100.4, y: 80.3, width: 200, height: 50)
        let drag = CGSize(width: 13.6, height: -7.2)
        for corner in ElementLayout.Corner.allCases {
            #expect(ElementLayout.resizedTurned(frame, degrees: 0, from: corner, by: drag, kind: .stickyNote)
                == ElementLayout.resizedKeepingShape(frame, from: corner, by: drag, kind: .stickyNote))
        }
    }

    @Test func aTurnIsOneUndoStep() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        #expect(board.model.beginTurn())
        #expect(board.model.isTurning && board.model.isAdjusting)
        #expect(!board.model.beginTurn())
        board.model.turnSelection(by: 10, snaps: false)
        board.model.turnSelection(by: 20, snaps: false)
        board.model.turnSelection(by: 35, snaps: false)
        board.model.endTurn()
        #expect(!board.model.isTurning && !board.model.isAdjusting)
        #expect(board.rotation(of: board.note) == 35)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
    }

    @Test func aTurnSnapsToThe45sWhenClose() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        board.model.beginTurn()
        #expect(board.model.turnSelection(by: 43, snaps: true))
        #expect(board.rotation(of: board.note) == 45)
        #expect(board.model.snappedTurn == 45)
        #expect(!board.model.turnSelection(by: 30, snaps: true))
        #expect(board.rotation(of: board.note) == 30)
        #expect(board.model.snappedTurn == nil)
        board.model.endTurn()
    }

    @Test func noTickForTheMarkATurnStartsOn() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        board.model.beginTurn()
        #expect(board.model.turnSelection(by: 2, snaps: true))
        #expect(board.rotation(of: board.note) == nil, "it holds upright")
        #expect(board.model.snappedTurn == nil)
        board.model.turnSelection(by: -3, snaps: true)
        #expect(board.model.snappedTurn == nil)
        board.model.turnSelection(by: 20, snaps: true)
        #expect(board.model.snappedTurn == nil)
        board.model.turnSelection(by: 2, snaps: true)
        #expect(board.model.snappedTurn == 0)
        board.model.endTurn()

        board.turn(board.note, to: 43)
        board.model.beginTurn()
        board.model.turnSelection(by: 3, snaps: true)
        #expect(board.rotation(of: board.note) == 45 && board.model.snappedTurn == nil)
        board.model.endTurn()
        board.select([board.title, board.note])
        board.model.beginTurn()
        board.model.turnSelection(by: 1, snaps: true)
        #expect(board.model.snappedTurn == nil)
        board.model.turnSelection(by: 44, snaps: true)
        #expect(board.model.snappedTurn == 45)
        board.model.endTurn()
    }

    @Test func aTurnCarriesOnFromTheAngleItHad() {
        let board = TurnBoard()
        board.turn(board.note, to: 100)
        board.model.selection = .element(board.note)
        board.model.beginTurn()
        board.model.turnSelection(by: 25, snaps: false)
        #expect(board.rotation(of: board.note) == 125)
        board.model.turnSelection(by: 300, snaps: false)
        #expect(board.rotation(of: board.note) == 40)
        board.model.endTurn()
        #expect(board.model.selectionTurn == 40)
    }

    @Test func aLockedElementOrAScreenCannotBeTurned() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        #expect(board.model.canTurnSelection)
        board.store.update(board.note.node) { $0.isLocked = true }
        #expect(!board.model.canTurnSelection)
        board.model.beginTurn()
        board.model.turnSelection(by: 30, snaps: false)
        #expect(!board.model.isTurning && !board.model.isAdjusting && !board.store.isHoldingEdit)
        board.model.endTurn()
        board.model.rotateSelection(by: 15)
        #expect(board.rotation(of: board.note) == nil)

        board.store.update(board.note.node) { $0.isLocked = false }
        let before = board.store.tree
        board.model.selection = .screen(board.screen)
        #expect(!board.model.canTurnSelection)
        board.model.selection = .several([.screen(board.screen), .element(board.note)])
        #expect(!board.model.canTurnSelection)
        board.model.beginTurn()
        board.model.turnSelection(by: 30, snaps: false)
        #expect(!board.model.isTurning && !board.store.isHoldingEdit)
        board.model.endTurn()
        #expect(!board.store.isHoldingEdit)
        #expect(board.store.tree == before)
    }

    @Test func aTurnDuringASpokenCommandIsAStepOfItsOwn() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        board.store.beginHeldEdit()
        board.store.actingForCommand { board.store.update(board.title.node) { $0.frame.origin.x += 10 } }
        board.model.endTurn()
        #expect(board.store.isHoldingEdit)
        board.model.beginTurn()
        board.model.turnSelection(by: 20, snaps: false)
        board.model.endTurn()
        #expect(board.store.isHoldingEdit, "the turn must leave the command's step open")
        board.store.actingForCommand { board.store.update(board.title.node) { $0.frame.origin.x += 10 } }
        board.store.endHeldEdit()
        #expect(board.rotation(of: board.note) == 20)
        board.undo.undo()
        #expect(board.store.placed(board.title)?.frame.minX == 80)
        #expect(board.rotation(of: board.note) == 20)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
        #expect(!board.undo.canUndo)
    }

    @Test func aSpokenCommandEndingMidTurnLeavesTheTurnOneStep() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        board.model.beginTurn()
        board.store.beginHeldEdit()
        board.model.turnSelection(by: 10, snaps: false)
        board.store.endHeldEdit()
        board.model.turnSelection(by: 20, snaps: false)
        board.model.turnSelection(by: 30, snaps: false)
        board.model.endTurn()
        #expect(!board.store.isHoldingEdit)
        #expect(board.rotation(of: board.note) == 30)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
    }

    @Test func aSpokenCommandStartedMidTurnKeepsItsStepAfterTheTurn() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        board.model.beginTurn()
        board.store.beginHeldEdit()
        board.model.turnSelection(by: 20, snaps: false)
        board.model.endTurn()
        #expect(board.store.isHoldingEdit, "the command's step must still be open")
        let mark = board.store.historyMark
        board.store.actingForCommand { board.store.update(board.title.node) { $0.frame.origin.x += 10 } }
        board.store.actingForCommand { board.store.update(board.title.node) { $0.frame.origin.x += 10 } }
        board.store.endHeldEdit()
        #expect(board.store.historyMark == mark + 1, "the command's changes are one step")
        board.undo.undo()
        #expect(board.store.placed(board.title)?.frame.minX == 80)
        #expect(board.rotation(of: board.note) == 20)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
    }

    @Test func aTurnBegunDuringADragLeavesTheDragItsOwnStep() throws {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        let frame = try #require(board.store.placed(board.note)).frame
        board.store.beginEdit()
        board.store.update(board.note.node) { $0.frame.origin.x += 3 }
        board.model.beginTurn()
        board.store.endEdit()
        #expect(board.model.isTurning && board.store.isEditing(by: .turn))
        board.model.turnSelection(by: 20, snaps: false)
        board.model.endTurn()
        #expect(!board.store.isEditing)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
        #expect(board.store.placed(board.note)?.frame == frame.offsetBy(dx: 3, dy: 0))
        board.undo.undo()
        #expect(board.store.placed(board.note)?.frame == frame)
        #expect(!board.undo.canUndo)
    }

    @Test func aTurnNeverClosesAHoldItDidNotOpen() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        board.model.beginTurn()
        board.store.beginHeldEdit()
        board.store.endHeldEdit()
        board.store.beginHeldEdit()
        board.model.turnSelection(by: 20, snaps: false)
        board.model.endTurn()
        #expect(board.store.isHoldingEdit, "the second command's step must still be open")
        board.store.actingForCommand { board.store.update(board.title.node) { $0.frame.origin.x += 10 } }
        board.store.endHeldEdit()
        board.undo.undo()
        #expect(board.store.placed(board.title)?.frame.minX == 80)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
    }

    @Test func aTurnStaysOneStepWhenAnotherEditEndsInsideIt() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        board.store.beginHeldEdit()
        board.model.beginTurn()
        board.store.beginEdit()
        board.store.update(board.title.node) { $0.frame.origin.x += 10 }
        board.store.endEdit()
        board.model.turnSelection(by: 10, snaps: false)
        board.store.endHeldEdit()
        let mark = board.store.historyMark
        board.model.turnSelection(by: 20, snaps: false)
        board.model.turnSelection(by: 30, snaps: false)
        #expect(board.store.historyMark == mark, "no frame of the turn is a step of its own")
        board.model.endTurn()
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
        #expect(board.store.placed(board.title)?.frame.minX == 90)
        board.undo.undo()
        #expect(board.store.placed(board.title)?.frame.minX == 80)
        #expect(!board.undo.canUndo)
    }

    @Test func endingAHoldNoCommandOpenedLeavesTheTurnsStepOpen() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        board.store.beginEdit()
        board.model.beginTurn()
        board.store.endEdit()
        board.store.endHeldEdit()
        board.store.beginHeldEdit()
        board.model.turnSelection(by: 20, snaps: false)
        board.model.endTurn()
        #expect(board.store.isHoldingEdit, "the command's hold must still be open")
        board.store.actingForCommand { board.store.update(board.title.node) { $0.frame.origin.x += 10 } }
        board.store.endHeldEdit()
        board.undo.undo()
        #expect(board.store.placed(board.title)?.frame.minX == 80)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
    }

    @Test func aHandleDraggedAndLetGoDuringATurnIsAStepOfItsOwn() throws {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        let frame = try #require(board.store.placed(board.note)).frame
        board.model.beginTurn()
        board.model.turnSelection(by: 10, snaps: false)
        board.store.beginEdit()
        board.store.update(board.note.node) { $0.frame.size.width += 20 }
        board.store.endEdit()
        #expect(board.model.isTurning && board.store.isEditing(by: .turn))
        board.model.turnSelection(by: 20, snaps: false)
        board.model.endTurn()
        board.undo.undo()
        #expect(board.store.placed(board.note)?.frame == frame)
        #expect(board.rotation(of: board.note) == 20)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
        #expect(!board.undo.canUndo)
    }

    @Test func aDragGoingOnAfterTheKnobIsLetGoIsOneStepOfItsOwn() throws {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        let frame = try #require(board.store.placed(board.note)).frame
        board.model.beginTurn()
        board.model.turnSelection(by: 10, snaps: false)
        board.store.beginEdit()
        board.store.update(board.note.node) { $0.frame.size.width += 20 }
        let mark = board.store.historyMark
        board.model.endTurn()
        board.store.update(board.note.node) { $0.frame.size.width += 20 }
        board.store.update(board.note.node) { $0.frame.size.width += 20 }
        #expect(board.store.historyMark == mark, "nothing is a step of its own while the finger is still down")
        board.store.endEdit()
        board.undo.undo()
        #expect(board.store.placed(board.note)?.frame == frame)
        #expect(board.rotation(of: board.note) == 10)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
    }

    @Test func lettingGoOfTheKnobMidDragLeavesTheSelectionBeingAdjusted() throws {
        let board = TurnBoard()
        board.store.updateCanvas { $0.snapsToGuides = false }
        let drags = CanvasDrags()
        board.model.drags = drags
        board.model.selection = .element(board.note)
        #expect(board.model.beginTurn())
        board.model.turnSelection(by: 10, snaps: false)
        let owner = CanvasDrags.Owner()
        board.drag(drags, board.note, by: 10, from: CGPoint(x: 560, y: 160), owner: owner)
        board.model.endTurn()
        #expect(board.model.isAdjusting, "the drag goes on")
        board.drag(drags, board.note, by: 20, from: CGPoint(x: 560, y: 160), owner: owner)
        drags.dropElement(board.note, findsNewHome: true, owner: owner, model: board.model)
        #expect(!board.model.isAdjusting)
    }

    @Test func aTurnWhileAScreenIsGeneratedIsAStepOfItsOwn() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        let generation = board.store.beginEdit(by: .app)
        board.store.act(for: generation) { board.store.update(board.title.node) { $0.frame.origin.x += 10 } }
        board.model.beginTurn()
        board.model.turnSelection(by: 20, snaps: false)
        board.model.endTurn()
        let mark = board.store.historyMark
        board.store.act(for: generation) { board.store.update(board.title.node) { $0.frame.origin.x += 10 } }
        board.store.act(for: generation) { board.store.update(board.title.node) { $0.frame.origin.x += 10 } }
        #expect(board.store.historyMark == mark, "nothing is a step of its own while the screen is still being written")
        board.store.endEdit(generation)
        board.undo.undo()
        #expect(board.store.placed(board.title)?.frame.minX == 80)
        #expect(board.rotation(of: board.note) == 20)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
        #expect(!board.undo.canUndo)
    }

    @Test func aCommandStartedDuringATurnThatCutADragShortKeepsItsStep() throws {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        let frame = try #require(board.store.placed(board.note)).frame
        board.store.beginEdit()
        board.store.update(board.note.node) { $0.frame.origin.x += 3 }
        board.model.beginTurn()
        board.store.endEdit()
        board.store.beginHeldEdit()
        board.model.turnSelection(by: 20, snaps: false)
        board.model.endTurn()
        #expect(board.store.isHoldingEdit, "the command's step must still be open")
        let mark = board.store.historyMark
        board.store.actingForCommand { board.store.update(board.title.node) { $0.frame.origin.x += 10 } }
        board.store.actingForCommand { board.store.update(board.title.node) { $0.frame.origin.x += 10 } }
        #expect(board.store.historyMark == mark + 1)
        board.store.endHeldEdit()
        board.undo.undo()
        #expect(board.store.placed(board.title)?.frame.minX == 80)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
        board.undo.undo()
        #expect(board.store.placed(board.note)?.frame == frame)
        #expect(!board.undo.canUndo)
    }

    @Test(arguments: [true, false])
    func aPanelChangeAroundATurnLeavesNoEditOpen(panelFirst: Bool) async throws {
        let board = TurnBoard()
        board.model.adjustmentPause = .milliseconds(20)
        board.model.selection = .element(board.note)
        let before = board.store.tree
        let panel = { board.model.adjusting { board.store.update(board.title.node) { $0.frame.origin.x += 10 } } }
        if panelFirst {
            panel()
            board.model.beginTurn()
        } else {
            board.model.beginTurn()
            panel()
        }
        board.model.turnSelection(by: 20, snaps: false)
        try await Task.sleep(for: .milliseconds(150))
        board.model.endTurn()
        for _ in 0..<100 where board.store.isEditing {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(!board.store.isEditing)
        board.undo.undo()
        let titleBack = board.store.placed(board.title)?.frame.minX == 80
        let turnBack = board.rotation(of: board.note) == nil
        #expect(titleBack != turnBack)
        board.undo.undo()
        #expect(board.store.tree == before)
        #expect(!board.undo.canUndo)
    }

    @Test func closingMidTurnEndsTheTurn() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        board.model.beginTurn()
        board.model.turnSelection(by: 20, snaps: false)
        board.model.close()
        #expect(!board.model.isTurning)
        #expect(!board.store.isEditing)
        #expect(board.model.document.current.content.node(board.note.node)?.rotation == 20)
    }

    @Test func aTurnEndsWhenWhatItTurnsIsLetGo() throws {
        try withOwnSettings { settings in
            let board = TurnBoard(settings: settings)
            board.model.selection = .element(board.note)
            #expect(board.model.beginTurn())
            board.model.turnSelection(by: 20, snaps: false)
            let note = try #require(board.model.selectionViewRect)
            board.model.pencilTouched(at: CGPoint(x: note.midX, y: note.midY))
            #expect(board.model.selection == nil)
            #expect(!board.model.isTurning && !board.model.isAdjusting)
            #expect(!board.store.isEditing)
            board.turn(board.title, to: 10)
            board.undo.undo()
            #expect(board.rotation(of: board.title) == nil)
            #expect(board.rotation(of: board.note) == 20)
            board.model.selection = .element(board.title)
            #expect(board.model.beginTwist())
            board.model.endTwist()
            #expect(board.model.beginTurn())
            board.model.endTurn()
        }
    }

    @Test func aTurnEndsWhenSomethingElseIsSelected() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        board.model.beginTurn()
        board.model.turnSelection(by: 20, snaps: false)
        board.model.selection = .element(board.title)
        #expect(!board.model.isTurning && !board.store.isEditing)
        #expect(!board.model.turnSelection(by: 30, snaps: false))
        #expect(board.rotation(of: board.title) == nil && board.rotation(of: board.note) == 20)
    }

    @Test func aTwistEndsItsTurnOnlyAsItsFingersLift() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        #expect(board.model.beginTwist())
        board.model.selection = nil
        #expect(board.model.isTurning && board.model.isTwisting)
        board.model.endTwist()
        #expect(!board.model.isTurning && !board.store.isEditing)
    }

    @Test func resettingTheTurnStandsItUpright() {
        let board = TurnBoard()
        board.turn(board.note, to: 70)
        board.model.selection = .element(board.note)
        board.model.resetSelectionTurn()
        #expect(board.rotation(of: board.note) == nil)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == 70)
    }

    @Test func rotatingBySteps() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        board.model.rotateSelection(by: -15)
        #expect(board.rotation(of: board.note) == 345)
        board.model.rotateSelection(by: 30)
        #expect(board.rotation(of: board.note) == 15)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == 345)
    }

    @Test func theKnobHangsBelowTheElementInItsOwnAxes() throws {
        let board = TurnBoard()
        board.model.viewport = Viewport(offset: CGPoint(x: 40, y: 20), scale: 2)
        board.turn(board.button, to: 90)
        board.model.selection = .element(board.button)
        let shape = board.model.viewport.viewShape(for: try #require(board.model.selectionShape))
        let knob = try #require(board.model.knobViewPoint)
        #expect(abs(knob.x - (shape.centre.x - 30 - AppModel.knobStem)) < 0.01)
        #expect(abs(knob.y - shape.centre.y) < 0.01)
    }

    @Test func thePopoverKeepsClearOfTheKnob() throws {
        let board = TurnBoard()
        board.turn(board.note, to: 10)
        board.model.selection = .element(board.note)
        let knob = try #require(board.model.knobViewPoint)
        let area = try #require(board.model.selectionViewRect)
        #expect(area.contains(knob))
        let shape = board.model.viewport.viewShape(for: try #require(board.model.selectionShape))
        #expect(area.contains(shape.bounds))
    }

    @Test func aTurnedElementIsWhereItsShapeIs() throws {
        let board = TurnBoard()
        board.turn(board.button, to: 90)
        let rect = try #require(board.model.viewRect(of: .element(board.button)))
        #expect(abs(rect.width - 30) < 0.01 && abs(rect.height - 168.5) < 0.01)
    }
}

private struct Placed: Equatable {
    var frame: CGRect
    var rotation: Double?
}

private extension TurnBoard {
    func placed(_ refs: [NodeRef]) -> [Placed?] {
        refs.map { ref in store.placed(ref).map { Placed(frame: $0.frame, rotation: Rotation.kept($0.degrees)) } }
    }

    func centre(of ref: NodeRef) -> CGPoint {
        store.canvasShape(of: .element(ref))?.centre ?? CGPoint(x: CGFloat.nan, y: .nan)
    }

    func canvasRect(_ ref: NodeRef) -> CGRect {
        store.canvasShape(of: .element(ref))?.rect ?? .null
    }

    func select(_ refs: [NodeRef]) {
        model.selection = CanvasSelection(refs.map { .element($0) })
    }

    func knobTurn(_ angles: Double...) {
        model.beginTurn()
        for angle in angles { model.turnSelection(by: angle, snaps: true) }
        model.endTurn()
    }

    func addDrawing() -> NodeRef {
        store.addOnCanvas(element(.drawing, 612.37, 288.91, 87.13, 41.77), scale: 1)
    }
}

private func isClose(_ a: CGPoint, _ b: CGPoint, within slack: CGFloat = 1) -> Bool {
    abs(a.x - b.x) <= slack && abs(a.y - b.y) <= slack
}

@MainActor
@Suite("Turning several things")
struct TurningSeveralThingsTests {
    @Test func turningSeveralThingsAndBackPutsEverythingExactlyWhereItWas() throws {
        let board = TurnBoard()
        let things = [board.title, board.button, board.note, board.addDrawing()]
        board.select(things)
        let before = board.placed(things)
        #expect(board.model.beginTurn())
        board.model.turnSelection(by: 37, snaps: true)
        for (ref, was) in zip(things, before) {
            #expect(board.rotation(of: ref) == 37)
            #expect(board.placed([ref])[0]?.frame != was?.frame)
        }
        board.model.turnSelection(by: 0, snaps: true)
        board.model.endTurn()
        #expect(board.placed(things) == before)
    }

    @Test func manySmallTurnsDoNotDrift() {
        let board = TurnBoard()
        let things = [board.title, board.button, board.note, board.addDrawing()]
        board.select(things)
        let before = board.placed(things)
        board.model.beginTurn()
        for step in 1...90 { board.model.turnSelection(by: Double(step), snaps: true) }
        board.model.endTurn()
        #expect(things.allSatisfy { board.rotation(of: $0) == 90 })
        for _ in 0..<3 { board.knobTurn(30) }
        #expect(things.allSatisfy { board.rotation(of: $0) == 180 })
        board.knobTurn(-180)
        board.model.resetSelectionTurn()
        #expect(board.placed(things) == before)
    }

    @Test func severalThingsTurnAboutTheMiddleOfTheirOutline() throws {
        let board = TurnBoard()
        let other = board.store.addOnCanvas(element(.stickyNote, 720, 330, 100, 60), scale: 1)
        let things = [board.note, other]
        board.select(things)
        let outline = board.canvasFrame(board.note).union(board.canvasFrame(other))
        let middle = CGPoint(x: outline.midX, y: outline.midY)
        #expect(isClose(try #require(board.model.selectionShape).centre, middle, within: 0.001))
        let centres = things.map(board.centre(of:))
        board.knobTurn(180)
        for (ref, centre) in zip(things, centres) {
            #expect(board.rotation(of: ref) == 180)
            #expect(isClose(board.centre(of: ref), CGPoint(x: 2 * middle.x - centre.x, y: 2 * middle.y - centre.y)))
        }
    }

    @Test func aLockedMemberStaysWhileTheRestTurn() {
        let board = TurnBoard()
        board.store.update(board.note.node) { $0.isLocked = true }
        board.select([board.title, board.button, board.note])
        let note = board.placed([board.note])
        let outline = board.canvasFrame(board.title).union(board.canvasFrame(board.button)).union(board.canvasFrame(board.note))
        let pivot = CGPoint(x: outline.midX, y: outline.midY)
        let turning = [board.title, board.button]
        let centres = turning.map(board.centre(of:))
        #expect(board.model.canTurnSelection)
        board.knobTurn(50)
        #expect(board.placed([board.note]) == note)
        for (ref, centre) in zip(turning, centres) {
            #expect(board.rotation(of: ref) == 50)
            #expect(isClose(board.centre(of: ref), Rotation.rotate(centre, about: pivot, by: 50)))
        }
    }

    @Test func turningNeverMovesAnElementOffItsScreen() throws {
        let board = TurnBoard()
        let far = board.store.addOnCanvas(element(.stickyNote, 1200, 600, 140, 130), scale: 1)
        board.select([board.button, far])
        let outline = board.canvasFrame(board.button).union(board.canvasFrame(far))
        let wanted = Rotation.rotate(board.centre(of: board.button), about: CGPoint(x: outline.midX, y: outline.midY), by: 90)
        let screen = try #require(board.store.treeScreen(board.screen))
        #expect(!screen.canvasFrame(on: board.store.tree.device(of: screen)).contains(wanted))
        board.knobTurn(90)
        #expect(board.rotation(of: board.button) == 90)
        #expect(isClose(board.centre(of: board.button), wanted))
        #expect(board.store.hostScreen(of: board.button.node) == board.screen)
        #expect(board.model.selection == CanvasSelection([.element(board.button), .element(far)]))
    }

    @Test func afterAMoveTheyTurnAboutTheirNewMiddle() throws {
        let board = TurnBoard()
        board.turn(board.note, to: 20)
        let things = [board.title, board.button, board.note]
        board.select(things)
        let before = things.map(board.canvasRect)
        board.knobTurn(30)
        #expect(board.rotation(of: board.title) == 30 && board.rotation(of: board.note) == 50)

        board.model.selectionWillMove()
        var origins: [CanvasSelection: CGPoint] = [:]
        for ref in things {
            let box = board.canvasFrame(ref)
            origins[.element(ref)] = CGPoint(x: box.minX + 100, y: box.minY)
        }
        board.store.position(origins)
        board.model.selectionMoved(by: CGSize(width: 100, height: 0))
        #expect(board.model.selectionTurn == 30)

        board.knobTurn(-30)
        for (ref, was) in zip(things, before) {
            let now = board.canvasRect(ref)
            #expect(isClose(now.origin, CGPoint(x: was.minX + 100, y: was.minY)) && now.size == was.size)
        }
        #expect(board.rotation(of: board.title) == nil && board.rotation(of: board.button) == nil && board.rotation(of: board.note) == 20)
    }

    @Test func afterAMoveOffWholePointsTheyTurnBackOntoWholePoints() {
        let board = TurnBoard()
        let things = [board.title, board.button, board.note]
        board.select(things)
        let before = things.map(board.canvasRect)
        board.knobTurn(30)
        let delta = CGSize(width: 33.3, height: 12.7)
        board.model.selectionWillMove()
        var origins: [CanvasSelection: CGPoint] = [:]
        for ref in things {
            let box = board.canvasFrame(ref)
            origins[.element(ref)] = CGPoint(x: box.minX + delta.width, y: box.minY + delta.height)
        }
        board.store.position(origins)
        board.model.selectionMoved(by: delta)
        board.knobTurn(-30)
        for (ref, was) in zip(things, before) {
            let frame = board.placed([ref])[0]?.frame ?? .null
            #expect(frame.minX == frame.minX.rounded() && frame.minY == frame.minY.rounded())
            #expect(isClose(board.canvasRect(ref).origin, CGPoint(x: was.minX + delta.width, y: was.minY + delta.height)))
        }
    }

    @Test func undoAfterATurnFormsTheNextTurnFromWhereThingsAre() {
        let board = TurnBoard()
        let things = [board.title, board.button, board.note]
        board.select(things)
        let before = board.placed(things)
        board.knobTurn(40)
        #expect(things.allSatisfy { board.rotation(of: $0) == 40 })
        board.undo.undo()
        #expect(board.placed(things) == before)
        #expect(board.model.beginTurn())
        board.model.turnSelection(by: 0, snaps: true)
        board.model.endTurn()
        #expect(board.placed(things) == before)
        #expect(board.model.selectionTurn == 0)
    }

    @Test func theKnobsDoubleTapReturnsEverythingToWhereTheSelectionFormed() {
        let board = TurnBoard()
        board.turn(board.note, to: 15)
        let things = [board.title, board.button, board.note]
        board.select(things)
        let before = board.placed(things)
        board.knobTurn(30)
        board.knobTurn(20)
        #expect(board.model.selectionTurn == 50)
        #expect(things.map(board.rotation(of:)) == [50, 50, 65])
        let turned = board.placed(things)
        board.model.resetSelectionTurn()
        #expect(board.placed(things) == before)
        #expect(board.model.selectionTurn == 0)
        board.undo.undo()
        #expect(board.placed(things) == turned)
    }

    @Test func voiceOversResetStandsEachUprightWhenNothingIsTurnedTogether() {
        let board = TurnBoard()
        board.turn(board.title, to: 30)
        board.turn(board.note, to: 100)
        let things = [board.title, board.note, board.button]
        board.select(things)
        let centres = things.map(board.centre(of:))
        board.model.resetSelectionRotation()
        #expect(things.allSatisfy { board.rotation(of: $0) == nil })
        #expect(zip(things, centres).allSatisfy { isClose(board.centre(of: $0), $1) })
        board.undo.undo()
        #expect(things.map(board.rotation(of:)) == [30, 100, nil])

        let before = board.placed(things)
        board.knobTurn(20)
        board.model.resetSelectionRotation()
        #expect(board.placed(things) == before)
        board.model.resetSelectionRotation()
        #expect(things.allSatisfy { board.rotation(of: $0) == nil })
    }

    @Test func aSelectionWithAScreenCannotTurn() throws {
        let board = TurnBoard()
        let selection = CanvasSelection.several([.screen(board.screen), .element(board.note)])
        #expect(TurnSession.form(for: selection, in: board.store) == nil)
        board.model.selection = selection
        let before = board.store.tree
        #expect(!board.model.canTurnSelection)
        #expect(board.model.knobViewPoint == nil)
        #expect(!board.model.beginTurn())
        #expect(!board.model.turnSelection(by: 30, snaps: false))
        board.model.endTurn()
        board.model.rotateSelection(by: 15)
        board.model.resetSelectionTurn()
        #expect(board.store.tree == before)
        #expect(!board.store.isHoldingEdit)
        let area = try #require(board.store.canvasFrame(of: selection))
        #expect(board.model.selectionShape == TurnedRect(rect: area, degrees: 0))

        board.select([board.title, board.note])
        #expect(board.model.canTurnSelection)
        #expect(board.model.knobViewPoint != nil)
        #expect(board.model.beginTurn())
        board.model.endTurn()
    }

    @Test func theOutlineTurnsWhenEveryMemberSharesAnAngle() throws {
        let board = TurnBoard()
        let other = board.store.addOnCanvas(element(.stickyNote, 720, 330, 100, 60), scale: 1)
        board.select([board.note, other])
        let pivot = try #require(board.model.selectionShape).centre
        board.knobTurn(30)
        board.model.selection = nil
        board.select([board.note, other])
        let shape = try #require(board.model.selectionShape)
        #expect(shape.degrees == 30)
        #expect(isClose(shape.centre, pivot))
        #expect(board.model.selectionTurn == 0)
        board.store.update(other.node) { $0.rotation = 45 }
        #expect(try #require(board.model.selectionShape).degrees == 0)
    }

    @Test func aMemberLockedAfterATurnStaysWhereItIs() {
        let board = TurnBoard()
        let things = [board.title, board.button, board.note]
        board.select(things)
        board.knobTurn(30)
        board.model.toggleLock(board.button)
        let button = board.placed([board.button])
        board.knobTurn(20)
        #expect(board.placed([board.button]) == button)
        #expect(board.rotation(of: board.title) == 50 && board.rotation(of: board.note) == 50)
        board.model.resetSelectionTurn()
        #expect(board.placed([board.button]) == button)
        #expect(board.rotation(of: board.title) == 30 && board.rotation(of: board.note) == 30)
    }

    @Test func aMemberUnlockedAfterATurnTurnsWithTheRest() {
        let board = TurnBoard()
        board.store.update(board.button.node) { $0.isLocked = true }
        let things = [board.title, board.button, board.note]
        board.select(things)
        board.knobTurn(30)
        #expect(things.map(board.rotation(of:)) == [30, nil, 30])
        board.model.toggleLock(board.button)
        board.knobTurn(20)
        #expect(things.map(board.rotation(of:)) == [50, 20, 50])
    }

    @Test func aMemberDroppedOffItsScreenKeepsTurningWithTheRest() {
        let board = TurnBoard()
        let far = board.store.addOnCanvas(element(.stickyNote, 1200, 600, 140, 130), scale: 1)
        let things = [board.button, far]
        board.select(things)
        let before = things.map(board.canvasRect)
        board.knobTurn(90)
        let delta = CGSize(width: 10, height: 6)
        board.model.selectionWillMove()
        var origins: [CanvasSelection: CGPoint] = [:]
        for ref in things {
            let box = board.canvasFrame(ref)
            origins[.element(ref)] = CGPoint(x: box.minX + delta.width, y: box.minY + delta.height)
        }
        board.store.position(origins)
        board.model.selectionMoved(by: delta)
        board.model.rehostSelection()
        let button = NodeRef(host: .canvas, node: board.button.node)
        #expect(board.model.selection == CanvasSelection([.element(button), .element(far)]))
        #expect(board.model.selectionTurn == 90)
        board.model.resetSelectionTurn()
        for (ref, was) in zip([button, far], before) {
            let now = board.canvasRect(ref)
            #expect(isClose(now.origin, CGPoint(x: was.minX + delta.width, y: was.minY + delta.height)) && now.size == was.size)
            #expect(board.rotation(of: ref) == nil)
        }
    }

    @Test func aTurnGoesOnWhenADragGivesWhatItTurnsToAnotherHost() {
        let board = TurnBoard()
        let far = board.store.addOnCanvas(element(.stickyNote, 1200, 600, 140, 130), scale: 1)
        let things = [board.button, far]
        board.select(things)
        #expect(board.model.beginTurn())
        board.model.turnSelection(by: 90, snaps: false)
        board.model.selectionWillMove()
        var origins: [CanvasSelection: CGPoint] = [:]
        for ref in things {
            let box = board.canvasFrame(ref)
            origins[.element(ref)] = CGPoint(x: box.minX + 10, y: box.minY + 6)
        }
        board.store.position(origins)
        board.model.selectionMoved(by: CGSize(width: 10, height: 6))
        board.model.rehostSelection()
        let button = NodeRef(host: .canvas, node: board.button.node)
        #expect(board.model.selection == CanvasSelection([.element(button), .element(far)]))
        #expect(board.model.isTurning)
        board.model.turnSelection(by: 100, snaps: false)
        #expect(board.rotation(of: button) == 100 && board.rotation(of: far) == 100)
        board.model.endTurn()
    }
}

@MainActor
@Suite("The Rotation field")
struct RotationFieldTests {
    @Test func aWrappingValuePassesRoundThe360() {
        #expect(Scrubber.value(from: 350, steps: 15, in: 0...360, wraps: true) == 5)
        #expect(Scrubber.value(from: 5, steps: -10, in: 0...360, wraps: true) == 355)
        #expect(Scrubber.value(from: 350, steps: 15, in: 0...360) == 360)
    }

    @Test func theRotationRulerTakesTwoPointsADegree() {
        #expect(Scrubber.steps(forDrag: 90, pointsPerStep: 2) == 45)
        #expect(Scrubber.steps(forDrag: 90) == 11)
    }

    @Test func theBarrelTurnsItOneToOne() {
        #expect(Scrubber.steps(forRoll: .degrees(30), degreesPerStep: 1) == 30)
        #expect(Scrubber.steps(forRoll: .degrees(30)) == 3)
    }

    @Test func aTypedAngleWrapsRatherThanStops() {
        #expect(Scrubber.typed(-90, in: 0...360, wraps: true) == 270)
        #expect(Scrubber.typed(450, in: 0...360, wraps: true) == 90)
        #expect(Scrubber.typed(5000, in: 1...4000, wraps: false) == 4000)
    }

    @Test func aScrubStepOnlyTicksOnTheMarks() {
        let scrubber = Scrubber()
        var value: CGFloat = 0
        var ticks: [CGFloat] = []
        scrubber.onStep = { _ in ticks.append(value) }
        scrubber.begin(Scrubber.Target(
            label: "Rotation", unit: "°", frame: .zero, range: 0...360,
            get: { value }, set: { value = $0 },
            pointsPerStep: 2, degreesPerStep: 1, wraps: true, ticksEvery: 15
        ))
        for steps in 1...31 { scrubber.scrub(to: steps) }
        #expect(ticks == [15, 30])
        scrubber.end()
        scrubber.begin(Scrubber.Target(
            label: "Rotation", unit: "°", frame: .zero, range: 0...360,
            get: { 3 }, set: { value = $0 },
            wraps: true
        ))
        scrubber.scrub(to: -5)
        #expect(value == 358)
    }

    @Test func settingTheAngleOfSeveralSetsEachOnItsOwn() {
        let board = TurnBoard()
        board.store.update(board.note.node) { $0.rotation = 10 }
        board.select([board.title, board.note])
        let before = [board.title, board.note].map(board.canvasRect)
        board.model.setAngle(of: [board.title, board.note], to: 30)
        #expect(board.rotation(of: board.title) == 30 && board.rotation(of: board.note) == 30)
        #expect([board.title, board.note].map(board.canvasRect) == before)
    }

    @Test func theFieldShowsZeroTo359() {
        #expect(Rotation.shown(359.6) == 0)
        #expect(Rotation.shown(359.4) == 359)
        #expect(Rotation.shown(0.4) == 0)
        #expect(Rotation.shown(0.6) == 1)
        #expect(Scrubber.value(from: Rotation.shown(359.6), steps: -1, in: 0...360, wraps: true) == 359)
    }

    @Test func anAngleThatIsNotANumberIsUpright() {
        #expect(Rotation.normalized(.nan) == 0)
        #expect(Rotation.normalized(.infinity) == 0)
        #expect(Rotation.normalized(-.infinity) == 0)
        #expect(Rotation.kept(.nan) == nil)
        #expect(Rotation.normalized(-90) == 270)
    }
}

private func finger(at degrees: Double, _ length: Double) -> CGPoint {
    let radians = degrees * .pi / 180
    return CGPoint(x: length * cos(radians), y: length * sin(radians))
}

private extension TurnBoard {
    func drag(_ drags: CanvasDrags, _ ref: NodeRef, by dx: CGFloat, from start: CGPoint, owner: CanvasDrags.Owner) {
        guard store.placed(ref) != nil else { return }
        drags.moveNode(ref, by: CGSize(width: dx, height: 0), startingAt: start, owner: owner, model: model) { placed in
            drags.moveRule(for: placed, model: model)
        }
    }

    func frame(of ref: NodeRef) -> CGRect? {
        store.placed(ref)?.frame
    }
}

@MainActor
@Suite("The two-finger twist")
struct TwistTests {
    @Test func twoFingersThatTurnFirstAreATwist() {
        let start = (CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0))
        let now = (CGPoint(x: 0, y: 0), CGPoint(x: 98.48, y: 17.36))
        #expect(TwistClassifier.decide(from: start, to: now) == .twist)
        #expect(abs(TwistClassifier.turn(from: start, to: now) - 10) <= 0.1)
    }

    @Test func twoFingersThatSpreadFirstAreAPinch() {
        let start = (CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0))
        #expect(TwistClassifier.decide(from: start, to: (CGPoint(x: 0, y: 0), CGPoint(x: 112, y: 0))) == .pinch)
        #expect(TwistClassifier.decide(from: start, to: (CGPoint(x: 0, y: 0), CGPoint(x: 88, y: 0))) == .pinch)
    }

    @Test func aLittleJitterIsUndecided() {
        let start = (CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0))
        #expect(TwistClassifier.decide(from: start, to: (CGPoint(x: 1, y: 0), CGPoint(x: 101, y: 3))) == .undecided)
    }

    @Test func aTurnPastTheWrapIsMeasuredTheShortWay() {
        let start = (CGPoint(x: 0, y: 0), finger(at: 175, 100))
        let now = (CGPoint(x: 0, y: 0), finger(at: -175, 100))
        #expect(abs(abs(TwistClassifier.turn(from: start, to: now)) - 10) <= 0.1)
        #expect(TwistClassifier.decide(from: start, to: now) == .twist)
    }

    @Test func whenBothCrossAtOnceTheOneFurtherPastItsMarkWins() {
        let start = (CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0))
        #expect(TwistClassifier.decide(from: start, to: (CGPoint(x: 0, y: 0), finger(at: 16, 110))) == .twist)
        #expect(TwistClassifier.decide(from: start, to: (CGPoint(x: 0, y: 0), finger(at: 10, 116))) == .pinch)
    }

    @Test func twoFingersThatMoveTogetherFirstAreAPan() {
        let start = (CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0))
        #expect(TwistClassifier.decide(from: start, to: (CGPoint(x: 15, y: 0), CGPoint(x: 115, y: 0))) == .pan)
        let drifted = finger(at: 6, 100)
        #expect(TwistClassifier.decide(from: start, to: (CGPoint(x: 20, y: 0), CGPoint(x: 20 + drifted.x, y: drifted.y))) == .pan)
        #expect(TwistClassifier.decide(from: start, to: (CGPoint(x: 0, y: 0), finger(at: 10, 100))) == .twist)
    }

    @Test func aMoveAndATurnTogetherGoToTheOneFurtherPastItsMark() {
        func fingers(about centre: CGPoint, at degrees: Double) -> (CGPoint, CGPoint) {
            let half = finger(at: degrees, 50)
            return (CGPoint(x: centre.x - half.x, y: centre.y - half.y), CGPoint(x: centre.x + half.x, y: centre.y + half.y))
        }
        let start = fingers(about: CGPoint(x: 50, y: 0), at: 0)
        #expect(TwistClassifier.decide(from: start, to: fingers(about: CGPoint(x: 68, y: 0), at: 10)) == .pan)
        #expect(TwistClassifier.decide(from: start, to: fingers(about: CGPoint(x: 63, y: 0), at: 10)) == .twist)
    }

    @Test func aFingerIsOnTheSelectionWithinEightPointsOfItsTurnedShape() {
        let board = TurnBoard()
        board.model.viewport = Viewport(offset: CGPoint(x: 40, y: 20), scale: 2)
        let middle = CGPoint(x: 1100, y: 310)
        #expect(!board.model.isOnSelection(middle), "nothing is selected")
        board.model.selection = .element(board.note)
        #expect(board.model.isOnSelection(middle))
        #expect(board.model.isOnSelection(CGPoint(x: 953, y: 310)), "7 points left of it")
        #expect(!board.model.isOnSelection(CGPoint(x: 950, y: 310)), "10 points left of it")
        #expect(board.model.isOnSelection(CGPoint(x: 1100, y: 447)), "7 points below it")
        #expect(!board.model.isOnSelection(CGPoint(x: 1100, y: 450)), "10 points below it")
        board.turn(board.note, to: 45)
        #expect(!board.model.isOnSelection(CGPoint(x: 962, y: 182)))
        #expect(board.model.isOnSelection(CGPoint(x: 1093, y: 128)))
        #expect(board.model.isOnSelection(middle))
        board.model.chromeFrames["selection actions"] = CGRect(x: 1050, y: 280, width: 100, height: 60)
        #expect(!board.model.isOnSelection(middle))
    }

    @Test func aTwistAfterTheFingerBeganDraggingIsOneUndoStep() throws {
        let board = TurnBoard()
        board.store.updateCanvas { $0.snapsToGuides = false }
        let button = board.store.addOnCanvas(element(.button, 130, 200, 120, 40), scale: 1)
        board.undo.removeAllActions()
        let drags = CanvasDrags()
        board.model.drags = drags
        board.model.selection = .element(button)
        let frame = try #require(board.store.placed(button)).frame
        let owner = CanvasDrags.Owner()
        let finger = CGPoint(x: 300, y: 420)

        board.drag(drags, button, by: 3, from: finger, owner: owner)
        #expect(board.frame(of: button) == frame.offsetBy(dx: 3, dy: 0))
        #expect(board.model.beginTwist())
        #expect(!drags.isDragging)
        #expect(board.store.isEditing(by: .turn) && !board.store.isEditing(by: .hand))
        #expect(board.model.isAdjusting, "the twist is still adjusting the selection")
        let onScreen = NodeRef(host: .screen(board.screen), node: button.node)
        #expect(board.model.selection == .element(onScreen), "it lands on the screen it lies over as its drag is cut short")
        let landed = try #require(board.frame(of: onScreen))
        let middle = board.canvasFrame(onScreen)
        #expect(isClose(CGPoint(x: middle.midX, y: middle.midY), CGPoint(x: frame.midX + 3, y: frame.midY)))

        board.model.twist(by: 20)
        board.model.endTwist()
        drags.moveNode(button, by: CGSize(width: 15, height: 0), startingAt: finger, owner: owner, model: board.model) { placed in
            drags.moveRule(for: placed, model: board.model)
        }
        drags.dropElement(button, findsNewHome: true, owner: owner, model: board.model)
        #expect(board.frame(of: onScreen) == landed, "neither moved nor landed again")
        #expect(board.model.selection == .element(onScreen))
        #expect(!drags.isDragging && !board.store.isEditing && !board.model.isTurning && !board.model.isAdjusting)
        #expect(board.rotation(of: onScreen) == 20)
        board.undo.undo()
        #expect(board.rotation(of: button) == nil)
        #expect(board.frame(of: button) == frame)
        #expect(!board.undo.canUndo, "the move, its landing and the turn were one step")
    }

    @Test(arguments: [true, false])
    func theDragAfterATwistMoves(swiftUICancelled: Bool) throws {
        let board = TurnBoard()
        board.store.updateCanvas { $0.snapsToGuides = false }
        let drags = CanvasDrags()
        board.model.drags = drags
        board.model.selection = .element(board.note)
        let owner = CanvasDrags.Owner()
        board.drag(drags, board.note, by: 4, from: CGPoint(x: 560, y: 160), owner: owner)
        board.model.beginTwist()
        board.model.twist(by: 90)
        if swiftUICancelled {
            drags.cancel(owner, model: board.model)
        } else {
            board.drag(drags, board.note, by: 9, from: CGPoint(x: 560, y: 160), owner: owner)
            drags.dropElement(board.note, findsNewHome: true, owner: owner, model: board.model)
        }
        board.model.endTwist()
        let frame = try #require(board.frame(of: board.note))

        board.drag(drags, board.note, by: 10, from: CGPoint(x: 700, y: 300), owner: owner)
        #expect(drags.isDragging)
        #expect(board.frame(of: board.note) == frame.offsetBy(dx: 10, dy: 0))
        drags.dropElement(board.note, findsNewHome: true, owner: owner, model: board.model)
        #expect(!drags.isDragging && !board.store.isEditing && !board.model.isAdjusting)
        #expect(board.rotation(of: board.note) == 90)
    }

    @Test func aDragTheTwistingFingersBeginIsLeftAloneUntilTheyLift() throws {
        let board = TurnBoard()
        board.store.updateCanvas { $0.snapsToGuides = false }
        board.undo.removeAllActions()
        let drags = CanvasDrags()
        board.model.drags = drags
        board.model.selection = .element(board.note)
        let frame = try #require(board.frame(of: board.note))
        let owner = CanvasDrags.Owner()
        let finger = CGPoint(x: 560, y: 160)

        #expect(board.model.beginTwist())
        board.drag(drags, board.note, by: 6, from: finger, owner: owner)
        #expect(!drags.isDragging)
        board.model.twist(by: 90)
        board.model.endTwist()
        board.drag(drags, board.note, by: 25, from: finger, owner: owner)
        #expect(!drags.isDragging && !board.store.isEditing)
        #expect(board.frame(of: board.note) == frame)
        drags.dropElement(board.note, findsNewHome: true, owner: owner, model: board.model)
        #expect(!board.store.isEditing && !board.model.isAdjusting)

        board.drag(drags, board.note, by: 10, from: CGPoint(x: 700, y: 300), owner: owner)
        #expect(board.frame(of: board.note) == frame.offsetBy(dx: 10, dy: 0))
        drags.dropElement(board.note, findsNewHome: true, owner: owner, model: board.model)
        board.undo.undo()
        #expect(board.frame(of: board.note) == frame)
        #expect(board.rotation(of: board.note) == 90)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
        #expect(!board.undo.canUndo)
    }

    @Test func aTwistLeavesATurnItDidNotBeginAlone() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        board.model.beginTurn()
        board.model.turnSelection(by: 10, snaps: false)
        #expect(!board.model.beginTwist())
        board.model.twist(by: 40)
        #expect(board.rotation(of: board.note) == 10)
        board.model.endTwist()
        #expect(board.model.isTurning, "the knob's turn goes on")
        board.model.endTurn()
        #expect(!board.store.isEditing)
    }

    @Test func changingTheToolEndsATurnLeftLive() {
        let board = TurnBoard()
        board.model.tool = .select
        board.undo.removeAllActions()
        board.model.selection = .element(board.note)
        #expect(board.model.beginTwist())
        board.model.twist(by: 20)
        board.model.tool = .draw
        #expect(!board.model.isTurning && !board.model.isTwisting && !board.model.isAdjusting)
        #expect(!board.store.isEditing)
        #expect(board.rotation(of: board.note) == 20)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
    }

    @Test func undoDuringATwistLeavesNothingOpen() {
        let board = TurnBoard()
        board.model.selection = .element(board.note)
        #expect(board.model.beginTwist())
        board.model.twist(by: 20)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
        board.model.twist(by: 30)
        #expect(board.rotation(of: board.note) == 30)
        board.model.endTwist()
        #expect(!board.store.isEditing && !board.model.isTurning && !board.model.isAdjusting)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)

        #expect(board.model.beginTwist())
        board.model.twist(by: 15)
        board.model.endTwist()
        #expect(!board.store.isEditing)
        #expect(board.rotation(of: board.note) == 15)
        board.undo.undo()
        #expect(board.rotation(of: board.note) == nil)
    }

    @Test func undoDuringATwistOfSeveralThingsLeavesNoJump() {
        let board = TurnBoard()
        let things = [board.title, board.button, board.note]
        board.select(things)
        let before = board.placed(things)
        #expect(board.model.beginTwist())
        board.model.twist(by: 20)
        #expect(things.allSatisfy { board.rotation(of: $0) == 20 })
        board.undo.undo()
        #expect(board.placed(things) == before)
        board.model.twist(by: 30)
        #expect(board.placed(things) == before)
        board.model.endTwist()
        #expect(!board.store.isEditing && !board.model.isTurning && !board.model.isTwisting && !board.model.isAdjusting)

        #expect(board.model.beginTwist())
        board.model.twist(by: 15)
        board.model.endTwist()
        #expect(!board.store.isEditing)
        #expect(things.allSatisfy { board.rotation(of: $0) == 15 })
        #expect(board.model.selectionTurn == 15)
        board.undo.undo()
        #expect(board.placed(things) == before)
    }

    private func twoFingersDown() -> (TwistGestureRecognizer, UIView, FakeTouch, FakeTouch) {
        let twist = TwistGestureRecognizer()
        twist.isOnSelection = { _, _ in true }
        twist.canTurn = { true }
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        view.addGestureRecognizer(twist)
        let first = FakeTouch(at: CGPoint(x: 0, y: 0), time: 0)
        let second = FakeTouch(at: CGPoint(x: 100, y: 0), time: 0.1)
        twist.touchesBegan([first], with: FakeEvent(time: 0))
        twist.touchesBegan([second], with: FakeEvent(time: 0.1))
        return (twist, view, first, second)
    }

    @Test func theRecogniserBeginsChangesAndEndsWithItsFingers() {
        let (twist, view, first, second) = twoFingersDown()
        second.point = finger(at: 5, 100)
        twist.touchesMoved([second], with: FakeEvent(time: 0.15))
        #expect(twist.state == .possible, "5° is not yet a twist")
        second.point = finger(at: 10, 100)
        twist.touchesMoved([second], with: FakeEvent(time: 0.2))
        #expect(twist.state == .began)
        #expect(abs(twist.turn - 10) < 0.01)
        second.point = finger(at: 30, 100)
        twist.touchesMoved([second], with: FakeEvent(time: 0.3))
        #expect(twist.state == .changed)
        #expect(abs(twist.turn - 30) < 0.01)
        twist.touchesEnded([second], with: FakeEvent(time: 0.4))
        #expect(twist.state == .ended)
        withExtendedLifetime((view, first)) {}
    }

    @Test func aTwistThatCanNoLongerTurnFailsRatherThanBegins() {
        let (twist, view, first, second) = twoFingersDown()
        twist.canTurn = { false }
        second.point = finger(at: 12, 100)
        twist.touchesMoved([second], with: FakeEvent(time: 0.2))
        #expect(twist.state == .failed || twist.state == .possible)
        second.point = finger(at: 30, 100)
        twist.touchesMoved([second], with: FakeEvent(time: 0.3))
        #expect(twist.state == .failed || twist.state == .possible)
        withExtendedLifetime((view, first)) {}
    }

    @Test func aThirdFingerEndsATwist() {
        let (twist, view, first, second) = twoFingersDown()
        second.point = finger(at: 12, 100)
        twist.touchesMoved([second], with: FakeEvent(time: 0.2))
        #expect(twist.state == .began)
        let third = FakeTouch(at: CGPoint(x: 50, y: 50), time: 0.3)
        twist.touchesBegan([third], with: FakeEvent(time: 0.3))
        #expect(twist.state == .cancelled || twist.state == .failed)
        withExtendedLifetime((view, first)) {}
    }

    @Test(arguments: [
        "none", "first off the selection", "nothing turnable", "second too late", "second off the selection",
        "first drifted", "first alone too long", "pinched first", "third finger first",
    ])
    func theTrackerTwistsOnlyForTwoFingersThatTurnFirst(fault: String) {
        var tracker = TwistTracker()
        var first = fault == "first off the selection" ? CGPoint(x: 300, y: 300) : .zero
        tracker.landed(at: first, time: 0, first: first, isOnSelection: fault != "first off the selection", canTurn: fault != "nothing turnable")
        switch fault {
        case "first drifted":
            first = CGPoint(x: 9, y: 0)
            tracker.moved(first: first, second: nil, time: 0.03)
            #expect(tracker.verdict == .undecided, "9 points is still resting")
            first = CGPoint(x: 11, y: 0)
            tracker.moved(first: first, second: nil, time: 0.06)
        case "first alone too long":
            first = CGPoint(x: 1, y: 0)
            tracker.moved(first: first, second: nil, time: 0.3)
        default:
            break
        }
        var second = CGPoint(x: 100, y: 0)
        tracker.landed(
            at: second, time: fault == "second too late" ? 0.3 : 0.1, first: first,
            isOnSelection: fault != "second off the selection", canTurn: true
        )
        switch fault {
        case "pinched first":
            second = CGPoint(x: 112, y: 0)
            tracker.moved(first: first, second: second, time: 0.2)
        case "third finger first":
            tracker.landed(at: CGPoint(x: 50, y: 50), time: 0.15, first: first, isOnSelection: true, canTurn: true)
        default:
            break
        }
        let verdictBeforeTheTurn = tracker.verdict
        tracker.moved(first: first, second: finger(at: 12, 100), time: 0.35)
        if fault == "none" {
            #expect(verdictBeforeTheTurn == .undecided)
            #expect(tracker.verdict == .twist)
        } else {
            #expect(verdictBeforeTheTurn == .notATwist)
            #expect(tracker.verdict == .notATwist)
        }
    }

    @Test func theTrackersTurnCatchesUpAndGoesOnPastAHalfTurn() {
        var tracker = TwistTracker()
        tracker.landed(at: .zero, time: 0, first: .zero, isOnSelection: true, canTurn: true)
        tracker.landed(at: CGPoint(x: 100, y: 0), time: 0.1, first: .zero, isOnSelection: true, canTurn: true)
        tracker.moved(first: .zero, second: finger(at: 5, 100), time: 0.15)
        #expect(tracker.verdict == .undecided)
        tracker.moved(first: .zero, second: finger(at: 10, 100), time: 0.2)
        #expect(tracker.verdict == .twist)
        #expect(abs(tracker.turn - 10) < 0.01)
        for degrees in [60.0, 120, 170, 210] {
            tracker.moved(first: .zero, second: finger(at: degrees, 100), time: 0.3)
        }
        #expect(tracker.verdict == .twist)
        #expect(abs(tracker.turn - 210) < 0.01)
        tracker.moved(first: .zero, second: finger(at: 210, 150), time: 0.4)
        #expect(tracker.verdict == .twist)
    }

    private func trackerWithTwoFingersDown(apart: Double = 100) -> TwistTracker {
        var tracker = TwistTracker()
        tracker.landed(at: .zero, time: 0, first: .zero, isOnSelection: true, canTurn: true)
        tracker.landed(at: CGPoint(x: apart, y: 0), time: 0.1, first: .zero, isOnSelection: true, canTurn: true)
        return tracker
    }

    @Test func twoFingersThatMoveTogetherArentATwist() {
        var tracker = trackerWithTwoFingersDown()
        tracker.moved(first: CGPoint(x: 15, y: 0), second: CGPoint(x: 115, y: 0), time: 0.2)
        #expect(tracker.verdict == .notATwist)
    }

    @Test func aTwistAboutOneFingerIsStillATwist() {
        var tracker = trackerWithTwoFingersDown()
        tracker.moved(first: .zero, second: finger(at: 10, 100), time: 0.2)
        #expect(tracker.verdict == .twist)
    }

    @Test func fingersThatMoveTogetherAndDriftArentATwist() {
        var tracker = trackerWithTwoFingersDown()
        let drifted = finger(at: 6, 100)
        tracker.moved(first: CGPoint(x: 20, y: 0), second: CGPoint(x: 20 + drifted.x, y: drifted.y), time: 0.2)
        #expect(tracker.verdict == .notATwist)
        let further = finger(at: 10, 100)
        tracker.moved(first: CGPoint(x: 25, y: 0), second: CGPoint(x: 25 + further.x, y: further.y), time: 0.25)
        #expect(tracker.verdict == .notATwist)
    }

    @Test(arguments: [200.0, 300.0])
    func aTwistAboutOneFingerFarFromTheOtherIsStillATwist(apart: Double) {
        var tracker = trackerWithTwoFingersDown(apart: apart)
        tracker.moved(first: .zero, second: finger(at: 10, apart), time: 0.2)
        #expect(tracker.verdict == .twist)
    }

    @Test func fingersFarApartThatMoveTogetherArentATwist() {
        var tracker = trackerWithTwoFingersDown(apart: 300)
        tracker.moved(first: CGPoint(x: 40, y: 0), second: CGPoint(x: 340, y: 0), time: 0.2)
        #expect(tracker.verdict == .notATwist)
    }
}

private final class FakeTouch: UITouch {
    var point: CGPoint
    private let time: TimeInterval

    init(at point: CGPoint, time: TimeInterval) {
        self.point = point
        self.time = time
        super.init()
    }

    override func location(in view: UIView?) -> CGPoint { point }
    override var timestamp: TimeInterval { time }
}

private final class FakeEvent: UIEvent {
    private let time: TimeInterval

    init(time: TimeInterval) {
        self.time = time
        super.init()
    }

    override var timestamp: TimeInterval { time }
}

@MainActor
@Suite("The twist on the ink canvas")
struct TwistOnTheInkCanvasTests {
    @Test func theTwistAsksTheModelInTheCanvasViewsPoints() throws {
        let board = TurnBoard()
        let coordinator = InkCanvas.Coordinator(model: board.model)
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 1210, height: 934))
        let container = UIView(frame: CGRect(x: 0, y: 100, width: 1210, height: 834))
        window.addSubview(container)
        container.addSubview(coordinator.documentCanvas)
        window.addGestureRecognizer(coordinator.twist)
        #expect(coordinator.canvases.allSatisfy { $0.pinchGestureRecognizer != nil })

        #expect(!coordinator.twist.canTurn())
        board.model.selection = .element(board.note)
        #expect(coordinator.twist.canTurn())
        #expect(coordinator.twist.isOnSelection(CGPoint(x: 570, y: 265), nil))
        #expect(!coordinator.twist.isOnSelection(CGPoint(x: 570, y: 165), nil), "that is 35 points above it")
        board.model.beginTurn()
        #expect(!coordinator.twist.canTurn(), "not while the knob turns it")
        board.model.endTurn()
    }

    @Test func fingersOnASheetOverTheSelectionArentOnIt() async throws {
        let board = TurnBoard()
        let coordinator = InkCanvas.Coordinator(model: board.model)
        let window = try await testWindow(frame: CGRect(x: 0, y: 0, width: 1210, height: 834))
        let canvasRoot = UIView(frame: window.bounds)
        let container = UIView(frame: canvasRoot.bounds)
        canvasRoot.addSubview(container)
        container.addSubview(coordinator.documentCanvas)
        window.addSubview(canvasRoot)
        let sheet = UIView(frame: window.bounds)
        window.addSubview(sheet)
        window.addGestureRecognizer(coordinator.twist)
        board.model.selection = .element(board.note)
        let onTheNote = CGPoint(x: 570, y: 165)
        #expect(coordinator.twist.isOnSelection(onTheNote, container))
        #expect(!coordinator.twist.isOnSelection(onTheNote, sheet))
    }
}
