import CoreGraphics
import Foundation
import PencilKit
import Testing
import UIKit
@testable import Layer

private func element(_ kind: ElementKind, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> LayerNode {
    .leaf(kind, frame: CGRect(x: x, y: y, width: width, height: height), text: kind.placeholder, tint: Theme.accent)
}

@MainActor
private struct HitBoard {
    let model: AppModel
    let screen: TreeScreen.ID
    let button: NodeRef
    let note: NodeRef

    var store: DesignStore { model.store }

    init() {
        model = AppModel(document: LayerDocument())
        model.canvasSize = CGSize(width: 1210, height: 834)
        model.viewport = Viewport(offset: .zero, scale: 1)
        let one = element(.button, 20, 300, 353, 50)
        screen = model.store.addFreeScreen([one], origin: CGPoint(x: 100, y: 100), scale: 1)
        button = NodeRef(host: .screen(screen), node: one.id)
        note = model.store.addOnCanvas(element(.stickyNote, 600, 100, 140, 130), scale: 1)
    }

    func middle(of thing: CanvasSelection) -> CGPoint {
        let frame = store.canvasFrame(of: thing) ?? .null
        return model.viewport.viewPoint(for: CGPoint(x: frame.midX, y: frame.midY))
    }
}

@MainActor
@Suite("Hit testing hidden things")
struct HiddenHitTestTests {
    @Test func aHiddenElementOnAScreenIsLookedThrough() {
        let board = HitBoard()
        let point = board.middle(of: .element(board.button))
        #expect(board.model.hoverTarget(at: point) == .element(board.button))
        board.model.toggleHidden(board.button)
        #expect(board.model.hoverTarget(at: point) == .screen(board.screen))
        #expect(board.model.hoverTarget(at: point, skippingDrawings: true) == .screen(board.screen))
    }

    @Test func aHiddenElementOnTheCanvasIsLookedThrough() {
        let board = HitBoard()
        let point = board.middle(of: .element(board.note))
        board.model.toggleHidden(board.note)
        #expect(board.model.hoverTarget(at: point) == nil)
    }

    @Test func aHiddenLockedDrawingIsLookedThrough() {
        let board = HitBoard()
        var ink = LayerNode.standard(.drawing)
        ink.frame = CGRect(x: 100, y: 380, width: 300, height: 80)
        ink.isLocked = true
        let drawing = board.store.addOnCanvas(ink, scale: 1)
        let point = board.middle(of: .element(board.button))
        #expect(board.model.hoverTarget(at: point) == .element(drawing))
        board.store.update(drawing.node) { $0.isHidden = true }
        #expect(board.model.hoverTarget(at: point) == .element(board.button))
    }

    @Test func aFingerTapInDrawDoesntPickAHiddenElement() {
        let board = HitBoard()
        board.model.toggleHidden(board.button)
        board.model.tool = .draw
        board.model.canvasTapped(at: board.middle(of: .element(board.button)))
        #expect(board.model.selection == .screen(board.screen))
    }

    @Test func aFingerRestingOnAHiddenElementDoesntAddIt() {
        let board = HitBoard()
        board.model.toggleHidden(board.button)
        board.model.tool = .select
        let resting = board.middle(of: .element(board.button))
        board.model.restingFingers = { [resting] }
        board.model.pick(.element(board.note))
        #expect(board.model.selection?.contains(.element(board.button)) == false)
        #expect(board.model.selection == CanvasSelection([.screen(board.screen), .element(board.note)]))
    }

    @Test func aScreensNameStripIsOnlyThereWhileNamesAreShown() {
        let board = HitBoard()
        let strip = board.store.treeScreen(board.screen).map { $0.labelFrame(on: board.store.tree.device(of: $0)) } ?? .null
        let point = board.model.viewport.viewPoint(for: CGPoint(x: strip.midX, y: strip.midY))
        #expect(board.model.hoverTarget(at: point) == .screen(board.screen))
        board.store.updateCanvas { $0.showsFrameNames = false }
        #expect(board.model.hoverTarget(at: point) == nil)
    }
}

@MainActor
@Suite("Ink over an element")
struct InkOverAnElementTests {
    private func inkAcrossTheButton(on board: HitBoard) throws -> (coordinator: InkCanvas.Coordinator, drawing: NodeRef) {
        let coordinator = InkCanvas.Coordinator(model: board.model)
        board.model.ink = coordinator
        let middle = board.middle(of: .element(board.button))
        coordinator.appendInk([[CGPoint(x: middle.x - 120, y: middle.y), CGPoint(x: middle.x + 120, y: middle.y)]], ink: PKInk(.pen, color: .black), width: 4)
        let drawing = try #require(board.store.tree.canvas.first { $0.kind == .drawing })
        return (coordinator, .init(host: .canvas, node: drawing.id))
    }

    @Test func aTapOnInkOverAnElementPicksTheDrawing() throws {
        let board = HitBoard()
        let (coordinator, drawing) = try inkAcrossTheButton(on: board)
        board.model.tool = .select
        let middle = board.middle(of: .element(board.button))
        #expect(board.model.hoverTarget(at: middle) == .element(drawing))

        board.model.targetTapped(.element(board.button), at: middle)
        #expect(board.model.selection == .element(drawing))
        board.model.targetTapped(.element(board.button), at: CGPoint(x: middle.x, y: middle.y + 22))
        #expect(board.model.selection == CanvasSelection([.element(drawing), .element(board.button)]))
        _ = coordinator
    }

    @Test func aDragFromInkOverAnElementMovesTheDrawing() throws {
        let board = HitBoard()
        let (coordinator, drawing) = try inkAcrossTheButton(on: board)
        board.model.tool = .select
        board.store.updateCanvas { $0.snapsToGuides = false }
        let drags = CanvasDrags()
        board.model.drags = drags
        let owner = CanvasDrags.Owner()
        _ = try #require(board.store.placed(board.button))
        let buttonBefore = board.store.canvasFrame(of: .element(board.button))
        let inkBefore = try #require(board.store.canvasFrame(of: .element(drawing)))
        let start = board.middle(of: .element(board.button))
        let undo = UndoManager()
        undo.groupsByEvent = false
        board.store.undoManager = undo
        let mark = board.store.historyMark

        for step in 1...4 {
            drags.moveOnTarget(board.button, by: CGSize(width: 10 * step, height: 0), startingAt: start, owner: owner, model: board.model)
        }
        drags.dropOnTarget(board.button, startingAt: start, owner: owner, model: board.model)

        #expect(board.store.canvasFrame(of: .element(board.button)) == buttonBefore)
        let inkAfter = try #require(board.store.canvasFrame(of: .element(drawing)))
        #expect(abs(inkAfter.minX - (inkBefore.minX + 40)) < 0.5)
        #expect(board.model.selection == .element(drawing))
        #expect(board.store.historyMark == mark + 1)
        undo.undo()
        #expect(board.store.canvasFrame(of: .element(drawing)) == inkBefore)
        _ = coordinator
    }

    @Test func aLaterDragFromTheSamePointLooksAgain() throws {
        let board = HitBoard()
        let (coordinator, drawing) = try inkAcrossTheButton(on: board)
        board.model.tool = .select
        board.store.updateCanvas { $0.snapsToGuides = false }
        let drags = CanvasDrags()
        board.model.drags = drags
        let owner = CanvasDrags.Owner()
        _ = try #require(board.store.placed(board.button))
        let start = board.middle(of: .element(board.button))

        drags.moveOnTarget(board.button, by: CGSize(width: 0, height: 200), startingAt: start, owner: owner, model: board.model)
        drags.dropOnTarget(board.button, startingAt: start, owner: owner, model: board.model)
        let inkMoved = board.store.canvasFrame(of: .element(drawing))
        let buttonBefore = try #require(board.store.canvasFrame(of: .element(board.button)))

        _ = try #require(board.store.placed(board.button))
        drags.moveOnTarget(board.button, by: CGSize(width: 30, height: 0), startingAt: start, owner: owner, model: board.model)
        drags.dropOnTarget(board.button, startingAt: start, owner: owner, model: board.model)
        #expect(board.store.canvasFrame(of: .element(drawing)) == inkMoved)
        let buttonAfter = try #require(board.store.canvasFrame(of: .element(board.button)))
        #expect(abs(buttonAfter.minX - (buttonBefore.minX + 30)) < 0.5)
        _ = coordinator
    }

    @Test func aDragOffTheInkMovesTheElement() throws {
        let board = HitBoard()
        let (coordinator, drawing) = try inkAcrossTheButton(on: board)
        board.model.tool = .select
        board.store.updateCanvas { $0.snapsToGuides = false }
        let drags = CanvasDrags()
        board.model.drags = drags
        let owner = CanvasDrags.Owner()
        _ = try #require(board.store.placed(board.button))
        let buttonBefore = try #require(board.store.canvasFrame(of: .element(board.button)))
        let inkBefore = board.store.canvasFrame(of: .element(drawing))
        let middle = board.middle(of: .element(board.button))
        let start = CGPoint(x: middle.x, y: middle.y + 22)

        drags.moveOnTarget(board.button, by: CGSize(width: 30, height: 0), startingAt: start, owner: owner, model: board.model)
        drags.dropOnTarget(board.button, startingAt: start, owner: owner, model: board.model)

        #expect(board.store.canvasFrame(of: .element(drawing)) == inkBefore)
        let buttonAfter = try #require(board.store.canvasFrame(of: .element(board.button)))
        #expect(abs(buttonAfter.minX - (buttonBefore.minX + 30)) < 0.5)
        #expect(board.model.selection == .element(board.button))
        _ = coordinator
    }
}

extension HostedWindowSuites {
    @MainActor
    @Suite("The canvas and the keyboard")
    struct CanvasFocusTests {
        @Test func aSketchTakenAwayLeavesTheKeyboardWithTheFieldBeingTypedIn() async throws {
            let model = AppModel(document: LayerDocument())
            let coordinator = InkCanvas.Coordinator(model: model)
            model.ink = coordinator
            let window = try await testWindow(frame: CGRect(x: 0, y: 0, width: 1000, height: 800))
            let container = UIView(frame: window.bounds)
            let field = quietTextField(frame: CGRect(x: 20, y: 20, width: 200, height: 40))
            window.addSubview(container)
            window.addSubview(field)
            window.makeKeyAndVisible()
            defer {
                field.resignFirstResponder()
                coordinator.hidePalette()
                window.isHidden = true
            }
            for canvas in coordinator.canvases {
                canvas.frame = container.bounds
                container.addSubview(canvas)
            }
            #expect(coordinator.documentCanvas.isFirstResponder)

            #expect(field.becomeFirstResponder())
            coordinator.removeSketch([])
            #expect(field.isFirstResponder)
            coordinator.clearSketch()
            #expect(field.isFirstResponder)

            field.resignFirstResponder()
            coordinator.apply(.select)
            #expect(coordinator.documentCanvas.isFirstResponder)
        }
    }
}

extension HostedWindowSuites {
    @MainActor
    @Suite("The palette and typing")
    struct PaletteAndTypingTests {
        @Test func thePaletteComesBackWhenTypingEndsInDraw() async throws {
            let model = AppModel(document: LayerDocument())
            let coordinator = InkCanvas.Coordinator(model: model)
            model.ink = coordinator
            let window = try await testWindow(frame: CGRect(x: 0, y: 0, width: 1000, height: 800))
            let container = UIView(frame: window.bounds)
            let name = quietTextField(frame: CGRect(x: 20, y: 20, width: 200, height: 40))
            let note = quietTextView(frame: CGRect(x: 20, y: 80, width: 200, height: 80))
            window.addSubview(container)
            window.addSubview(name)
            window.addSubview(note)
            window.makeKeyAndVisible()
            defer {
                name.resignFirstResponder()
                note.resignFirstResponder()
                coordinator.hidePalette()
                window.isHidden = true
            }
            for canvas in coordinator.canvases {
                canvas.frame = container.bounds
                container.addSubview(canvas)
            }
            coordinator.apply(.draw)
            #expect(coordinator.documentCanvas.isFirstResponder)

            #expect(name.becomeFirstResponder())
            try await Task.sleep(for: .milliseconds(50))
            coordinator.removeSketch([])
            try await Task.sleep(for: .milliseconds(50))
            #expect(name.isFirstResponder)
            #expect(!coordinator.documentCanvas.isFirstResponder)

            #expect(note.becomeFirstResponder())
            try await Task.sleep(for: .milliseconds(50))
            #expect(note.isFirstResponder)
            #expect(!coordinator.documentCanvas.isFirstResponder)

            note.resignFirstResponder()
            try await Task.sleep(for: .milliseconds(50))
            #expect(coordinator.documentCanvas.isFirstResponder, "the palette should be back once typing ends in Draw")
        }

        @Test func aToolChangeWhileTypingLeavesTheKeyboard() async throws {
            let model = AppModel(document: LayerDocument())
            let coordinator = InkCanvas.Coordinator(model: model)
            model.ink = coordinator
            let window = try await testWindow(frame: CGRect(x: 0, y: 0, width: 1000, height: 800))
            let container = UIView(frame: window.bounds)
            let search = quietTextField(frame: CGRect(x: 20, y: 20, width: 200, height: 40))
            window.addSubview(container)
            window.addSubview(search)
            window.makeKeyAndVisible()
            defer {
                search.resignFirstResponder()
                coordinator.hidePalette()
                window.isHidden = true
            }
            for canvas in coordinator.canvases {
                canvas.frame = container.bounds
                container.addSubview(canvas)
            }
            coordinator.apply(.draw)
            #expect(search.becomeFirstResponder())

            coordinator.apply(.select)
            #expect(search.isFirstResponder)
            coordinator.apply(.draw)
            #expect(search.isFirstResponder)
            coordinator.setHidesPalette(true)
            coordinator.setHidesPalette(false)
            #expect(search.isFirstResponder)

            search.resignFirstResponder()
            try await Task.sleep(for: .milliseconds(50))
            #expect(coordinator.documentCanvas.isFirstResponder, "the palette should be back once typing ends in Draw")
        }

        @Test func typingEndingOutOfDrawLeavesTheCanvasAlone() async throws {
            let model = AppModel(document: LayerDocument())
            let coordinator = InkCanvas.Coordinator(model: model)
            model.ink = coordinator
            let window = try await testWindow(frame: CGRect(x: 0, y: 0, width: 1000, height: 800))
            let container = UIView(frame: window.bounds)
            let name = quietTextField(frame: CGRect(x: 20, y: 20, width: 200, height: 40))
            window.addSubview(container)
            window.addSubview(name)
            window.makeKeyAndVisible()
            defer {
                name.resignFirstResponder()
                coordinator.hidePalette()
                window.isHidden = true
            }
            for canvas in coordinator.canvases {
                canvas.frame = container.bounds
                container.addSubview(canvas)
            }
            coordinator.apply(.select)
            #expect(name.becomeFirstResponder())
            name.resignFirstResponder()
            try await Task.sleep(for: .milliseconds(50))
            #expect(!coordinator.documentCanvas.isFirstResponder)
        }
    }
}

@MainActor
@Suite("A glide and a finger")
struct GlideAndFingerTests {
    @Test func aPanStartedDuringAGlideStopsItAndSettlesTheZoom() {
        let model = AppModel(document: LayerDocument())
        let coordinator = InkCanvas.Coordinator(model: model)
        model.ink = coordinator
        coordinator.zoom(to: 2)
        #expect(coordinator.isGliding)
        coordinator.documentCanvas.zoomScale = 1.4
        coordinator.scrollViewDidZoom(coordinator.documentCanvas)
        #expect(abs(model.zoomScale - 1.4) < 0.001)
        #expect(model.settledScale == 1)

        coordinator.scrollViewWillBeginDragging(coordinator.documentCanvas)
        #expect(!coordinator.isGliding, "the glide went on under the finger")
        #expect(model.settledScale == model.zoomScale)
    }

    @Test func aGlideLeftAloneArrives() async throws {
        let model = AppModel(document: LayerDocument())
        let coordinator = InkCanvas.Coordinator(model: model)
        model.ink = coordinator
        coordinator.zoom(to: 2)
        for _ in 0..<100 where model.zoomScale != 2 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.zoomScale == 2)
    }
}

@MainActor
@Suite("The palette in unit tests")
struct PaletteStateInTestsTests {
    @Test func aCanvasMadeInATestDoesntSaveItsPalettesState() {
        let model = AppModel(document: LayerDocument())
        let coordinator = InkCanvas.Coordinator(model: model)
        #expect(coordinator.palette.stateAutosaveName == nil)
    }
}

@MainActor
@Suite("A tap in the selection's area")
struct SelectionAreaTapTests {
    @Test func inSelectItPicksWhatIsDrawnOnTopThere() {
        let board = HitBoard()
        let clock = TapClock(board.model)
        board.model.tool = .select
        board.model.selection = .element(board.note)
        board.model.selectionAreaTapped(at: board.middle(of: .element(board.button)))
        #expect(board.model.selection == CanvasSelection([.element(board.note), .element(board.button)]))
        let onTheScreen = CGPoint(x: board.middle(of: .element(board.button)).x, y: 200)
        clock.wait(1000)
        board.model.selectionAreaTapped(at: onTheScreen)
        #expect(board.model.selection == nil)
        clock.wait(1000)
        board.model.selectionAreaTapped(at: onTheScreen)
        #expect(board.model.selection == .screen(board.screen))
        clock.wait(1000)
        board.model.selectionAreaTapped(at: CGPoint(x: 1000, y: 700))
        #expect(board.model.selection == nil)
    }
}
