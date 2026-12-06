import CoreGraphics
import Foundation
@testable import Layer
import Observation
import os
import PencilKit
import Testing
import UIKit

private func element(_ kind: ElementKind, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> LayerNode {
    .leaf(kind, frame: CGRect(x: x, y: y, width: width, height: height), text: kind.placeholder, tint: Theme.accent)
}

private func loop(round rect: CGRect) -> [CGPoint] {
    [
        CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
        CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
    ]
}

private func inkStroke(_ points: [CGPoint]) -> PKStroke {
    let controls = points.enumerated().map { offset, point in
        PKStrokePoint(
            location: point,
            timeOffset: Double(offset) * 0.01,
            size: CGSize(width: 2, height: 2),
            opacity: 1,
            force: 1,
            azimuth: 0,
            altitude: .pi / 2
        )
    }
    return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: controls, creationDate: InkGeometry.newStrokeDate()))
}

@MainActor
private struct Board {
    let model: AppModel
    let undo = UndoManager()
    let screen: TreeScreen.ID
    let title: NodeRef
    let body: NodeRef
    let button: NodeRef
    let note: NodeRef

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
}

struct SeveralThingsSelectedTests {
    private let screen = UUID()
    private let other = UUID()

    private func onScreen(_ id: UUID = UUID()) -> CanvasSelection {
        .element(.init(host: .screen(screen), node: id))
    }

    @Test func noThingsAreNoSelectionAndOneThingIsItself() {
        let title = onScreen()
        #expect(CanvasSelection([]) == nil)
        #expect(CanvasSelection([title]) == title)
        #expect(CanvasSelection([title, title]) == title)
    }

    @Test func severalThingsAreOneSelectionWhateverOrderTheyWerePickedIn() throws {
        let title = onScreen(), button = onScreen()
        let selection = try #require(CanvasSelection([title, button]))
        #expect(selection == CanvasSelection([button, title]))
        #expect(selection.things == [title, button])
        #expect(selection.contains(title))
        #expect(!selection.contains(onScreen()))
        #expect(selection != title)
    }

    @Test func anElementWhoseScreenIsSelectedIsNotSelectedApartFromIt() {
        let title = onScreen()
        let note = CanvasSelection.element(.init(host: .canvas, node: UUID()))
        let elsewhere = CanvasSelection.element(.init(host: .screen(other), node: UUID()))
        let selection = CanvasSelection([.screen(screen), title, note, elsewhere])
        #expect(selection?.things == [.screen(screen), note, elsewhere])
    }

    @Test func aThingIsAddedByTogglingItAndTakenOutByTogglingItAgain() {
        let title = onScreen(), button = onScreen(), body = onScreen()
        let two = title.toggling(button)
        #expect(two == CanvasSelection([title, button]))
        #expect(two?.toggling(body)?.things == [title, button, body])
        #expect(two?.toggling(title) == button)
        #expect(title.toggling(title) == nil)
    }

    @Test func aSelectionMadeOfSelectionsIsMadeOfTheirThings() {
        let title = onScreen(), button = onScreen(), body = onScreen()
        let nested = CanvasSelection([CanvasSelection([title, button])!, body])
        #expect(nested?.things == [title, button, body])
    }
}

struct LiningUpTests {
    private let frames = [
        CGRect(x: 10, y: 40, width: 100, height: 20),
        CGRect(x: 60, y: 100, width: 40, height: 60),
        CGRect(x: 200, y: 10, width: 50, height: 30),
    ]

    @Test func framesLineUpWithTheEdgesOfTheAreaTheyCoverTogether() {
        #expect(ElementLayout.aligned(frames, .left).map(\.minX) == [10, 10, 10])
        #expect(ElementLayout.aligned(frames, .right).map(\.maxX) == [250, 250, 250])
        #expect(ElementLayout.aligned(frames, .top).map(\.minY) == [10, 10, 10])
        #expect(ElementLayout.aligned(frames, .bottom).map(\.maxY) == [160, 160, 160])
    }

    @Test func framesLineUpThroughTheMiddleOfTheAreaTheyCoverTogether() {
        #expect(ElementLayout.aligned(frames, .centerX).map(\.midX) == [130, 130, 130])
        #expect(ElementLayout.aligned(frames, .centerY).map(\.midY) == [85, 85, 85])
    }

    @Test func liningUpChangesOnlyWhereFramesAreNotHowLargeTheyAre() {
        for alignment in ElementLayout.Alignment.allCases {
            #expect(ElementLayout.aligned(frames, alignment).map(\.size) == frames.map(\.size))
        }
        #expect(ElementLayout.aligned(frames, .left).map(\.minY) == frames.map(\.minY))
        #expect(ElementLayout.aligned(frames, .top).map(\.minX) == frames.map(\.minX))
    }

    @Test func framesAreSpacedEvenlyBetweenTheFirstAndTheLast() {
        let row = [
            CGRect(x: 90, y: 0, width: 10, height: 10),
            CGRect(x: 15, y: 30, width: 10, height: 10),
            CGRect(x: 0, y: 60, width: 10, height: 10),
        ]
        let spread = ElementLayout.distributed(row, .horizontal)
        #expect(spread.map(\.minX) == [90, 45, 0])
        #expect(spread.map(\.minY) == row.map(\.minY))

        let column = row.map { CGRect(x: $0.minY, y: $0.minX, width: 10, height: 10) }
        #expect(ElementLayout.distributed(column, .vertical).map(\.minY) == [90, 45, 0])
    }

    @Test func framesOfDifferentSizesAreSpacedByTheGapsBetweenThem() {
        let row = [
            CGRect(x: 0, y: 0, width: 20, height: 10),
            CGRect(x: 25, y: 0, width: 60, height: 10),
            CGRect(x: 180, y: 0, width: 20, height: 10),
        ]
        let spread = ElementLayout.distributed(row, .horizontal)
        #expect(spread.map(\.minX) == [0, 70, 180])
    }

    @Test func twoFramesHaveNothingToBeSpacedBetween() {
        let pair = Array(frames.prefix(2))
        #expect(ElementLayout.distributed(pair, .horizontal) == pair)
    }
}

struct EnclosureTests {
    private let square = loop(round: CGRect(x: 0, y: 0, width: 100, height: 100))

    @Test func aLoopHoldsThePointsInsideIt() {
        #expect(Enclosure.contains(square, CGPoint(x: 50, y: 50)))
        #expect(!Enclosure.contains(square, CGPoint(x: 150, y: 50)))
        #expect(!Enclosure.contains(square, CGPoint(x: 50, y: -1)))
    }

    @Test func aLoopThatBendsBackOnItselfLeavesOutTheHollow() {
        let bend = [
            CGPoint.zero, CGPoint(x: 50, y: 0), CGPoint(x: 50, y: 50),
            CGPoint(x: 100, y: 50), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100),
        ]
        #expect(Enclosure.contains(bend, CGPoint(x: 25, y: 25)))
        #expect(Enclosure.contains(bend, CGPoint(x: 75, y: 75)))
        #expect(!Enclosure.contains(bend, CGPoint(x: 75, y: 25)))
    }

    @Test func aLineGoesRoundNothing() {
        let line = [CGPoint.zero, CGPoint(x: 100, y: 100)]
        #expect(!Enclosure.contains(line, CGPoint(x: 50, y: 50)))
        #expect(Enclosure.coverage(of: CGRect(x: 40, y: 40, width: 20, height: 20), by: line) == 0)
    }

    @Test func coverageIsHowMuchOfAnAreaTheLoopGoesRound() {
        #expect(Enclosure.coverage(of: CGRect(x: 20, y: 20, width: 30, height: 30), by: square) == 1)
        #expect(Enclosure.coverage(of: CGRect(x: 200, y: 20, width: 30, height: 30), by: square) == 0)
        let half = Enclosure.coverage(of: CGRect(x: 80, y: 20, width: 40, height: 30), by: square)
        #expect(abs(half - 0.5) < 0.1)
        let quarter = Enclosure.coverage(of: CGRect(x: 90, y: 90, width: 40, height: 40), by: square)
        #expect(abs(quarter - 0.0625) < 0.1)
    }
}

@MainActor
struct PickedByALoopTests {
    @Test func aLoopPicksTheElementsItGoesRound() {
        let board = Board()
        let area = board.canvasFrame(board.title).union(board.canvasFrame(board.body)).insetBy(dx: -6, dy: -6)
        #expect(Set(board.store.things(enclosedBy: loop(round: area))) == [.element(board.title), .element(board.body)])
    }

    @Test func aLoopPicksWhatItHasAtLeastHalfOf() {
        let board = Board()
        let note = board.canvasFrame(board.note)
        let most = CGRect(x: note.minX - 10, y: note.minY - 10, width: note.width * 0.7 + 10, height: note.height + 20)
        #expect(board.store.things(enclosedBy: loop(round: most)) == [.element(board.note)])
        let corner = CGRect(x: note.minX - 10, y: note.minY - 10, width: note.width * 0.4 + 10, height: note.height * 0.5 + 10)
        #expect(board.store.things(enclosedBy: loop(round: corner)).isEmpty)
    }

    @Test func aLoopRoundAWholeScreenPicksTheScreenAndNotWhatIsOnIt() throws {
        let board = Board()
        let frame = try #require(board.store.canvasFrame(ofScreen: board.screen)).insetBy(dx: -10, dy: -10)
        #expect(board.store.things(enclosedBy: loop(round: frame)) == [.screen(board.screen)])
        let both = frame.union(board.canvasFrame(board.note)).insetBy(dx: -10, dy: -10)
        #expect(Set(board.store.things(enclosedBy: loop(round: both))) == [.screen(board.screen), .element(board.note)])
    }

    @Test func aLoopInsideAScreenPicksItsElementsAndNotTheScreen() throws {
        let board = Board()
        let frame = try #require(board.store.canvasFrame(ofScreen: board.screen)).insetBy(dx: 10, dy: 30)
        #expect(Set(board.store.things(enclosedBy: loop(round: frame))) == [.element(board.title), .element(board.body), .element(board.button)])
    }

    @Test func lockedAndHiddenThingsAreLeftOutOfALoop() {
        let board = Board()
        board.store.update(board.title.node) { $0.isLocked = true }
        board.store.update(board.body.node) { $0.isHidden = true }
        let area = board.canvasFrame(board.title).union(board.canvasFrame(board.button)).insetBy(dx: -6, dy: -6)
        #expect(board.store.things(enclosedBy: loop(round: area)) == [.element(board.button)])
    }

    @Test func aDrawingIsPickedByItsInkAndNotByTheBoxRoundIt() throws {
        let board = Board()
        let down = (0...20).map { CGPoint(x: 1000, y: 1000 + CGFloat($0) * 10) }
        let along = (1...20).map { CGPoint(x: 1000 + CGFloat($0) * 10, y: 1200) }
        let corner = try #require(LayerNode.drawing([inkStroke(down + along)]))
        let drawing = board.store.addOnCanvas(corner, scale: 1)

        let band = [
            CGPoint(x: 990, y: 990), CGPoint(x: 1010, y: 990), CGPoint(x: 1010, y: 1190),
            CGPoint(x: 1210, y: 1190), CGPoint(x: 1210, y: 1210), CGPoint(x: 990, y: 1210),
        ]
        #expect(board.store.things(enclosedBy: band) == [.element(drawing)])

        let hollow = loop(round: CGRect(x: 1040, y: 990, width: 170, height: 170))
        #expect(board.store.things(enclosedBy: hollow).isEmpty)
    }
}

@MainActor
struct SeveralThingsChangedTogetherTests {
    @Test func thingsOnAScreenAndOffItLineUpWithOneAnotherOnTheCanvas() throws {
        let board = Board()
        let selection = try #require(CanvasSelection([.element(board.title), .element(board.note)]))
        #expect(board.canvasFrame(board.title).minX == 140)

        board.store.align(selection, .left)
        #expect(board.canvasFrame(board.title).minX == 140)
        #expect(board.canvasFrame(board.note).minX == 140)

        board.store.align(selection, .top)
        #expect(board.canvasFrame(board.title).minY == 100)
        #expect(board.canvasFrame(board.note).minY == 100)
    }

    @Test func liningUpIsOneStepToUndo() throws {
        let board = Board()
        let before = board.store.tree
        let selection = try #require(CanvasSelection([.element(board.title), .element(board.body), .element(board.button)]))
        board.store.align(selection, .left)
        #expect(Set([board.title, board.body, board.button].map { board.store.placed($0)?.frame.minX }) == [28])
        #expect(board.store.tree != before)
        board.undo.undo()
        #expect(board.store.tree == before)
    }

    @Test func aLockedThingStaysPutAndTheOthersLineUpWithIt() throws {
        let board = Board()
        board.store.update(board.button.node) { $0.isLocked = true }
        let selection = try #require(CanvasSelection([.element(board.title), .element(board.button)]))
        board.store.align(selection, .right)
        #expect(board.store.placed(board.button)?.frame == CGRect(x: 28, y: 700, width: 337, height: 60))
        #expect(board.store.placed(board.title)?.frame.maxX == 365)

        board.store.align(selection, .left)
        #expect(board.store.placed(board.button)?.frame.minX == 28)
        #expect(board.store.placed(board.title)?.frame.minX == 28)
    }

    @Test func aLockedThingIsNotMovedToLineUpWithTheOthers() throws {
        let board = Board()
        board.store.update(board.title.node) { $0.isLocked = true }
        let selection = try #require(CanvasSelection([.element(board.title), .element(board.body), .element(board.button)]))
        board.store.align(selection, .left)
        #expect(board.store.placed(board.body)?.frame.minX == 28)
        #expect(board.store.placed(board.title)?.frame == CGRect(x: 80, y: 100, width: 228, height: 40))
    }

    @Test func screensLineUpWithEachOther() throws {
        let board = Board()
        let second = board.store.addFreeScreen([], name: "Screen 2", origin: CGPoint(x: 700, y: 400), scale: 0.5)
        let selection = try #require(CanvasSelection([.screen(board.screen), .screen(second)]))
        board.store.align(selection, .top)
        #expect(board.store.treeScreen(second)?.origin == CGPoint(x: 700, y: 50))
        #expect(board.store.placed(board.title)?.frame == CGRect(x: 80, y: 100, width: 228, height: 40))
    }

    @Test func thingsAreSpacedEvenlyDownTheScreen() throws {
        let board = Board()
        let selection = try #require(CanvasSelection([.element(board.title), .element(board.body), .element(board.button)]))
        board.store.distribute(selection, .vertical)
        #expect(board.store.placed(board.title)?.frame.minY == 100)
        #expect(board.store.placed(board.body)?.frame.minY == 390)
        #expect(board.store.placed(board.button)?.frame.minY == 700)
    }

    @Test func thingsPutSomewhereKeepTheirPlacesRelativeToEachOther() throws {
        let board = Board()
        let things: [CanvasSelection] = [.element(board.title), .element(board.body), .element(board.note)]
        var origins: [CanvasSelection: CGPoint] = [:]
        for thing in things {
            let frame = try #require(board.store.canvasFrame(of: thing))
            origins[thing] = CGPoint(x: frame.minX + 31, y: frame.minY - 17)
        }
        board.store.position(origins)
        #expect(board.store.placed(board.title)?.frame.origin == CGPoint(x: 142, y: 66))
        #expect(board.store.placed(board.body)?.frame.origin == CGPoint(x: 102, y: 166))
        #expect(board.store.placed(board.note)?.frame.origin == CGPoint(x: 531, y: 83))
    }

    @Test func aChangeIsMadeToEveryElementGivenAsOneStep() {
        let board = Board()
        let before = board.store.tree
        let red = RGBColor(hex: 0xFF0000)
        board.store.asOneStep {
            for ref in [board.title, board.button, board.note] { board.store.update(ref.node) { $0.style.tint = red } }
        }
        #expect([board.title, board.button, board.note].map { board.store.node($0.node)?.style.tint } == [red, red, red])
        #expect(board.store.node(board.body.node)?.style.tint != red)
        board.undo.undo()
        #expect(board.store.tree == before)
    }

    @Test func severalThingsAreCopiedInOneStepAndTheCopiesAreWhatComeBack() throws {
        let board = Board()
        let before = board.store.tree
        let selection = try #require(CanvasSelection([.element(board.title), .element(board.note)]))
        let copies = try #require(board.store.duplicate(selection))
        #expect(copies.things.count == 2)
        #expect(copies.things.isDisjoint(with: selection.things))
        #expect(board.store.screenLeaves(board.screen).count == 4)
        #expect(board.store.tree.canvasLeaves.count == 2)
        board.undo.undo()
        #expect(board.store.tree == before)
    }

    @Test func severalThingsAreDeletedInOneStepAndLockedOnesAreLeft() throws {
        let board = Board()
        board.store.update(board.body.node) { $0.isLocked = true }
        let before = board.store.tree
        let selection = try #require(CanvasSelection([.element(board.title), .element(board.body), .element(board.note)]))
        board.store.delete(selection)
        #expect(board.store.placed(board.title) == nil)
        #expect(board.store.placed(board.note) == nil)
        #expect(board.store.placed(board.body) != nil)
        board.undo.undo()
        #expect(board.store.tree == before)
    }

    @Test func thingsMovedOffTheirScreenBelongToWhatTheyNowLieOn() throws {
        let board = Board()
        let selection = try #require(CanvasSelection([.element(board.title), .element(board.body)]))
        board.store.position([
            .element(board.title): CGPoint(x: 800, y: 300),
            .element(board.body): CGPoint(x: 800, y: 400),
        ])
        let rehomed = try #require(board.store.rehost(selection))
        #expect(rehomed.things.count == 2)
        #expect(board.store.screenLeaves(board.screen).count == 1)
        for thing in rehomed.things {
            guard case .element(let ref) = thing else { continue }
            #expect(ref.host == .canvas)
            #expect(board.store.placed(ref) != nil)
        }
    }
}

@MainActor
struct SeveralThingsOnTheCanvasTests {
    @Test func aLoopDrawnRoundThingsSelectsThem() {
        let board = Board()
        let area = board.canvasFrame(board.title).union(board.canvasFrame(board.body)).insetBy(dx: -6, dy: -6)
        board.model.select(enclosedBy: loop(round: area))
        #expect(board.model.selection == CanvasSelection([.element(board.title), .element(board.body)]))
        #expect(board.model.selectedNode == nil)
        #expect(board.model.selectedThings.compactMap { thing -> NodeRef? in
            if case .element(let ref) = thing { ref } else { nil }
        } == [board.title, board.body])
    }

    @Test func aLoopRoundNothingLetsGoOfWhatWasSelected() {
        let board = Board()
        board.model.selection = .element(board.title)
        board.model.select(enclosedBy: loop(round: CGRect(x: 3000, y: 3000, width: 100, height: 100)))
        #expect(board.model.selection == nil)
    }

    @Test func theSelectionCoversEverythingInIt() throws {
        let board = Board()
        board.model.selection = CanvasSelection([.element(board.title), .element(board.note)])
        let rect = try #require(board.model.selectionViewRect)
        let things = board.canvasFrame(board.title).union(board.canvasFrame(board.note))
        let knob = try #require(board.model.knobViewPoint)
        let reach = AppModel.knobTarget / 2
        #expect(rect == things.union(CGRect(x: knob.x - reach, y: knob.y - reach, width: AppModel.knobTarget, height: AppModel.knobTarget)))
    }

    @Test func tappingWhileAFingerRestsOnSomethingAddsToTheSelection() {
        let board = Board()
        board.model.tool = .select
        board.model.restingFingers = { [CGPoint(x: board.canvasFrame(board.title).midX, y: board.canvasFrame(board.title).midY)] }

        board.model.pick(.element(board.body))
        #expect(board.model.selection == CanvasSelection([.element(board.title), .element(board.body)]))
        board.model.pick(.element(board.note))
        #expect(board.model.selection?.things.count == 3)
        board.model.pick(.element(board.body))
        #expect(board.model.selection == CanvasSelection([.element(board.title), .element(board.note)]))
    }

    @Test func liftingTheFingerThatRestedIsNotATapOfItsOwn() {
        let board = Board()
        board.model.tool = .select
        board.model.restingFingers = { [CGPoint(x: board.canvasFrame(board.title).midX, y: board.canvasFrame(board.title).midY)] }
        board.model.pick(.element(board.body))
        let both = CanvasSelection([.element(board.title), .element(board.body)])

        board.model.restingFingers = { [] }
        board.model.pick(.element(board.title))
        #expect(board.model.selection == both)

        board.model.pick(.element(board.title))
        #expect(board.model.selection == .element(board.body))
    }

    @Test func aFingerRestingOnTheScreenAddsElementsWithoutSelectingTheScreen() throws {
        let board = Board()
        board.model.tool = .select
        board.model.selection = .element(board.title)
        let screen = try #require(board.store.treeScreen(board.screen))
        board.model.restingFingers = { [screen.placement.canvasPoint(for: CGPoint(x: 200, y: 500))] }
        board.model.pick(.element(board.button))
        #expect(board.model.selection == CanvasSelection([.element(board.title), .element(board.button)]))
    }

    @Test func aTapWithNoFingerRestingAddsWhatIsTapped() {
        let board = Board()
        board.model.selection = CanvasSelection([.element(board.title), .element(board.body)])
        board.model.pick(.element(board.note))
        #expect(board.model.selection == .several([.element(board.title), .element(board.body), .element(board.note)]))
    }

    @Test func aFingerRestingOnAPanelIsNotRestingOnTheCanvas() {
        let board = Board()
        board.model.selection = .element(board.title)
        board.model.chromeFrames["format"] = CGRect(x: 480, y: 80, width: 200, height: 200)
        let note = board.canvasFrame(board.note)
        board.model.restingFingers = { [CGPoint(x: note.midX, y: note.midY)] }
        board.model.pick(.element(board.body))
        #expect(board.model.selection == CanvasSelection([.element(board.title), .element(board.body)]))
    }

    @Test func aSettingChangedForSeveralElementsChangesEachThatHasIt() throws {
        let board = Board()
        board.model.selection = CanvasSelection([.element(board.title), .element(board.button), .element(board.note)])
        let red = RGBColor(hex: 0xFF0000)
        board.model.changeNodes(board.model.selectedLeafNodes.map(\.ref.node), where: \.hasFill) { $0.style.tint = red }
        #expect(board.store.node(board.button.node)?.style.tint == red)
        #expect(board.store.node(board.note.node)?.style.tint == red)
        #expect(board.store.node(board.title.node)?.style.tint != red)
    }

    @Test func severalThingsAreLockedCopiedLinedUpAndDeletedTogether() throws {
        let board = Board()
        let selection = try #require(CanvasSelection([.element(board.title), .element(board.note)]))
        board.model.selection = selection

        board.model.setSelectionLocked(true)
        #expect(board.model.isSelectionLocked)
        #expect(board.store.node(board.title.node)?.isLocked == true)
        #expect(board.store.node(board.note.node)?.isLocked == true)
        board.model.deleteSelection()
        #expect(board.store.placed(board.title) != nil, "locked things are not deleted")
        board.model.setSelectionLocked(false)
        #expect(!board.model.isSelectionLocked)

        board.store.align(selection, .left)
        #expect(board.canvasFrame(board.note).minX == board.canvasFrame(board.title).minX)

        board.model.duplicateSelection()
        let copies = try #require(board.model.selection)
        #expect(copies.things.count == 2)
        #expect(copies.things.isDisjoint(with: selection.things))

        board.model.selection = selection
        board.model.deleteSelection()
        #expect(board.store.placed(board.title) == nil)
        #expect(board.store.placed(board.note) == nil)
        #expect(board.model.selection == nil)
    }

    @Test func whatHasGoneIsDroppedFromTheSelection() {
        let board = Board()
        board.model.selection = CanvasSelection([.element(board.title), .element(board.body), .element(board.note)])
        board.store.delete(board.note)
        #expect(board.model.selection == CanvasSelection([.element(board.title), .element(board.body)]))
        board.store.delete(board.body)
        #expect(board.model.selection == .element(board.title))
    }

    @Test func hidingOneOfSeveralLetsGoOfThatOne() {
        let board = Board()
        board.model.selection = CanvasSelection([.element(board.title), .element(board.body)])
        board.model.toggleHidden(board.body)
        #expect(board.model.selection == .element(board.title))
    }

    @Test func aBoxDraggedOutSelectsWhatItHoldsAsItGoes() {
        let board = Board()
        let title = board.canvasFrame(board.title), body = board.canvasFrame(board.body)
        let start = CGPoint(x: title.minX - 8, y: title.minY - 8)
        board.model.boxDragged(from: start, to: CGPoint(x: title.maxX + 8, y: title.maxY + 8))
        #expect(board.model.selection == .element(board.title))
        #expect(board.model.sweep != nil)
        board.model.boxDragged(from: start, to: CGPoint(x: body.maxX + 8, y: body.maxY + 8))
        #expect(board.model.selection == CanvasSelection([.element(board.title), .element(board.body)]))
        board.model.sweepEnded()
        #expect(board.model.sweep == nil)
        #expect(board.model.selection?.things.count == 2)
    }

    @Test func aLoopDrawnWithTheLassoSelectsWhenThePenLifts() {
        let board = Board()
        let area = board.canvasFrame(board.note).insetBy(dx: -10, dy: -10)
        board.model.lassoDrawn(loop(round: area))
        #expect(board.model.sweep != nil)
        #expect(board.model.selection == nil, "nothing is picked until the loop is finished")
        board.model.sweepEnded()
        #expect(board.model.sweep == nil)
        #expect(board.model.selection == .element(board.note))
    }

    @Test func aLoopIsReadWhereTheCanvasHasBeenScrolledAndZoomedTo() {
        let board = Board()
        board.model.viewport = Viewport(offset: CGPoint(x: 200, y: 100), scale: 2)
        let area = board.canvasFrame(board.note).insetBy(dx: -10, dy: -10)
        board.model.lassoDrawn(loop(round: area).map(board.model.viewport.viewPoint(for:)))
        board.model.sweepEnded()
        #expect(board.model.selection == .element(board.note))
    }
}

@MainActor
struct TapToAddTests {
    @Test func tapsAddOneAfterAnother() {
        let board = Board()
        board.model.pick(.element(board.title))
        #expect(board.model.selection == .element(board.title))
        board.model.pick(.element(board.body))
        board.model.pick(.element(board.note))
        #expect(board.model.selection == .several([.element(board.title), .element(board.body), .element(board.note)]))
    }

    @Test func tappingASelectedThingTakesItOut() {
        let board = Board()
        board.model.pick(.element(board.title))
        board.model.pick(.element(board.body))
        board.model.pick(.element(board.note))
        board.model.pick(.element(board.body))
        #expect(board.model.selection == .several([.element(board.title), .element(board.note)]))
        board.model.pick(.element(board.title))
        #expect(board.model.selection == .element(board.note))
    }

    @Test func onlyEmptyCanvasClears() {
        let board = Board()
        board.model.selection = CanvasSelection([.element(board.title), .element(board.body)])
        board.model.pick(nil)
        #expect(board.model.selection == nil)
    }

    @Test func aScreensEmptyAreaClearsASelectionAndOtherwiseSelectsTheScreen() throws {
        let board = Board()
        let clock = TapClock(board.model)
        let screen = try #require(board.store.treeScreen(board.screen))
        let point = screen.placement.canvasPoint(for: CGPoint(x: 200, y: 500))
        board.model.selection = CanvasSelection([.element(board.title), .element(board.body)])

        board.model.canvasTapped(at: point)
        #expect(board.model.selection == nil)
        clock.wait(1000)
        board.model.canvasTapped(at: point)
        #expect(board.model.selection == .screen(board.screen))
        clock.wait(1000)
        board.model.canvasTapped(at: point)
        #expect(board.model.selection == nil)
    }

    @Test func aQuickSecondTapOnAScreenATapPickedKeepsIt() throws {
        let board = Board()
        let clock = TapClock(board.model)
        let point = try #require(board.store.treeScreen(board.screen)).placement.canvasPoint(for: CGPoint(x: 200, y: 500))
        board.model.canvasTapped(at: point)
        #expect(board.model.selection == .screen(board.screen))
        clock.wait(100)
        board.model.canvasTapped(at: point)
        #expect(board.model.selection == .screen(board.screen))
        board.model.tool = .select
        clock.wait(1000)
        board.model.selectionAreaTapped(at: point)
        #expect(board.model.selection == nil)
        clock.wait(100)
        board.model.selectionAreaTapped(at: point)
        #expect(board.model.selection == .screen(board.screen))
        clock.wait(100)
        board.model.selectionAreaTapped(at: point)
        #expect(board.model.selection == .screen(board.screen))
        clock.wait(500)
        board.model.selectionAreaTapped(at: point)
        #expect(board.model.selection == nil)
    }

    @Test func aNearMissKeepsTheSelection() {
        let board = Board()
        let both = CanvasSelection([.element(board.title), .element(board.body)])
        board.model.selection = both
        let title = board.canvasFrame(board.title)
        board.model.canvasTapped(at: CGPoint(x: title.midX, y: title.minY - 4))
        #expect(board.model.selection == both)
    }

    @Test func aTapWithAFingerRestingFollowsTheTapRule() {
        let board = Board()
        board.model.restingFingers = { [CGPoint(x: 1100, y: 700)] }

        board.model.selection = .screen(board.screen)
        board.model.pick(.element(board.button))
        #expect(board.model.selection == .element(board.button))

        board.model.selection = CanvasSelection([.element(board.title), .element(board.body)])
        board.model.pick(nil)
        #expect(board.model.selection == nil)
    }

    @Test func aThingOnASelectedScreenReplacesIt() {
        let board = Board()
        board.model.selection = .screen(board.screen)
        board.model.pick(.element(board.button))
        #expect(board.model.selection == .element(board.button))
    }

    @Test func addingAScreenFoldsItsSelectedElementsIn() {
        let board = Board()
        board.model.selection = CanvasSelection([.element(board.title), .element(board.note)])
        board.model.pick(.screen(board.screen))
        #expect(board.model.selection == .several([.screen(board.screen), .element(board.note)]))
    }

    @Test func aTapOnAScreensNameAddsIt() throws {
        let board = Board()
        board.model.selection = .element(board.note)
        let name = try #require(board.store.labelFrame(ofScreen: board.screen))
        board.model.canvasTapped(at: CGPoint(x: name.midX, y: name.midY))
        #expect(board.model.selection == .several([.screen(board.screen), .element(board.note)]))
    }

    @Test func liftingAFingerThatRestedOnAScreensEmptyAreaKeepsTheSelection() throws {
        let board = Board()
        let resting = try #require(board.store.treeScreen(board.screen)).placement.canvasPoint(for: CGPoint(x: 200, y: 500))
        board.model.restingFingers = { [resting] }
        board.model.pick(.element(board.note))
        let both = CanvasSelection([.screen(board.screen), .element(board.note)])
        #expect(board.model.selection == both)
        board.model.restingFingers = { [] }
        board.model.canvasTapped(at: resting)
        #expect(board.model.selection == both)

        let other = Board()
        other.model.restingFingers = { [resting] }
        other.model.pick(.element(other.title))
        other.model.restingFingers = { [] }
        other.model.canvasTapped(at: resting)
        #expect(other.model.selection == .element(other.title))
    }
}

@Suite("Dragging on the canvas")
@MainActor
struct CanvasDragTests {
    private func move(_ board: Board, _ drags: CanvasDrags, _ ref: NodeRef, by dx: CGFloat, from start: CGPoint, owner: CanvasDrags.Owner) {
        drags.moveNode(ref, by: CGSize(width: dx, height: 0), startingAt: start, owner: owner, model: board.model) { placed in
            drags.moveRule(for: placed, model: board.model)
        }
    }

    @Test func aDragWhoseViewGoesEndsThere() throws {
        let board = Board()
        board.store.updateCanvas { $0.snapsToGuides = false }
        let drags = CanvasDrags()
        let owner = CanvasDrags.Owner()
        let before = board.store.tree
        move(board, drags, board.note, by: 20, from: CGPoint(x: 1, y: 1), owner: owner)
        move(board, drags, board.note, by: 40, from: CGPoint(x: 1, y: 1), owner: owner)
        #expect(board.model.isAdjusting)
        #expect(board.store.isEditing)

        drags.cancel(owner, model: board.model)
        #expect(!board.model.isAdjusting)
        #expect(!board.store.isEditing)
        #expect(!drags.isDragging)
        #expect(drags.elementOrigin == nil)

        board.undo.undo()
        #expect(board.store.tree == before)
    }

    @Test func theDragAfterOneThatWasCancelledMovesFromItsOwnPlace() throws {
        let board = Board()
        board.store.updateCanvas { $0.snapsToGuides = false }
        let drags = CanvasDrags()
        let titleBefore = board.canvasFrame(board.title)
        let first = CanvasDrags.Owner()
        move(board, drags, board.title, by: 20, from: CGPoint(x: 1, y: 1), owner: first)
        drags.cancel(first, model: board.model)

        let noteBefore = board.canvasFrame(board.note)
        let other = CanvasDrags.Owner()
        move(board, drags, board.note, by: 10, from: CGPoint(x: 500, y: 500), owner: other)
        #expect(board.canvasFrame(board.note) == noteBefore.offsetBy(dx: 10, dy: 0))
        drags.dropElement(board.note, findsNewHome: true, owner: other, model: board.model)
        #expect(!board.store.isEditing)

        board.undo.undo()
        #expect(board.canvasFrame(board.note) == noteBefore)
        #expect(board.canvasFrame(board.title) != titleBefore)
        board.undo.undo()
        #expect(board.canvasFrame(board.title) == titleBefore)
    }

    @Test func aSecondFingerDoesNotTakeOverADragUnderWay() throws {
        let board = Board()
        board.store.updateCanvas { $0.snapsToGuides = false }
        let drags = CanvasDrags()
        let (first, second) = (CanvasDrags.Owner(), CanvasDrags.Owner())
        let noteBefore = board.canvasFrame(board.note)
        let titleBefore = board.canvasFrame(board.title)
        let mark = board.store.historyMark
        for step in 1...5 {
            move(board, drags, board.note, by: CGFloat(step) * 4, from: CGPoint(x: 1, y: 1), owner: first)
            move(board, drags, board.title, by: CGFloat(step) * 4, from: CGPoint(x: 600, y: 600), owner: second)
        }
        drags.dropElement(board.title, findsNewHome: true, owner: second, model: board.model)
        #expect(board.store.isEditing)
        drags.dropElement(board.note, findsNewHome: true, owner: first, model: board.model)

        #expect(board.canvasFrame(board.note) == noteBefore.offsetBy(dx: 20, dy: 0))
        #expect(board.canvasFrame(board.title) == titleBefore)
        #expect(board.store.historyMark == mark + 1)
    }

    @Test(arguments: ["lock", "delete", "tool", "close"])
    func aDragLeftLiveIsEnded(by event: String) async throws {
        let board = Board()
        board.store.updateCanvas { $0.snapsToGuides = false }
        board.model.tool = .select
        let drags = CanvasDrags()
        board.model.drags = drags
        move(board, drags, board.note, by: 20, from: CGPoint(x: 1, y: 1), owner: CanvasDrags.Owner())
        #expect(drags.isDragging)

        switch event {
        case "lock": board.store.update(board.note.node) { $0.isLocked = true }
        case "delete": board.store.delete(board.note)
        case "tool": board.model.tool = .draw
        default: board.model.close()
        }
        for _ in 0..<5 { await Task.yield() }

        #expect(!drags.isDragging)
        #expect(!board.model.isAdjusting)
        #expect(!board.store.isEditing)
    }

    @Test func aNewTouchOnTheSameViewIsANewDrag() throws {
        let board = Board()
        board.store.updateCanvas { $0.snapsToGuides = false }
        let drags = CanvasDrags()
        let owner = CanvasDrags.Owner()
        let start = board.canvasFrame(board.note)
        move(board, drags, board.note, by: 20, from: CGPoint(x: 1, y: 1), owner: owner)
        move(board, drags, board.note, by: 5, from: CGPoint(x: 9, y: 9), owner: owner)
        #expect(board.canvasFrame(board.note) == start.offsetBy(dx: 25, dy: 0))
    }

    @Test func aDragsRuleDoesNotDependOnWhereTheCanvasHasScrolled() throws {
        let board = Board()
        let drags = CanvasDrags()
        let placed = try #require(board.store.placed(board.note))
        let redrawn = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = drags.moveRule(for: placed, model: board.model)
        } onChange: {
            redrawn.withLock { $0 = true }
        }
        board.model.scrollOffset = CGPoint(x: 300, y: 120)
        #expect(!redrawn.withLock { $0 })
    }
}

@Suite("The Pencil on controls over the canvas")
@MainActor
struct PencilOnChromeTests {
    @Test func aTouchInASheetOrPopoverIsNotOnTheCanvas() async throws {
        let window = try await testWindow(frame: CGRect(x: 0, y: 0, width: 1000, height: 800))
        let canvasRoot = UIView(frame: window.bounds)
        let container = UIView(frame: canvasRoot.bounds)
        let overlay = UIView(frame: CGRect(x: 10, y: 10, width: 50, height: 50))
        canvasRoot.addSubview(container)
        canvasRoot.addSubview(overlay)
        window.addSubview(canvasRoot)
        let sheetRoot = UIView(frame: CGRect(x: 0, y: 400, width: 1000, height: 400))
        let field = UIView(frame: CGRect(x: 20, y: 20, width: 200, height: 40))
        sheetRoot.addSubview(field)
        window.addSubview(sheetRoot)

        #expect(InkCanvas.Coordinator.isInAnotherPresentation(field, than: container))
        #expect(!InkCanvas.Coordinator.isInAnotherPresentation(overlay, than: container))
        #expect(!InkCanvas.Coordinator.isInAnotherPresentation(container, than: container))
        #expect(!InkCanvas.Coordinator.isInAnotherPresentation(nil, than: container))
    }

    @Test func thePencilInASheetOverTheSelectionKeepsIt() throws {
        try withOwnSettings { settings in
            let board = Board(settings: settings)
            board.model.tool = .draw
            board.model.selection = .element(board.note)
            let point = try #require(board.model.selectionViewRect).center

            board.model.pencilTouched(at: point, elsewhere: true)
            #expect(board.model.selection == .element(board.note))

            board.model.pencilTouched(at: point)
            #expect(board.model.selection == nil)
        }
    }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}
