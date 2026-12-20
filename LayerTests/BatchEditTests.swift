import CoreGraphics
import Foundation
@testable import Layer
import Testing

@Suite("Batch edits")
@MainActor
struct BatchEditTests {
    private struct Bench {
        let app: AppModel
        let screen: TreeScreen.ID
        let handles: VoiceHandles
        let box: VoiceToolbox
        @MainActor var undo: UndoManager { app.store.undoManager! }

        @MainActor func node(_ handle: String) -> LayerNode? {
            guard let id = handles.node(handle) else { return nil }
            return app.store.node(id)
        }
    }

    private func bench() -> Bench {
        let (app, screen) = VoiceFixture.undoableLogin()
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        return Bench(app: app, screen: screen, handles: handles, box: VoiceToolbox(model: app, handles: handles))
    }

    @Test func severalChangesUndoAndRedoAsOneStep() throws {
        let bench = bench()
        let before = bench.app.store.tree
        let line = bench.box.batchEdit(operations: [
            BatchEditOperation(op: "rename", screen: "S1", name: "Welcome"),
            BatchEditOperation(op: "update", element: "E2", text: "Continue"),
            BatchEditOperation(op: "restyle", element: "E2", look: "bold"),
            BatchEditOperation(op: "add", screen: "S1", kind: "button", text: "Cancel"),
        ])
        #expect(!bench.box.lastFailed)
        #expect(line.contains("S1"))
        #expect(line.contains("E2"))
        #expect(line.contains("E4"))
        #expect(!line.contains("{"))
        #expect(bench.app.store.treeScreen(bench.screen)?.name == "Welcome")
        #expect(bench.node("E2")?.content.text == "Continue")
        #expect(bench.node("E2")?.style.fontWeight == .bold)
        #expect(bench.node("E4")?.content.text == "Cancel")
        #expect(bench.undo.canUndo)
        #expect(bench.undo.undoActionName == "Voice Command")
        bench.undo.undo()
        #expect(bench.app.store.tree == before)
        #expect(!bench.undo.canUndo)
        bench.undo.redo()
        #expect(bench.app.store.treeScreen(bench.screen)?.name == "Welcome")
        #expect(bench.node("E2")?.content.text == "Continue")
        #expect(bench.node("E4")?.content.text == "Cancel")
        #expect(!bench.undo.canRedo)
    }

    @Test func aFailedOperationRollsTheWholeBatchBack() throws {
        let bench = bench()
        let before = bench.app.store.tree
        let line = bench.box.batchEdit(operations: [
            BatchEditOperation(op: "update", element: "E2", text: "Continue"),
            BatchEditOperation(op: "rename", screen: "S1", name: "Welcome"),
            BatchEditOperation(op: "move", element: "E9", x: "40", y: "40"),
        ])
        #expect(bench.box.lastFailed)
        #expect(line.contains("Operation 3 failed"))
        #expect(line.contains("Nothing was changed."))
        #expect(bench.app.store.tree == before)
        #expect(!bench.undo.canUndo)
        #expect(bench.box.failures == [line])
        #expect(bench.box.lines.isEmpty)
    }

    @Test func compactDeltaNamesHandlesRatherThanTrees() throws {
        let bench = bench()
        let line = bench.box.batchEdit(operations: [
            BatchEditOperation(op: "update", element: "E1", text: "Hello"),
            BatchEditOperation(op: "move", element: "E3", x: "24", y: "520"),
            BatchEditOperation(op: "delete", element: "E2", named: "E2"),
        ])
        #expect(!bench.box.lastFailed)
        #expect(line.contains("E1"))
        #expect(line.contains("E3"))
        #expect(line.contains("E2"))
        #expect(line.contains("Hello") || line.contains("text"))
        #expect(!line.contains("children"))
        #expect(!line.contains("\"kind\""))
        #expect(bench.node("E1")?.content.text == "Hello")
        #expect(bench.node("E2") == nil)
    }

    @Test func malformedArgumentsAreRefused() {
        let bench = bench()
        let before = bench.app.store.tree
        #expect(bench.box.batchEdit(argumentsJSON: "[]") == "The tool arguments weren't a JSON object.")
        #expect(bench.box.batchEdit(argumentsJSON: "{not json") == "The tool arguments weren't a JSON object.")
        #expect(bench.box.batchEdit(argumentsJSON: #"{"operations":"E1"}"#) == "batchEdit needs an operations array.")
        #expect(bench.box.batchEdit(argumentsJSON: #"{"operations":["rename"]}"#) == "Each operation must be a JSON object.")
        #expect(bench.box.batchEdit(argumentsJSON: #"{"operations":[{"screen":"S1"}]}"#) == "Each operation needs an op.")
        #expect(bench.app.store.tree == before)
        #expect(bench.box.lastFailed)
    }

    @Test func jsonOperationsApplyThroughTheSameDispatch() throws {
        let bench = bench()
        let line = bench.box.batchEdit(argumentsJSON: """
            {"operations":[{"op":"rename","screen":"S1","name":"Home"},{"op":"update","element":"E2","text":"Go"}]}
            """)
        #expect(!bench.box.lastFailed)
        #expect(line.contains("S1"))
        #expect(line.contains("E2"))
        #expect(bench.app.store.treeScreen(bench.screen)?.name == "Home")
        #expect(bench.node("E2")?.content.text == "Go")
    }

    @Test func anUnknownOperationFailsCleanly() {
        let bench = bench()
        let before = bench.app.store.tree
        let line = bench.box.batchEdit(operations: [BatchEditOperation(op: "paint", element: "E1")])
        #expect(bench.box.lastFailed)
        #expect(line.contains("paint"))
        #expect(bench.app.store.tree == before)
    }
}
