import CoreGraphics
import Foundation
@testable import Layer
import Testing

@MainActor
private func makeModel(_ tree: TreeContent) -> (model: AppModel, undo: UndoManager) {
    var tree = tree
    TreeRules.apply(to: &tree, after: nil)
    let model = AppModel(document: LayerDocument(file: DesignFile(content: tree)))
    let undo = UndoManager()
    undo.groupsByEvent = false
    model.store.undoManager = undo
    return (model, undo)
}

private func text(_ x: CGFloat, _ y: CGFloat, width: CGFloat = 60, height: CGFloat = 24) -> LayerNode {
    var node = LayerNode(kind: .text)
    node.frame = CGRect(x: x, y: y, width: width, height: height)
    node.content.text = "Text"
    return node
}

private func square(_ x: CGFloat, _ y: CGFloat) -> LayerNode {
    var node = LayerNode(kind: .shape)
    node.content.shape = .rectangle
    node.frame = CGRect(x: x, y: y, width: 50, height: 50)
    return node
}

private func container(_ kind: ElementKind = .group, _ layout: LayerNode.Layout? = nil, frame: CGRect,
                       _ children: [LayerNode]) -> LayerNode {
    var node = LayerNode(kind: kind)
    node.layout = layout
    node.frame = frame
    node.children = children
    return node
}

private func screen(_ children: [LayerNode]) -> TreeScreen {
    var screen = TreeScreen(name: "Screen", origin: .zero, scale: 1, deviceID: nil)
    screen.root.children = children
    return screen
}

private func design(_ screens: [TreeScreen], canvas: [LayerNode] = []) -> TreeContent {
    var content = TreeContent()
    content.screens = screens
    content.canvas = canvas
    return content
}

private let rhythm = DesignTokens.standard.rhythm

@MainActor
private struct AlignSubject {
    let name: String
    let id: UUID
    let expect: @MainActor (DesignStore, ElementLayout.Alignment, TreeContent, String) -> Void
    var isNotTaken: @MainActor (ElementLayout.Alignment) -> Bool = { _ in false }

    nonisolated private static let across: [ElementLayout.Alignment: LayerNode.Edge3] = [.left: .start, .centerX: .center, .right: .end]
    nonisolated private static let down: [ElementLayout.Alignment: LayerNode.Edge3] = [.top: .start, .centerY: .center, .bottom: .end]

    static func laidOut(_ name: String, _ id: UUID, in parent: UUID,
                        _ aligned: @escaping @MainActor (ElementLayout.Alignment) -> LayerNode.Layout?) -> AlignSubject {
        AlignSubject(name: name, id: id, expect: { store, alignment, before, what in
            guard let layout = aligned(alignment) else {
                #expect(store.tree == before, "\(what): nothing changes")
                return
            }
            #expect(store.node(parent)?.resolvedLayout == layout, "\(what)")
            #expect(store.node(parent)?.children.contains { $0.id == id } == true, "\(what): it stays in its parent")
        }, isNotTaken: { aligned($0) == nil })
    }

    static func inARow(_ name: String, _ id: UUID, in row: UUID, _ stack: LayerNode.Stack) -> AlignSubject {
        laidOut(name, id, in: row) { alignment in
            down[alignment].map { edge in var aligned = stack; aligned.alignment = .init(edge); return .stack(aligned) }
        }
    }

    static func inAColumn(_ name: String, _ id: UUID, in column: UUID, _ stack: LayerNode.Stack) -> AlignSubject {
        laidOut(name, id, in: column) { alignment in
            across[alignment].map { edge in var aligned = stack; aligned.alignment = .init(edge); return .stack(aligned) }
        }
    }

    nonisolated static func both(_ alignment: LayerNode.Alignment, _ button: ElementLayout.Alignment) -> LayerNode.Alignment {
        LayerNode.Alignment(horizontal: across[button] ?? alignment.horizontal, vertical: down[button] ?? alignment.vertical)
    }

    static func onItsScreen(_ name: String, _ id: UUID) -> AlignSubject {
        AlignSubject(name: name, id: id, expect: { store, alignment, _, what in
            guard let seen = store.index[id]?.hostShape.bounds else {
                Issue.record("\(what): it has gone")
                return
            }
            let lined = switch alignment {
            case .left: abs(seen.minX) <= 0.5
            case .centerX: abs(seen.midX - 196.5) <= 0.5
            case .right: abs(seen.maxX - 393) <= 0.5
            case .top: abs(seen.minY) <= 0.5
            case .centerY: abs(seen.midY - 426) <= 0.5
            case .bottom: abs(seen.maxY - 852) <= 0.5
            }
            #expect(lined, "\(what): \(seen)")
        })
    }

    static func offScreen(_ name: String, _ id: UUID) -> AlignSubject {
        AlignSubject(name: name, id: id, expect: { store, _, before, what in
            #expect(store.tree == before, "\(what): nothing changes")
        })
    }
}

@MainActor
private struct AlignFixture {
    let tree: TreeContent
    let subjects: [AlignSubject]
    let pairs: [(name: String, ids: [UUID])]
    let rowChild, card, inCard, loose: UUID

    init() {
        let row = LayerNode.Stack(axis: .horizontal, spacing: 8), column = LayerNode.Stack(axis: .vertical, spacing: 8)
        let grid = LayerNode.Grid(columns: 2, columnSpacing: 8, rowSpacing: 8), overlay = LayerNode.Alignment()
        let root = LayerNode.Stack(axis: .vertical, spacing: 24)

        let rowA = text(0, 0), rowB = text(0, 0, height: 40)
        let rowNode = container(.group, .stack(row), frame: CGRect(x: 20, y: 100, width: 128, height: 40), [rowA, rowB])
        let columnA = text(0, 0), columnB = text(0, 0, width: 100)
        let columnNode = container(.group, .stack(column), frame: CGRect(x: 20, y: 200, width: 100, height: 56),
                                   [columnA, columnB])
        let gridA = text(0, 0), gridB = text(0, 0, width: 100, height: 40), gridC = text(0, 0)
        let gridNode = container(.group, .grid(grid), frame: CGRect(x: 20, y: 320, width: 208, height: 72), [gridA, gridB, gridC])
        let back = text(0, 0, width: 120, height: 60), front = text(0, 0)
        let overlayNode = container(.group, .overlay(overlay), frame: CGRect(x: 20, y: 440, width: 120, height: 60), [back, front])
        let inCard = text(16, 16)
        let card = container(.card, frame: CGRect(x: 20, y: 540, width: 200, height: 100), [inCard])
        let loose = text(20, 700)
        var free = screen([rowNode, columnNode, gridNode, overlayNode, card, loose])
        free.name = "Free"

        let rootA = text(0, 0), rootB = text(0, 0, width: 200)
        var laidOut = TreeScreen(name: "Column", origin: CGPoint(x: 453, y: 0), scale: 1, deviceID: nil)
        laidOut.root.layout = .stack(root)
        laidOut.root.children = [rootA, rootB]

        let canvasA = text(0, 0), canvasB = text(0, 0, height: 40)
        let canvasRow = container(.group, .stack(row), frame: CGRect(x: 1000, y: 100, width: 128, height: 40), [canvasA, canvasB])
        var note = LayerNode(kind: .stickyNote)
        note.frame = CGRect(x: 1000, y: 300, width: 150, height: 150)
        note.content.text = "Idea"

        tree = design([free, laidOut], canvas: [canvasRow, note])
        subjects = [
            .inARow("a row's child", rowA.id, in: rowNode.id, row),
            .inAColumn("a column's child", columnA.id, in: columnNode.id, column),
            .laidOut("a grid's child", gridB.id, in: gridNode.id) { button in
                var aligned = grid
                aligned.alignment = AlignSubject.both(grid.alignment, button)
                return .grid(aligned)
            },
            .laidOut("an overlay's child", front.id, in: overlayNode.id) { .overlay(AlignSubject.both(overlay, $0)) },
            .inAColumn("a laid-out screen root's child", rootA.id, in: laidOut.root.id, root),
            .inARow("a row's child on the open canvas", canvasA.id, in: canvasRow.id, row),
            .onItsScreen("a free card's child", inCard.id),
            .onItsScreen("a thing on a free root", loose.id),
            .offScreen("a sticky note on the open canvas", note.id),
        ]
        pairs = [
            ("a row's children", [rowA.id, rowB.id]),
            ("a column's children", [columnA.id, columnB.id]),
            ("a grid's children", [gridA.id, gridC.id]),
            ("an overlay's children", [back.id, front.id]),
            ("a laid-out screen root's children", [rootA.id, rootB.id]),
            ("a canvas row's children", [canvasA.id, canvasB.id]),
            ("a free thing and a row's child", [loose.id, rowB.id]),
            ("a row's child and a column's", [rowA.id, columnA.id]),
        ]
        rowChild = rowA.id
        self.card = card.id
        self.inCard = inCard.id
        self.loose = loose.id
    }
}

@MainActor
private struct AlignSurfaces {
    @MainActor
    struct App {
        let model: AppModel
        let undo: UndoManager
        var store: DesignStore { model.store }
    }

    let panel: App
    let voice: App
    let siri: App
    let handles: VoiceHandles
    let box: VoiceToolbox

    var apps: [App] { [panel, voice, siri] }

    init(_ tree: TreeContent, prepare: (DesignStore) -> Void = { _ in }) {
        func app() -> App {
            let (model, undo) = makeModel(tree)
            prepare(model.store)
            undo.removeAllActions()
            return App(model: model, undo: undo)
        }
        panel = app()
        voice = app()
        siri = app()
        handles = VoiceHandles()
        _ = CanvasPicture.capture(from: voice.model, handles: handles)
        box = VoiceToolbox(model: voice.model, handles: handles)
    }

    static func spoken(_ alignment: ElementLayout.Alignment) -> String {
        switch alignment {
        case .left: "left"
        case .centerX: "centre"
        case .right: "right"
        case .top: "top"
        case .centerY: "vertical centre"
        case .bottom: "bottom"
        }
    }

    func alignOnThePanel(_ id: UUID, _ alignment: ElementLayout.Alignment) -> Bool {
        panel.model.selection = panel.store.ref(of: id).map(CanvasSelection.element)
        let isOn = panel.model.canLineUpSelection(alignment)
        panel.model.lineUpSelection(alignment)
        return isOn
    }

    func alignByVoice(_ id: UUID, _ alignment: ElementLayout.Alignment) -> String {
        box.alignElement(element: handles.handle(forNode: id), alignment: Self.spoken(alignment))
    }

    func alignBySiri(_ id: UUID, _ alignment: ElementLayout.Alignment) -> LayerIntentError? {
        guard let ref = siri.store.ref(of: id) else { return .elementNotFound }
        do {
            try AlignElementIntent.align(ref, in: siri.model, alignment, undoManager: nil)
            return nil
        } catch let error as LayerIntentError {
            return error
        } catch {
            Issue.record("Siri's Align threw \(error)")
            return nil
        }
    }

    func said(_ error: LayerIntentError?) -> String? {
        error.map { String(localized: $0.localizedStringResource) }
    }

    func isAlignmentNotTaken(_ error: LayerIntentError?) -> Bool {
        if case .alignmentNotTaken? = error { true } else { false }
    }

    func expectOneStepEach(back before: TreeContent, _ what: String) {
        for (name, app) in [("panel", panel), ("voice", voice), ("Siri", siri)] {
            guard app.store.tree != before else {
                #expect(!app.undo.canUndo, "\(what): \(name) made a step that changed nothing")
                continue
            }
            app.undo.undo()
            #expect(app.store.tree == before, "\(what): \(name)'s undo")
            #expect(!app.undo.canUndo, "\(what): \(name)'s one step")
        }
    }
}

private extension DesignStore {
    func selection(of ids: [UUID]) throws -> CanvasSelection {
        try #require(CanvasSelection(ids.compactMap(ref(of:)).map(CanvasSelection.element)))
    }

    func canvasCentre(of id: UUID) throws -> CGPoint {
        try #require(placed(id)).canvasShape.centre
    }
}

@Suite("Group as")
@MainActor
struct GroupAsTests {
    @Test func groupAsRowSortsByXFixesSizesAndKeepsTheFirstInPlace() throws {
        let right = text(200, 100), left = text(20, 100), middle = text(110, 100)
        let (model, _) = makeModel(design([screen([right, left, middle])]))
        let store = model.store

        let made = try #require(store.group(store.selection(of: [right.id, left.id, middle.id]), as: .row))

        let row = try #require(store.node(made.node))
        #expect(row.kind == .group)
        #expect(row.width.mode == .fit && row.height.mode == .fit)
        #expect(row.children.map(\.id) == [left.id, middle.id, right.id])
        for child in row.children {
            #expect(child.width.mode == .fixed && child.height.mode == .fixed)
            #expect(child.frame.size == CGSize(width: 60, height: 24))
        }
        #expect(TreeEdit.nearestStep(30, in: rhythm) == 32)
        #expect(row.resolvedLayout == .stack(LayerNode.Stack(axis: .horizontal, spacing: 32, alignment: .start)))
        #expect(store.placed(left.id)?.frame == CGRect(x: 20, y: 100, width: 60, height: 24))
    }

    @Test func groupAsColumnReadsTopToBottom() throws {
        let low = text(20, 300, width: 60), high = text(20, 100, width: 80), middle = text(20, 200, width: 100)
        let (model, _) = makeModel(design([screen([low, high, middle])]))
        let store = model.store

        let made = try #require(store.group(store.selection(of: [low.id, high.id, middle.id]), as: .column))

        let column = try #require(store.node(made.node))
        #expect(column.children.map(\.id) == [high.id, middle.id, low.id])
        #expect(column.resolvedLayout == .stack(LayerNode.Stack(axis: .vertical, spacing: 32, alignment: .start)))
        #expect(store.placed(high.id)?.frame == CGRect(x: 20, y: 100, width: 80, height: 24))

        let centred = [text(40, 0, width: 60), text(20, 50, width: 100)]
        #expect(TreeEdit.groupedLayout(of: centred, as: .column, rhythm: rhythm)
            == .stack(LayerNode.Stack(axis: .vertical, spacing: 24, alignment: .center)))
        let ending = [text(40, 0, width: 60), text(0, 50, width: 100)]
        #expect(TreeEdit.groupedLayout(of: ending, as: .column, rhythm: rhythm)
            == .stack(LayerNode.Stack(axis: .vertical, spacing: 24, alignment: .end)))
    }

    @Test func groupAsGridTakesItsColumnsFromTheFirstRow() throws {
        let a = square(100, 0), b = square(0, 0), c = square(100, 60), d = square(0, 60)
        let (model, _) = makeModel(design([screen([a, b, c, d])]))
        let store = model.store

        let made = try #require(store.group(store.selection(of: [a.id, b.id, c.id, d.id]), as: .grid))

        let grid = try #require(store.node(made.node))
        #expect(grid.children.map(\.id) == [b.id, a.id, d.id, c.id])
        guard case .grid(let layout) = grid.resolvedLayout else {
            Issue.record("Grouped as a grid, it is \(grid.resolvedLayout)")
            return
        }
        #expect(layout.columns == 2)
        #expect(layout.columnSpacing == 32)
        #expect(layout.rowSpacing == 8)
        #expect(store.placed(b.id)?.frame == CGRect(x: 0, y: 0, width: 50, height: 50))

        let threeAndOne = [square(100, 0), square(0, 0), square(200, 0), square(0, 60)]
        guard case .grid(let wider) = TreeEdit.groupedLayout(of: threeAndOne, as: .grid, rhythm: rhythm) else {
            Issue.record("Not a grid")
            return
        }
        #expect(wider.columns == 3)
    }

    @Test func groupAsCardIsAColumnUnlessTheyShareARow() throws {
        let top = text(20, 100), bottom = text(20, 200)
        let (model, _) = makeModel(design([screen([top, bottom])]))
        let store = model.store

        let made = try #require(store.group(store.selection(of: [top.id, bottom.id]), as: .card))

        let card = try #require(store.node(made.node))
        #expect(card.kind == .card)
        guard case .stack(let stack) = card.resolvedLayout else {
            Issue.record("A card of two holds a \(card.resolvedLayout)")
            return
        }
        #expect(stack.axis == .vertical)
        #expect(card.padding == LayerNode.Padding(all: 16))
        #expect(card.width.mode == .fit && card.height.mode == .fit)
        #expect(store.placed(top.id)?.frame == CGRect(x: 20, y: 100, width: 60, height: 24))

        let beside = [text(20, 100), text(120, 100)]
        guard case .stack(let across) = TreeEdit.groupedLayout(of: beside, as: .card, rhythm: rhythm) else {
            Issue.record("Not a stack")
            return
        }
        #expect(across.axis == .horizontal)
    }

    @Test func theFirstInReadingOrderKeepsItsPlaceWhereTheOthersMove() throws {
        let first = text(120, 100), second = text(20, 200)
        let (model, _) = makeModel(design([screen([second, first])]))
        let store = model.store

        _ = try #require(store.group(store.selection(of: [first.id, second.id]), as: .column))

        #expect(store.placed(first.id)?.frame == CGRect(x: 120, y: 100, width: 60, height: 24))
        #expect(store.placed(second.id)?.frame == CGRect(x: 120, y: 156, width: 60, height: 24))

        var high = text(60, 50), low = text(10, 100)
        high.scale = 2
        low.scale = 2
        let (canvas, _) = makeModel(design([], canvas: [low, high]))
        let corner = try #require(canvas.store.placed(high.id)).canvasShape.rect.origin

        _ = try #require(canvas.store.group(canvas.store.selection(of: [high.id, low.id]), as: .column))

        #expect(try #require(canvas.store.placed(high.id)).canvasShape.rect.origin == corner)
    }

    @Test func onTheOpenCanvasTheNumbersAreWorkedOutAtTheFrontOnesScale() throws {
        var back = text(0, 0, width: 100, height: 100), front = text(100, 12, width: 26, height: 26)
        back.scale = 1
        front.scale = 2
        let (model, _) = makeModel(design([], canvas: [back, front]))
        let store = model.store
        let line = try store.canvasCentre(of: back.id).y
        #expect(try store.canvasCentre(of: front.id).y == line)

        let made = try #require(store.group(store.selection(of: [back.id, front.id]), as: .row))

        let row = try #require(store.node(made.node))
        #expect(row.resolvedLayout == .stack(LayerNode.Stack(axis: .horizontal, spacing: 32, alignment: .center)))
        #expect(try #require(store.placed(back.id)).canvasShape.rect.origin == .zero)
        #expect(try store.canvasCentre(of: front.id).y == line)
    }

    @Test func theGroupButtonOffersWhatCanBeGrouped() throws {
        let a = text(0, 0), b = text(100, 0)
        let g = container(frame: CGRect(x: 20, y: 100, width: 160, height: 24), [a, b])
        var locked = text(120, 300)
        locked.isLocked = true
        let loose = text(20, 300), other = text(20, 400)
        var ink = LayerNode(kind: .drawing)
        ink.frame = CGRect(x: 600, y: 0, width: 40, height: 40)
        let note = text(700, 0)
        let (model, _) = makeModel(design([screen([g, loose, locked, other])], canvas: [ink, note]))
        let store = model.store
        func offered(_ ids: [UUID]) throws -> [GroupShape] {
            model.selection = try store.selection(of: ids)
            return model.groupShapesOffered
        }

        #expect(try offered([loose.id, other.id]) == GroupShape.allCases)
        #expect(try offered([a.id, b.id]) == [.row, .column, .grid, .card])
        #expect(try offered([locked.id, loose.id]) == [.card])
        #expect(try offered([ink.id, note.id]) == [.card])
        #expect(try offered([loose.id]) == [.card])
        model.selection = nil
        #expect(model.groupShapesOffered.isEmpty)

        model.selection = try store.selection(of: [loose.id])
        model.groupSelection(as: .card)
        #expect(model.selectedNode?.node.kind == .card)
        #expect(model.selectedNode?.node.children.map(\.id) == [loose.id])
    }

    @Test func aCardCanHoldOneThingAndTheOthersNeedTwo() throws {
        let one = text(20, 100)
        let (model, _) = makeModel(design([screen([one])]))
        let store = model.store
        let selection = try store.selection(of: [one.id])
        model.selection = selection

        #expect(store.canGroup(selection, as: .card))
        #expect(model.canGroupSelection(as: .card))
        for shape in [GroupShape.group, .row, .column, .grid] {
            #expect(!store.canGroup(selection, as: shape))
            #expect(!model.canGroupSelection(as: shape))
        }

        model.groupSelection(as: .card)

        let card = try #require(model.selectedNode)
        #expect(card.node.kind == .card)
        #expect(card.node.children.map(\.id) == [one.id])
    }

    @Test func thingsInDifferentContainersCantBeGrouped() throws {
        let loose = text(20, 100), held = text(16, 16)
        let card = container(.card, frame: CGRect(x: 20, y: 300, width: 92, height: 56), [held])
        let (model, _) = makeModel(design([screen([loose, card])]))
        let store = model.store
        let selection = try store.selection(of: [loose.id, held.id])

        for shape in GroupShape.allCases {
            #expect(!store.canGroup(selection, as: shape))
        }
    }

    @Test func allOfAFreeGroupIsRefusedOnlyAsAGroup() throws {
        let a = text(0, 0), b = text(100, 0)
        let g = container(frame: CGRect(x: 20, y: 100, width: 160, height: 24), [a, b])
        let (model, _) = makeModel(design([screen([g])]))
        let store = model.store
        let both = try store.selection(of: [a.id, b.id])

        #expect(!store.canGroup(both, as: .group))
        #expect(store.canGroup(both, as: .row))
        for shape in [GroupShape.column, .grid, .card] {
            #expect(store.canGroup(both, as: shape))
        }
    }

    @Test func groupingIsOneUndoStep() throws {
        let first = text(120, 100), second = text(20, 200)
        let (model, undo) = makeModel(design([screen([first, second])]))
        let store = model.store
        let before = store.tree

        _ = try #require(store.group(store.selection(of: [first.id, second.id]), as: .column))
        #expect(store.tree != before)
        undo.undo()

        #expect(store.tree == before)
        #expect(!undo.canUndo)
    }

    @Test func groupingPastTheStoresLimitsIsOff() throws {
        let a = text(0, 0), b = text(100, 0)
        var nested = container(.card, frame: CGRect(x: 0, y: 0, width: 300, height: 300), [a, b])
        for _ in 1..<30 { nested = container(.card, frame: CGRect(x: 0, y: 0, width: 300, height: 300), [nested]) }
        let roomy = makeModel(design([screen([nested])])).model.store
        #expect(roomy.index[a.id]?.depth == 31)
        #expect(roomy.canGroup(try roomy.selection(of: [a.id, b.id]), as: .row))

        nested = container(.card, frame: CGRect(x: 0, y: 0, width: 300, height: 300), [nested])
        let (model, _) = makeModel(design([screen([nested])]))
        let store = model.store
        #expect(store.index[a.id]?.depth == 32)
        let selection = try store.selection(of: [a.id, b.id])
        let before = store.tree

        for shape in GroupShape.allCases {
            #expect(!store.canGroup(selection, as: shape))
            #expect(store.group(selection, as: shape) == nil)
        }
        #expect(store.tree == before)

        let many = (0..<4_999).map { text(CGFloat($0 % 50) * 8, CGFloat($0 / 50) * 8, width: 4, height: 4) }
        let full = makeModel(design([screen(many)])).model.store
        #expect(full.index.count == TreeRules.maximumNodes)
        let two = try full.selection(of: [many[0].id, many[1].id])
        for shape in GroupShape.allCases {
            #expect(!full.canGroup(two, as: shape))
        }
    }

    @Test func lineUpInAColumnEditsItsAlignment() throws {
        let narrow = text(0, 0, width: 60), wide = text(0, 0, width: 100)
        let column = container(.group, .stack(LayerNode.Stack(axis: .vertical, spacing: 8)),
                               frame: CGRect(x: 20, y: 100, width: 100, height: 56), [narrow, wide])
        let (model, undo) = makeModel(design([screen([column])]))
        let store = model.store
        model.selection = try store.selection(of: [narrow.id])
        #expect(model.isSelectionLaidOut)

        #expect(model.canLineUpSelection(.centerX))
        model.lineUpSelection(.centerX)

        #expect(store.node(column.id)?.resolvedLayout == .stack(LayerNode.Stack(axis: .vertical, spacing: 8, alignment: .center)))
        undo.undo()
        #expect(store.node(column.id)?.resolvedLayout == .stack(LayerNode.Stack(axis: .vertical, spacing: 8, alignment: .start)))
        #expect(!undo.canUndo)

        let before = store.tree
        #expect(!model.canLineUpSelection(.top))
        model.lineUpSelection(.top)
        #expect(store.tree == before)
    }

    @Test func lineUpInAFreeParentIsTodaysAlign() throws {
        let a = text(20, 100), b = text(60, 200, width: 100)
        let tree = design([screen([a, b])])
        let (aligned, _) = makeModel(tree), (linedUp, _) = makeModel(tree)
        let selection = try aligned.store.selection(of: [a.id, b.id])
        aligned.selection = selection
        linedUp.selection = selection
        #expect(!linedUp.isSelectionLaidOut)
        #expect(linedUp.canLineUpSelection(.left))

        aligned.store.align(selection, .left)
        linedUp.lineUpSelection(.left)

        #expect(linedUp.store.node(b.id)?.frame.minX == 20)
        #expect(linedUp.store.tree == aligned.store.tree)
    }

    @Test func lineUpAcrossParentsMovesOnlyWhatIsInAFreeParent() throws {
        let held = text(0, 0), beside = text(0, 0)
        let row = container(.group, .stack(LayerNode.Stack(axis: .horizontal, spacing: 8)),
                            frame: CGRect(x: 20, y: 100, width: 128, height: 24), [held, beside])
        let wide = text(60, 300, width: 100)
        let (model, _) = makeModel(design([screen([row, wide])]))
        let store = model.store
        let place = try #require(store.placed(held.id)).frame
        model.selection = try store.selection(of: [held.id, wide.id])
        #expect(!model.isSelectionLaidOut)
        #expect(model.canLineUpSelection(.centerX))

        model.lineUpSelection(.centerX)

        #expect(store.parent(of: held.id) == .node(row.id))
        #expect(store.placed(held.id)?.frame == place)
        #expect(store.placed(wide.id)?.frame.minX == 40)

        let first = text(20, 200), middle = text(0, 0), third = text(220, 300), last = text(400, 400), alone = text(0, 0)
        let holding = container(.group, .stack(LayerNode.Stack(axis: .horizontal, spacing: 8)),
                                frame: CGRect(x: 150, y: 100, width: 60, height: 24), [middle])
        let another = container(.group, .stack(LayerNode.Stack(axis: .horizontal, spacing: 8)),
                                frame: CGRect(x: 20, y: 500, width: 60, height: 24), [alone])
        let (spread, _) = makeModel(design([screen([first, holding, third, last, another])]))
        let spreadStore = spread.store
        let middlePlace = try #require(spreadStore.placed(middle.id)).frame
        spread.selection = try spreadStore.selection(of: [first.id, middle.id, third.id, last.id])
        #expect(spread.canLineUpSelection(.horizontal))

        spread.lineUpSelection(.horizontal)

        #expect(spreadStore.parent(of: middle.id) == .node(holding.id))
        #expect(spreadStore.placed(middle.id)?.frame == middlePlace)
        #expect(spreadStore.placed(third.id)?.frame.minX == 273)
        #expect(spreadStore.placed(first.id)?.frame.minX == 20)
        #expect(spreadStore.placed(last.id)?.frame.minX == 400)

        spread.selection = try spreadStore.selection(of: [middle.id, alone.id])
        #expect(!spread.canLineUpSelection(.left))
        let before = spreadStore.tree
        spread.lineUpSelection(.left)
        #expect(spreadStore.tree == before)
    }

    @Test func groupingAndLiningUpWorkOnTheTree() throws {
        let narrow = text(0, 0, width: 60), wide = text(0, 0, width: 100)
        let column = container(.group, .stack(LayerNode.Stack(axis: .vertical, spacing: 8)),
                               frame: CGRect(x: 20, y: 100, width: 100, height: 56), [narrow, wide])
        let a = text(20, 300), b = text(120, 300)
        let (model, _) = makeModel(design([screen([column, a, b])]))
        let store = model.store
        let inColumn = try store.selection(of: [narrow.id]), loose = try store.selection(of: [a.id, b.id])

        model.selection = inColumn
        #expect(model.isSelectionLaidOut)
        #expect(ElementLayout.Alignment.allCases.filter(model.canLineUpSelection) == [.left, .centerX, .right])
        model.lineUpSelection(.centerX)
        model.selection = loose
        #expect(!model.isSelectionLaidOut)
        #expect(GroupShape.allCases.allSatisfy(model.canGroupSelection(as:)))
        model.groupSelection(as: .row)
        #expect(model.selectedNode?.node.children.map(\.id) == [a.id, b.id])
    }

    @Test func arrangeIsOffForARowsChildAndOnInAnOverlay() throws {
        let first = text(0, 0), middle = text(0, 0), last = text(0, 0)
        let row = container(.group, .stack(LayerNode.Stack(axis: .horizontal, spacing: 8)),
                            frame: CGRect(x: 20, y: 100, width: 200, height: 24), [first, middle, last])
        let back = text(0, 0), front = text(0, 0)
        let overlay = container(.group, .overlay(LayerNode.Alignment()), frame: CGRect(x: 20, y: 300, width: 60, height: 24),
                                [back, front])
        let (model, _) = makeModel(design([screen([row, overlay])]))

        model.selection = try model.store.selection(of: [middle.id])
        #expect(!model.canArrangeSelection(.forward))

        model.selection = try model.store.selection(of: [back.id])
        #expect(model.canArrangeSelection(.forward))
    }

    @Test(arguments: ElementLayout.Alignment.allCases)
    func oneThingIsAlignedAlikeOnEverySurface(_ alignment: ElementLayout.Alignment) throws {
        let fixture = AlignFixture()
        for subject in fixture.subjects {
            let surfaces = AlignSurfaces(fixture.tree)
            let before = surfaces.panel.store.tree
            #expect(surfaces.voice.store.tree == before && surfaces.siri.store.tree == before)
            let what = "\(subject.name), \(alignment)"

            let isOn = surfaces.alignOnThePanel(subject.id, alignment)
            let line = surfaces.alignByVoice(subject.id, alignment)
            let error = surfaces.alignBySiri(subject.id, alignment)

            let after = surfaces.panel.store.tree
            #expect(surfaces.voice.store.tree == after, "\(what): voice said “\(line)”")
            #expect(surfaces.siri.store.tree == after, "\(what): Siri said \(surfaces.said(error) ?? "nothing")")
            #expect(surfaces.box.lastFailed == !isOn, "\(what): voice said “\(line)”")
            #expect((error == nil) == isOn, "\(what): Siri said \(surfaces.said(error) ?? "nothing")")
            if isOn { #expect(line.hasPrefix("Aligned "), "\(what): voice said “\(line)”") }
            if subject.isNotTaken(alignment) {
                #expect(!isOn, "\(what)")
                #expect(surfaces.isAlignmentNotTaken(error), "\(what): Siri said \(surfaces.said(error) ?? "nothing")")
            }
            subject.expect(surfaces.panel.store, alignment, before, what)
            surfaces.expectOneStepEach(back: before, what)
        }
    }

    @Test(arguments: ElementLayout.Alignment.allCases)
    func severalThingsAreAlignedAlikeByThePopoverAndVoice(_ alignment: ElementLayout.Alignment) throws {
        let fixture = AlignFixture()
        for pair in fixture.pairs {
            let surfaces = AlignSurfaces(fixture.tree)
            let before = surfaces.panel.store.tree
            let what = "\(pair.name), \(alignment)"

            surfaces.panel.model.selection = try surfaces.panel.store.selection(of: pair.ids)
            let isOn = surfaces.panel.model.canLineUpSelection(alignment)
            surfaces.panel.model.lineUpSelection(alignment)
            let named = pair.ids.map { surfaces.handles.handle(forNode: $0) }.joined(separator: ", ")
            let line = surfaces.box.alignElement(element: named, alignment: AlignSurfaces.spoken(alignment))

            #expect(surfaces.voice.store.tree == surfaces.panel.store.tree, "\(what): voice said “\(line)”")
            #expect(surfaces.box.lastFailed == !isOn, "\(what): voice said “\(line)”")
            surfaces.expectOneStepEach(back: before, what)
        }
    }

    @Test(arguments: ElementLayout.Alignment.allCases)
    func aLockedThingIsRefusedOnEverySurface(_ alignment: ElementLayout.Alignment) throws {
        let fixture = AlignFixture()
        for (name, id, locking) in [("a row's child", fixture.rowChild, fixture.rowChild),
                                    ("a thing in a locked card", fixture.inCard, fixture.card),
                                    ("a thing on a free root", fixture.loose, fixture.loose)] {
            let surfaces = AlignSurfaces(fixture.tree) { store in store.update(locking) { $0.isLocked = true } }
            let before = surfaces.panel.store.tree
            let what = "\(name), \(alignment)"

            #expect(!surfaces.alignOnThePanel(id, alignment), "\(what)")
            #expect(surfaces.alignByVoice(id, alignment) == "\(surfaces.handles.handle(forNode: id)) is locked.", "\(what)")
            #expect(surfaces.said(surfaces.alignBySiri(id, alignment)) == "That's locked. Unlock it in Layer first.", "\(what)")
            for app in surfaces.apps {
                #expect(app.store.tree == before, "\(what)")
                #expect(!app.undo.canUndo, "\(what)")
            }
        }
    }

    @Test func ungroupingATurnedCardFromThePopoverKeepsPlaces() throws {
        let a = text(0, 0), b = text(0, 0)
        var card = container(.card, .stack(LayerNode.Stack(axis: .vertical, spacing: 16)),
                             frame: CGRect(x: 100, y: 200, width: 92, height: 96), [a, b])
        card.padding = LayerNode.Padding(all: 16)
        card.rotation = 90
        let (model, _) = makeModel(design([screen([card])]))
        let store = model.store
        let centres = try [a.id, b.id].map { try store.canvasCentre(of: $0) }
        model.selection = try store.selection(of: [card.id])
        #expect(model.canUngroupSelection)

        model.ungroupSelection()

        #expect(store.node(card.id) == nil)
        for (id, centre) in zip([a.id, b.id], centres) {
            let now = try store.canvasCentre(of: id)
            #expect(abs(now.x - centre.x) < 0.001 && abs(now.y - centre.y) < 0.001)
        }
        let members = try store.selection(of: [a.id, b.id])
        #expect(model.selection == members)
    }
}
