import CoreGraphics
import Foundation
@testable import Layer
import Testing

@Suite("Changes under way at once", .serialized)
@MainActor
struct ConcurrentEditTests {
    @MainActor private struct Board {
        let model: AppModel
        let undo: UndoManager
        let screen: TreeScreen.ID
        let title: NodeRef
        let button: NodeRef
        var store: DesignStore { model.store }

        func frame(of ref: NodeRef) -> CGRect? { store.placed(ref)?.frame }
        func rotation(of ref: NodeRef) -> Double? { store.placed(ref).flatMap { Rotation.kept($0.degrees) } }
    }

    private func board(groupsByEvent: Bool = false) -> (Board, AsyncThrowingStream<ScreenGenerator.Update, any Error>.Continuation) {
        let undo = UndoManager()
        undo.groupsByEvent = groupsByEvent
        let model = AppModel(document: LayerDocument())
        model.store.undoManager = undo
        model.adjustmentPause = .seconds(60)
        model.suggestsTitle = false
        let screen = model.store.addEmptyScreen(.iPhone, at: Placement(origin: .zero, scale: 1))
        let refs = model.store.add([
            LayerNode.leaf(.title, frame: CGRect(x: 20, y: 80, width: 353, height: 40), text: "Welcome", tint: Theme.accent),
            LayerNode.leaf(.button, frame: CGRect(x: 20, y: 700, width: 353, height: 50), text: "Go", tint: Theme.accent),
        ], onScreen: screen)
        undo.removeAllActions()
        let (stream, feed) = AsyncThrowingStream<ScreenGenerator.Update, any Error>.makeStream()
        model.screenStream = { _ in stream }
        return (Board(model: model, undo: undo, screen: screen, title: refs[0], button: refs[1]), feed)
    }

    private static func written(_ text: String) -> ScreenGenerator.Update {
        .screen(Outline.parse(text, isComplete: true))
    }

    @Test(arguments: [true, false])
    func aDragAndATurnAtOnceAreAStepEachEndedInEitherOrder(dragEndsFirst: Bool) throws {
        let (board, _) = board()
        let start = board.store.tree
        let buttonFrame = try #require(board.frame(of: board.button))
        board.model.selection = .element(board.title)

        board.store.beginEdit()
        board.store.update(board.button.node) { $0.frame.origin.y -= 1 }
        #expect(board.model.beginTurn())
        board.model.turnSelection(by: 10, snaps: false)
        board.store.update(board.button.node) { $0.frame.origin.y -= 1 }
        if dragEndsFirst {
            board.store.endEdit()
            for degrees in 11...70 { board.model.turnSelection(by: Double(degrees), snaps: false) }
            board.model.endTurn()
        } else {
            board.model.endTurn()
            for _ in 0..<60 { board.store.update(board.button.node) { $0.frame.origin.y -= 1 } }
            board.store.endEdit()
        }
        #expect(!board.store.isEditing)

        board.undo.undo()
        let turned = board.rotation(of: board.title) != nil
        let moved = board.frame(of: board.button) != buttonFrame
        #expect(turned != moved)
        board.undo.undo()
        #expect(board.store.tree == start)
        #expect(!board.undo.canUndo)
    }

    @Test func aTurnEndedByASelectionChangeEndsOnlyItsOwnStep() throws {
        let (board, _) = board()
        let start = board.store.tree
        let drag = board.store.beginEdit()
        board.store.act(for: drag) { board.store.update(board.button.node) { $0.frame.origin.x = 30 } }
        board.model.selection = .element(board.title)
        #expect(board.model.beginTurn())
        board.model.turnSelection(by: 10, snaps: false)
        board.model.selection = .element(board.button)
        #expect(!board.model.isTurning)
        #expect(board.store.isEditing(by: .hand))
        let mark = board.store.historyMark
        for x in 31...60 { board.store.act(for: drag) { board.store.update(board.button.node) { $0.frame.origin.x = CGFloat(x) } } }
        #expect(board.store.historyMark == mark, "the drag's frames are still the drag's one step")
        board.store.endEdit(drag)
        board.undo.undo()
        #expect(board.rotation(of: board.title) == nil)
        #expect(board.frame(of: board.button)?.minX == 60)
        board.undo.undo()
        #expect(board.store.tree == start)
        #expect(!board.undo.canUndo)
    }

    @Test(arguments: ["template", "Siri"])
    func aOneShotEditDuringADragLeavesTheDragOneStep(oneShot: String) throws {
        let (board, _) = board()
        let start = board.store.tree
        board.store.beginEdit()
        board.store.update(board.button.node) { $0.frame.origin.y -= 1 }
        if oneShot == "template" {
            board.model.addTemplate("Sign In")
            #expect(board.store.tree.screens.count == 2)
        } else {
            DesignActions.edit(board.model, undoManager: nil, actionName: "Rename") {
                board.store.updateTreeScreen(board.screen) { $0.name = "Renamed" }
            }
        }
        for _ in 0..<60 { board.store.update(board.button.node) { $0.frame.origin.y -= 1 } }
        #expect(board.store.isEditing, "the drag's step is still open")
        board.store.endEdit()

        board.undo.undo()
        #expect(board.store.tree.screens.count == 1)
        #expect(board.store.treeScreen(board.screen)?.name == start.screens.first?.name)
        let draggedTo: CGFloat = 700 - 61
        #expect(board.frame(of: board.button)?.minY == draggedTo)
        board.undo.undo()
        #expect(board.store.tree == start)
        #expect(!board.undo.canUndo)
    }

    @Test func aLongDragDuringAGenerationIsOneDragStepAndOneGenerationStep() async throws {
        let (board, feed) = board()
        let start = board.store.tree
        board.model.generateScreen(from: "a settings screen")
        let generated = try #require(board.model.generation?.screenID)
        feed.yield(Self.written("title: Settings\n"))
        #expect(await eventually { board.store.screenLeaves(generated).count == 1 })

        board.store.beginEdit()
        for frame in 0..<100 { board.store.update(board.button.node) { $0.frame.origin.x = 20 + CGFloat(frame) } }
        feed.yield(Self.written("title: Settings\nbutton: Save\n"))
        #expect(await eventually { board.store.screenLeaves(generated).count == 2 })
        for frame in 100..<150 { board.store.update(board.button.node) { $0.frame.origin.x = 20 + CGFloat(frame) } }
        feed.yield(Self.written("title: Settings\nbutton: Save\ntext: Notifications\n"))
        feed.finish()
        await board.model.waitForGeneration()
        #expect(board.store.screenLeaves(generated).count == 3)
        #expect(board.store.isEditing(by: .hand))
        for frame in 150..<200 { board.store.update(board.button.node) { $0.frame.origin.x = 20 + CGFloat(frame) } }
        board.store.endEdit()

        board.undo.undo()
        #expect(board.frame(of: board.button)?.minX == 20)
        #expect(board.store.screenLeaves(generated).count == 3)
        board.undo.undo()
        #expect(board.store.tree == start)
        #expect(!board.undo.canUndo)
    }

    @Test func undoingOneEditLeavesWhatAnotherDidMeanwhile() throws {
        let (board, _) = board()
        let store = board.store
        let start = store.tree
        let extra = { (text: String) in LayerNode.leaf(.body, frame: CGRect(x: 20, y: 300, width: 200, height: 40), text: text, tint: Theme.accent) }
        let a = store.beginEdit(by: .app)
        let b = store.beginEdit(by: .app)
        store.act(for: a) { store.update(board.title.node) { $0.content.text = "A" } }
        store.act(for: b) {
            store.update(board.title.node) { $0.frame.origin.x += 5 }
            store.delete(board.button)
            _ = store.add([extra("From B")], onScreen: board.screen)
        }
        store.act(for: a) {
            store.update(board.title.node) { $0.content.text = "AA" }
            _ = store.add([extra("From A")], onScreen: board.screen)
        }
        store.endEdit(b)
        store.endEdit(a)
        let end = store.tree

        board.undo.undo()
        _ = try #require(store.treeScreen(board.screen))
        #expect(store.screenLeaves(board.screen).map(\.content.text) == ["AA", "Go", "From A"])
        #expect(board.frame(of: board.title)?.minX == 20)
        board.undo.undo()
        #expect(store.tree == start)
        board.undo.redo()
        board.undo.redo()
        #expect(store.tree == end)
    }

    @Test func undoingAGenerationLeavesNothingOnNoScreen() async throws {
        let (board, feed) = board()
        board.model.generateScreen(from: "a settings screen")
        let generated = try #require(board.model.generation?.screenID)
        feed.yield(Self.written("title: Settings\n"))
        #expect(await eventually { board.store.screenLeaves(generated).count == 1 })
        let dropped = try #require(board.store.move(board.button, toScreen: generated, origin: CGPoint(x: 20, y: 400)))
        let onScreen = try #require(board.store.placed(dropped))
        for n in 1..<DesignStore.undoLevels { board.store.update(board.title.node) { $0.content.text = "Hand \(n)" } }
        feed.finish()
        await board.model.waitForGeneration()

        board.undo.undo()
        #expect(board.store.treeScreen(generated) == nil)
        let floating = try #require(board.store.placed(NodeRef(host: .canvas, node: dropped.node)))
        #expect(floating.placement.canvasRect(for: floating.frame) == onScreen.placement.canvasRect(for: onScreen.frame))
        board.undo.redo()
        #expect(board.store.placed(dropped) != nil)
    }

    @Test func aChangeMadeWhileAnotherIsReportedIsInItsOwnStepOnly() throws {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let store = DesignStore()
        store.undoManager = undo
        let screen = try #require(store.addScreen(.iPhone, at: Placement(origin: .zero, scale: 1)))
        let refs = store.add([
            LayerNode.leaf(.title, frame: CGRect(x: 20, y: 80, width: 353, height: 40), text: "Welcome", tint: Theme.accent),
            LayerNode.leaf(.button, frame: CGRect(x: 20, y: 700, width: 353, height: 50), text: "Go", tint: Theme.accent),
        ], onScreen: screen.id)
        undo.removeAllActions()
        let start = store.tree
        let erasing = store.beginEdit()
        let writing = store.beginEdit(by: .app)
        store.act(for: erasing) { store.update(refs[0].node) { $0.content.text = "1" } }
        var follows = true
        store.onChange = { _ in
            guard follows else { return }
            follows = false
            store.act(for: erasing) { store.update(refs[0].node) { $0.content.text = "2" } }
        }
        store.act(for: writing) { store.update(refs[1].node) { $0.frame.origin.y = 600 } }
        store.onChange = nil
        store.endEdit(writing)
        store.endEdit(erasing)

        undo.undo()
        #expect(store.node(refs[0].node)?.content.text == "2")
        #expect(store.placed(refs[1])?.frame.minY == 700)
        undo.undo()
        #expect(store.tree == start)
    }

    @Test func aGenerationFinishingKeepsRedo() async throws {
        let (board, feed) = board()
        board.model.generateScreen(from: "a settings screen")
        feed.yield(Self.written("title: Settings\n"))
        #expect(await eventually { board.model.generation?.elementCount == 1 })
        board.store.update(board.title.node) { $0.content.text = "Hello" }
        board.store.update(board.button.node) { $0.content.text = "Next" }
        board.undo.undo()
        #expect(board.undo.canRedo)
        feed.finish()
        await board.model.waitForGeneration()
        #expect(board.undo.canRedo)
        board.undo.redo()
        #expect(board.store.node(board.button.node)?.content.text == "Next")
    }

    @Test func editsTakingTurnsFrameByFrameKeepFewRuns() throws {
        let (board, _) = board()
        let start = board.store.tree
        board.model.selection = .element(board.title)
        let drag = board.store.beginEdit()
        #expect(board.model.beginTurn())
        for frame in 1...200 {
            board.store.act(for: drag) { board.store.update(board.button.node) { $0.frame.origin.x = 20 + CGFloat(frame) } }
            board.model.turnSelection(by: Double(frame) / 10, snaps: false)
        }
        #expect(board.store.recordedRuns(of: drag) <= 2)
        board.store.endEdit(drag)
        board.model.endTurn()
        board.undo.undo()
        board.undo.undo()
        #expect(board.store.tree == start)
    }

    @Test func aGenerationStartedInsideAOneOffStepIsAStepOfItsOwn() async throws {
        let (board, feed) = board()
        board.store.asOwnStep { board.model.generateScreen(from: "a settings screen") }
        let generated = try #require(board.model.generation?.screenID)
        feed.yield(Self.written("title: Settings\n"))
        feed.yield(Self.written("title: Settings\nbutton: Save\n"))
        feed.finish()
        await board.model.waitForGeneration()
        #expect(board.store.screenLeaves(generated).count == 2)
        board.undo.undo()
        #expect(board.store.treeScreen(generated) == nil)
        #expect(!board.undo.canUndo)
    }

    @Test func aTurnThatCannotTakeOverADragEndsIt() {
        let (board, _) = board()
        let drag = board.store.beginEdit()
        let other = board.store.beginEdit(by: .app)
        let turn = board.store.act(for: other) { board.store.beginEdit(by: .turn, takingOver: drag) }
        board.store.endEdit(turn)
        board.store.endEdit(other)
        #expect(!board.store.isEditing)
    }

    @Test func aChangeByHandBetweenLinesLeavesTheScreenOneStep() async throws {
        let (board, feed) = board()
        board.model.generateScreen(from: "a settings screen")
        let generated = try #require(board.model.generation?.screenID)
        feed.yield(Self.written("title: Settings\n"))
        #expect(await eventually { board.store.screenLeaves(generated).count == 1 })
        board.store.beginEdit()
        board.store.setTitle("Mine")
        board.store.endEdit()
        feed.yield(Self.written("title: Settings\nbutton: Save\n"))
        feed.yield(Self.written("title: Settings\nbutton: Save\ntext: Notifications\n"))
        feed.finish()
        await board.model.waitForGeneration()
        #expect(board.store.screenLeaves(generated).count == 3)

        board.undo.undo()
        #expect(board.store.treeScreen(generated) == nil)
        #expect(board.store.title == "Mine")
        board.undo.undo()
        #expect(board.store.title == nil)
        #expect(!board.undo.canUndo)
    }
}

@Suite("Changes under way at once, grouped by event", .serialized)
@MainActor
struct ConcurrentEditsGroupedByEventTests {
    private func board() -> (
        model: AppModel, undo: UndoManager, screen: TreeScreen.ID, title: NodeRef, button: NodeRef,
        feed: AsyncThrowingStream<ScreenGenerator.Update, any Error>.Continuation
    ) {
        let undo = UndoManager()
        undo.groupsByEvent = true
        let model = AppModel(document: LayerDocument())
        model.store.undoManager = undo
        model.adjustmentPause = .seconds(60)
        model.suggestsTitle = false
        let screen = model.store.addEmptyScreen(.iPhone, at: Placement(origin: .zero, scale: 1))
        let refs = model.store.add([
            LayerNode.leaf(.title, frame: CGRect(x: 20, y: 80, width: 353, height: 40), text: "Welcome", tint: Theme.accent),
            LayerNode.leaf(.button, frame: CGRect(x: 20, y: 700, width: 353, height: 50), text: "Go", tint: Theme.accent),
        ], onScreen: screen)
        let (stream, feed) = AsyncThrowingStream<ScreenGenerator.Update, any Error>.makeStream()
        model.screenStream = { _ in stream }
        return (model, undo, screen, refs[0], refs[1], feed)
    }

    private func nextEvent() async {
        try? await Task.sleep(for: .milliseconds(5))
    }

    private func clearHistory(_ undo: UndoManager) async {
        await nextEvent()
        undo.removeAllActions()
    }

    private static func written(_ text: String) -> ScreenGenerator.Update {
        .screen(Outline.parse(text, isComplete: true))
    }

    @Test func aDragIsOneStep() async throws {
        let b = board()
        await clearHistory(b.undo)
        let start = b.model.store.tree
        let drag = b.model.store.beginEdit()
        for frame in 1...20 {
            b.model.store.act(for: drag) { b.model.store.update(b.button.node) { $0.frame.origin.x = 20 + CGFloat(frame) } }
            await nextEvent()
        }
        b.model.store.endEdit(drag)
        let end = b.model.store.tree
        await nextEvent()
        b.undo.undo()
        #expect(b.model.store.tree == start)
        #expect(!b.undo.canUndo)
        b.undo.redo()
        #expect(b.model.store.tree == end)
    }

    @Test(arguments: [true, false])
    func aDragAndATurnAtOnceAreAStepEach(dragEndsFirst: Bool) async throws {
        let b = board()
        await clearHistory(b.undo)
        let start = b.model.store.tree
        b.model.selection = .element(b.title)
        let drag = b.model.store.beginEdit()
        #expect(b.model.beginTurn())
        for frame in 1...20 {
            b.model.store.act(for: drag) { b.model.store.update(b.button.node) { $0.frame.origin.y = 700 - CGFloat(frame) } }
            b.model.turnSelection(by: Double(frame), snaps: false)
            await nextEvent()
        }
        if dragEndsFirst { b.model.store.endEdit(drag) } else { b.model.endTurn() }
        await nextEvent()
        for frame in 21...40 {
            if dragEndsFirst {
                b.model.turnSelection(by: Double(frame), snaps: false)
            } else {
                b.model.store.act(for: drag) { b.model.store.update(b.button.node) { $0.frame.origin.y = 700 - CGFloat(frame) } }
            }
            await nextEvent()
        }
        if dragEndsFirst { b.model.endTurn() } else { b.model.store.endEdit(drag) }
        await nextEvent()
        b.undo.undo()
        let turned = b.model.store.placed(b.title).flatMap { Rotation.kept($0.degrees) } != nil
        let moved = b.model.store.placed(b.button)?.frame.minY != 700
        #expect(turned != moved)
        b.undo.undo()
        #expect(b.model.store.tree == start)
        #expect(!b.undo.canUndo)
    }

    @Test func aDragDuringAGenerationAndATemplateAreAStepEach() async throws {
        let b = board()
        await clearHistory(b.undo)
        let start = b.model.store.tree
        b.model.generateScreen(from: "a settings screen")
        let generated = try #require(b.model.generation?.screenID)
        await nextEvent()
        b.feed.yield(Self.written("title: Settings\n"))
        #expect(await eventually { b.model.store.screenLeaves(generated).count == 1 })
        let drag = b.model.store.beginEdit()
        for frame in 0..<200 {
            b.model.store.act(for: drag) { b.model.store.update(b.button.node) { $0.frame.origin.x = 20 + CGFloat(frame) } }
            if frame == 50 { b.feed.yield(Self.written("title: Settings\nbutton: Save\n")) }
            if frame == 100 { b.model.addTemplate("Sign In") }
            if frame == 150 { b.feed.finish() }
            await nextEvent()
        }
        await b.model.waitForGeneration()
        b.model.store.endEdit(drag)
        await nextEvent()
        #expect(b.model.store.tree.screens.count == 3)
        b.undo.undo()
        #expect(b.model.store.node(b.button.node)?.frame.origin.x == 20)
        #expect(b.model.store.screenLeaves(generated).count == 2)
        b.undo.undo()
        #expect(b.model.store.treeScreen(generated) == nil)
        #expect(b.model.store.tree.screens.count == 2)
        b.undo.undo()
        #expect(b.model.store.tree == start)
        #expect(!b.undo.canUndo)
    }

    @Test func aMagicPenConversionIsOneStep() async throws {
        let b = board()
        await clearHistory(b.undo)
        let start = b.model.store.tree
        b.model.engine.readHandwriting = { _ in "Sign in" }
        let wave = StrokeScript.wave(CGRect(x: 150, y: 300, width: 96, height: 40), humps: 3)
        b.model.sketchChanged([SketchStroke(key: 1, points: wave)])
        b.model.convertNow()
        #expect(await eventually(within: .seconds(10)) { b.model.store.screenLeaves(b.screen).count == 3 })
        b.model.sketchChanged([])
        let added = try #require(b.model.store.screenLeaves(b.screen).last)
        #expect(b.model.store.screenLeaves(b.screen).count == 3)
        #expect(added.content.text == "Sign in")
        await nextEvent()
        b.undo.undo()
        #expect(b.model.store.tree == start)
        #expect(!b.undo.canUndo)
    }

    /// A generation that writes nothing leaves no step, though its step is taken out in
    /// the group it went into, and a step by hand made meanwhile stays the only one.
    @Test func aLongGenerationIsUndoneFirstAfterAHistoryFullOfStepsByHand() async throws {
        let b = board()
        let store = b.model.store
        await clearHistory(b.undo)
        b.model.generateScreen(from: "a settings screen")
        let generated = try #require(b.model.generation?.screenID)
        b.feed.yield(Self.written("title: Settings\n"))
        #expect(await eventually { store.screenLeaves(generated).count == 1 })
        let generatedTitle = try #require(store.screenLeaves(generated).first)
        store.update(generatedTitle.id) { $0.content.text = "Mine" }
        await nextEvent()
        for n in 1..<DesignStore.undoLevels {
            store.update(b.title.node) { $0.content.text = "Hand \(n)" }
            await nextEvent()
        }
        b.feed.yield(Self.written("title: Settings\nbutton: Save\n"))
        b.feed.finish()
        await b.model.waitForGeneration()
        await nextEvent()
        b.undo.undo()
        await nextEvent()
        #expect(store.treeScreen(generated) == nil)
    }

    @Test func aGenerationThatWritesNothingLeavesOnlyTheHandsStep() async throws {
        let b = board()
        await clearHistory(b.undo)
        b.model.generateScreen(from: "a settings screen")
        await nextEvent()
        b.model.store.update(b.title.node) { $0.content.text = "Mine" }
        await nextEvent()
        b.feed.finish(throwing: URLError(.notConnectedToInternet))
        await b.model.waitForGeneration()
        await nextEvent()
        #expect(b.model.store.tree.screens.count == 1)
        b.undo.undo()
        #expect(b.model.store.node(b.title.node)?.content.text == "Welcome")
        #expect(!b.undo.canUndo)
    }

    @Test func undoAndRedoAroundAGenerationKeepTheDesignWhole() async throws {
        let b = board()
        await clearHistory(b.undo)
        b.model.generateScreen(from: "a settings screen")
        let generated = try #require(b.model.generation?.screenID)
        b.feed.yield(Self.written("title: Settings\n"))
        #expect(await eventually { b.model.store.screenLeaves(generated).count == 1 })
        let drag = b.model.store.beginEdit()
        b.model.store.act(for: drag) { b.model.store.update(b.button.node) { $0.frame.origin.x += 5 } }
        await nextEvent()
        b.model.store.update(b.title.node) { $0.content.text = "Mine" }
        await nextEvent()
        b.undo.undo()
        #expect(b.undo.canRedo)
        b.feed.finish()
        await b.model.waitForGeneration()
        #expect(b.undo.canRedo)
        b.undo.redo()
        #expect(b.model.store.node(b.title.node)?.content.text == "Mine")
        let dropped = try #require(b.model.store.act(for: drag) {
            b.model.store.move(b.button, toScreen: generated, origin: CGPoint(x: 20, y: 400))
        })
        b.model.store.endEdit(drag)
        await nextEvent()
        while b.undo.canUndo {
            b.undo.undo()
            await nextEvent()
        }
        #expect(b.model.store.placed(b.button)?.frame.minX == 20)
        while b.undo.canRedo {
            b.undo.redo()
            await nextEvent()
        }
        #expect(b.model.store.placed(dropped) != nil)
    }
}
