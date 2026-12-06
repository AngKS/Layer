import CoreGraphics
import Foundation
@testable import Layer
import Testing

extension OrderBoard {
    @discardableResult
    func group(
        _ refs: NodeRef..., named name: String = "G", scale: CGFloat? = nil,
        adjust: (inout LayerNode) -> Void = { _ in }
    ) -> NodeRef {
        var made: UUID?
        store.apply { made = $0.group(refs.map(\.node), named: name, scale: scale, adjust: adjust) }
        if made == nil { Issue.record("The board's things couldn't be grouped") }
        return NodeRef(host: refs[0].host, node: made ?? UUID())
    }

    static func addGroup(named name: String, holding members: [UUID], to parent: TreeScreen.ID?, in content: inout TreeContent,
                         adjust: (inout LayerNode) -> Void = { _ in }) -> UUID {
        guard let made = content.group(members, named: name, adjust: adjust) else {
            Issue.record("The board's things couldn't be grouped")
            return UUID()
        }
        return made
    }
}

private func names(_ content: TreeContent, on parent: TreeScreen.ID?) -> [String] {
    content.listed(on: parent).map { $0.name ?? "" }
}

private func close(_ a: CGRect, _ b: CGRect, within tolerance: CGFloat = 0.000_001) -> Bool {
    abs(a.minX - b.minX) < tolerance && abs(a.minY - b.minY) < tolerance && abs(a.width - b.width) < tolerance && abs(a.height - b.height) < tolerance
}

private func wholePointBox(round corners: [CGPoint], at degrees: Double, ownPointsFrom origin: CGPoint) -> CGRect {
    let turn = degrees * .pi / 180
    let across = CGVector(dx: cos(turn), dy: sin(turn)), down = CGVector(dx: -sin(turn), dy: cos(turn))
    let own = corners.map { point in
        let (x, y) = (point.x - origin.x, point.y - origin.y)
        return CGPoint(x: x * across.dx + y * across.dy, y: x * down.dx + y * down.dy)
    }
    let rounding: CGFloat = 0.001
    let left = (own.map(\.x).min()! + rounding).rounded(.down), top = (own.map(\.y).min()! + rounding).rounded(.down)
    let right = max(left, (own.map(\.x).max()! - rounding).rounded(.up)), bottom = max(top, (own.map(\.y).max()! - rounding).rounded(.up))
    let middle = CGPoint(x: (left + right) / 2, y: (top + bottom) / 2)
    let centre = CGPoint(x: origin.x + across.dx * middle.x + down.dx * middle.y, y: origin.y + across.dy * middle.x + down.dy * middle.y)
    let size = CGSize(width: right - left, height: bottom - top)
    return CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
}

@MainActor
@Suite("Group model")
struct GroupModelTests {
    @Test func aGroupsBoxHoldsItsMembers() throws {
        let board = OrderBoard()
        board.store.update(board.d.node) { $0.frame = CGRect(x: 90, y: 490, width: 150, height: 60) }
        var content = board.store.tree
        let g = OrderBoard.addGroup(named: "G", holding: [board.b.node, board.d.node], to: board.screen, in: &content)
        #expect(content.ownFrame(g) == .zero)

        TreeRules.apply(to: &content, after: nil)

        #expect(content.ownFrame(g) == CGRect(x: 40, y: 190, width: 300, height: 360))
        #expect(content.node(g)?.rotation == nil)
    }

    @Test func aTurnedGroupsBoxIsAtItsAngle() throws {
        let board = OrderBoard()
        board.store.update(board.d.node) { $0.rotation = 15 }
        var content = board.store.tree
        let g = OrderBoard.addGroup(named: "G", holding: [board.b.node, board.d.node], to: board.screen, in: &content) { $0.rotation = 30 }

        TreeRules.apply(to: &content, after: nil)

        let screen = try #require(board.store.treeScreen(board.screen))
        let shapes = try [board.b, board.d].map { ref in
            let member = try #require(board.store.placed(ref))
            return TurnedRect(rect: screen.placement.canvasRect(for: member.frame), degrees: member.degrees)
        }
        let box = try #require(TurnedRect.enclosing(shapes, at: 30))
        let item = try #require(content.ownFrame(g))
        let corners = box.corners.map(screen.placement.localPoint(for:))
        #expect(close(item, wholePointBox(round: corners, at: 30, ownPointsFrom: .zero)))
        #expect(content.node(g)?.rotation == 30)
        let upright = try #require(TurnedRect.enclosing(shapes, at: 0))
        #expect(!close(item, screen.placement.localRect(for: upright.rect), within: 1))
    }

    @Test func movingAScreenLeavesItsGroupsBoxesAlone() {
        let board = OrderBoard()
        board.store.updateTreeScreen(board.screen) { $0.scale = 0.66 }
        let g = board.group(board.b, board.d)
        #expect(board.store.ownFrame(g.node) == CGRect(x: 40, y: 190, width: 300, height: 400))

        for origin in [CGPoint(x: 100.3, y: 51.7), CGPoint(x: -12.9, y: 333.1), CGPoint(x: 7.77, y: 0.1)] {
            board.store.updateTreeScreen(board.screen) { $0.origin = origin }
            #expect(board.store.ownFrame(g.node) == CGRect(x: 40, y: 190, width: 300, height: 400))
        }
    }

    @Test func aFloatingGroupsBoxHoldsMembersOfMixedScales() throws {
        let board = OrderBoard()
        let bigNote = OrderBoard.element(.stickyNote, named: "big note", CGRect(x: 400, y: 300, width: 140, height: 130))
        let big = NodeRef(host: .canvas, node: board.store.addCanvasNode(bigNote, scale: 2))
        let g = board.group(board.note1, big, scale: 1)

        let small = try #require(board.store.canvasFrame(of: .element(board.note1)))
        let large = try #require(board.store.canvasFrame(of: .element(big)))
        #expect(large == CGRect(x: 800, y: 600, width: 280, height: 260))
        let box = try #require(board.store.canvasFrame(of: .element(g)))
        #expect(box == small.union(large))
        let naive = CGRect(x: 500, y: 100, width: 140, height: 130).union(CGRect(x: 400, y: 300, width: 140, height: 130))
        #expect(box != naive)
    }

    @Test func aGroupItemResolves() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)

        let found = try #require(board.store.placed(g))
        let placement = found.placement
        #expect(found.node.kind == .group)
        #expect(placement == board.store.treeScreen(board.screen)?.placement)
        let shape = try #require(board.store.canvasShape(of: .element(g)))
        #expect(shape == TurnedRect(rect: placement.canvasRect(for: found.frame), degrees: 0))
        let b = try #require(board.store.canvasFrame(of: .element(board.b)))
        let d = try #require(board.store.canvasFrame(of: .element(board.d)))
        #expect(shape.rect == b.union(d))
        #expect(board.store.canvasFrame(of: .element(g)) == shape.bounds)
        #expect(board.store.node(g.node)?.kind == .group)
        #expect(board.store.node(board.b.node)?.kind != .group)
        #expect(board.store.listed(on: .screen(board.screen)).filter { $0.kind == .group }.map(\.id) == [g.node])
        #expect(board.store.listed(on: .screen(board.screen)).map { $0.name ?? "" } == ["A", "C", "B", "D", "G", "E"])

        board.model.selection = .element(g)
        #expect(board.model.selectedNode?.node.id == g.node)
        #expect(board.model.selectedNode?.placement == placement)
        #expect(!board.store.isLocked(.element(g)))
        board.store.update(g.node) { $0.isLocked = true }
        #expect(board.store.isLocked(.element(g)))
        #expect(board.model.isSelectionLocked)
        board.store.delete(board.d)
        #expect(board.store.placed(g) == nil)
        #expect(board.model.selection == nil)
    }

    @Test func aGroupInsideAGroupIsGatheredAndBoxedInnermostFirst() throws {
        let board = OrderBoard()
        var content = board.store.tree
        let inner = OrderBoard.addGroup(named: "I", holding: [board.c.node, board.e.node], to: board.screen, in: &content)
        let outer = OrderBoard.addGroup(named: "G", holding: [board.a.node, inner], to: board.screen, in: &content)

        TreeRules.apply(to: &content, after: nil)

        #expect(names(content, on: board.screen) == ["B", "D", "A", "C", "E", "I", "G"])
        #expect(content.containers(above: board.c.node) == [inner, outer])
        #expect(content.node(outer)?.children.map { $0.name ?? "" } == ["A", "I"])
        #expect(content.node(outer)?.leaves.map { $0.name ?? "" } == ["A", "C", "E"])
        #expect(content.ownFrame(inner) == CGRect(x: 40, y: 340, width: 300, height: 400))
        #expect(content.ownFrame(outer) == CGRect(x: 40, y: 40, width: 300, height: 700))
    }

    @Test func aGroupLeftWithOneMemberDissolvesAndUndoBringsItBack() {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        #expect(board.screenOrder == ["A", "C", "B", "D", "G", "E"])
        let grouped = board.store.tree

        board.store.delete(board.d)

        #expect(board.store.node(g.node) == nil)
        #expect(board.store.container(of: board.b.node) == nil)
        #expect(board.screenOrder == ["A", "C", "B", "E"])

        board.undo.undo()

        #expect(board.store.tree == grouped)
        #expect(board.screenOrder == ["A", "C", "B", "D", "G", "E"])
        #expect(board.store.container(of: board.b.node) == g.node)
        #expect(board.store.container(of: board.d.node) == g.node)
    }

    @Test func aDissolvingHiddenGroupLeavesItsMemberHidden() {
        let board = OrderBoard()
        board.group(board.b, board.d) {
            $0.isHidden = true
            $0.isLocked = true
        }
        #expect(board.store.node(board.b.node)?.isHidden == false)

        board.store.delete(board.d)

        let b = board.store.node(board.b.node)
        #expect(board.store.container(of: board.b.node) == nil)
        #expect(b?.isHidden == true)
        #expect(b?.isLocked == true)
    }

    @Test func aGroupOfOneInsideAGroupHandsItsMemberUp() throws {
        let board = OrderBoard()
        let inner = board.group(board.c, board.e, named: "I")
        let outer = board.group(board.a, inner)
        #expect(board.store.groups(holding: board.c).map(\.node) == [inner.node, outer.node])

        board.store.delete(board.e)

        #expect(board.store.node(inner.node) == nil)
        #expect(board.store.container(of: board.c.node) == outer.node)
        #expect(board.store.node(outer.node)?.children.map { $0.name ?? "" } == ["A", "C"])
        let a = try #require(board.store.canvasFrame(of: .element(board.a)))
        let c = try #require(board.store.canvasFrame(of: .element(board.c)))
        #expect(board.store.canvasFrame(of: .element(outer)) == a.union(c))
    }

    @Test func undoingAStepAmongOthersLeavesNoGroupOfOne() {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        let drag = board.store.beginEdit()
        board.store.act(for: drag) { board.store.update(board.a.node) { $0.frame.origin.x += 5 } }
        board.store.asOwnStep { board.store.delete(board.d) }
        #expect(board.store.node(g.node) == nil)
        board.store.act(for: drag) { board.store.delete(board.b) }
        board.store.endEdit(drag)

        board.undo.undo()

        #expect(board.store.node(board.d.node) != nil)
        #expect(board.store.container(of: board.d.node) == nil)
        #expect(board.store.node(g.node) == nil)
        #expect(board.screenOrder == ["A", "C", "D", "E"])
    }

    @Test func groupsSurviveTheFile() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d) {
            $0.rotation = 30
            $0.isHidden = true
        }
        let notes = board.group(board.note1, board.note2, named: "N")

        let reopened = try DesignFile(wrapper: DesignFile(content: board.store.content).wrapper()).content

        #expect(reopened == board.store.tree)
        #expect(names(reopened, on: board.screen) == ["A", "C", "B", "D", "G", "E"])
        #expect(reopened.node(g.node)?.children.map { $0.name ?? "" } == ["B", "D"])
        #expect(reopened.node(notes.node)?.children.map { $0.name ?? "" } == ["note 1", "note 2"])
        #expect(reopened.node(g.node)?.rotation == 30)
        #expect(reopened.node(g.node)?.isHidden == true)
        let noUnknownKeys = (reopened.listed(on: board.screen) + reopened.listed(on: nil)).allSatisfy(\.unknownKeys.values.isEmpty)
        #expect(noUnknownKeys)

        let written = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(board.store.tree)) as? [String: Any])
        func everyNode(_ nodes: [[String: Any]]) -> [[String: Any]] {
            nodes + nodes.flatMap { everyNode($0["children"] as? [[String: Any]] ?? []) }
        }
        let screens = try #require(written["screens"] as? [[String: Any]])
        let tops = screens.flatMap { ($0["root"] as? [String: Any])?["children"] as? [[String: Any]] ?? [] }
            + (written["canvas"] as? [[String: Any]] ?? [])
        let entries = everyNode(tops)
        let held = entries.filter { $0["kind"] as? String == "group" }
            .flatMap { ($0["children"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String } }
        #expect(Set(held) == ["B", "D", "note 1", "note 2"])
        #expect(entries.allSatisfy { $0["group"] == nil })
    }

    @Test func groupItemsAreLeftOutOfWhatIsDrawnExportedAndDescribed() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        let notes = board.group(board.note1, board.note2, named: "N")
        let leaves = board.store.shownLeaves(on: board.screen)

        #expect(leaves.map { $0.name ?? "" } == ["A", "C", "B", "D", "E"])
        #expect(board.store.tree.canvasLeaves.map { $0.name ?? "" } == ["drawing", "note 1", "note 2"])
        #expect(!leaves.contains { $0.kind == .group })
        #expect(!board.store.tree.canvasLeaves.contains { $0.kind == .group })

        let without = DesignStore()
        without.putBack(board.store.tree)
        without.unwrap(g.node)
        without.unwrap(notes.node)
        let plain = without.shownLeaves(on: board.screen)
        #expect(plain.map(\.id) == leaves.map(\.id))
        #expect(SwiftUICodeGenerator.code(forFreeScreenHolding: leaves, settings: CodeSettings())
            == SwiftUICodeGenerator.code(forFreeScreenHolding: plain, settings: CodeSettings()))
    }

    @Test func aHiddenOrLockedGroupHidesOrLocksItsMembersWithoutChangingTheirOwnFlags() {
        let board = OrderBoard()
        board.group(board.b, board.d) { $0.isHidden = true }
        board.group(board.note1, board.note2, named: "N") { $0.isLocked = true }

        #expect(board.store.shownLeaves(on: board.screen).filter(\.isHidden).map { $0.name ?? "" } == ["B", "D"])
        #expect(board.store.tree.canvasLeaves.filter { board.store.isLockedWithItsContainers($0.id) }.map { $0.name ?? "" }
            == ["note 1", "note 2"])
        #expect(board.store.listed(on: .screen(board.screen)).filter(\.isHidden).map { $0.name ?? "" } == ["G"])
        #expect(board.store.listed(on: .canvas).filter(\.isLocked).map { $0.name ?? "" } == ["N"])
        #expect(board.store.isLocked(.element(board.note1)))
        #expect(!board.store.isLocked(.element(board.b)))
        #expect(board.store.isHiddenWithItsContainers(board.b.node))
        #expect(board.store.isLockedWithItsContainers(board.note2.node))
    }

    @Test func unlockingAMemberLockedByItsGroupUnlocksTheGroup() {
        let board = OrderBoard()
        let g = board.group(board.b, board.d) { $0.isLocked = true }
        board.model.selection = .element(board.b)
        #expect(board.model.isSelectionLocked)
        let locked = board.store.tree

        board.model.setSelectionLocked(false)

        #expect(board.store.node(g.node)?.isLocked == false)
        #expect(!board.model.isSelectionLocked)
        #expect(!board.store.isLocked(.element(board.d)))

        board.undo.undo()
        #expect(board.store.tree == locked)
    }

    @Test func aMemberOfALockedGroupIsntResizedOrTurnedOnItsOwn() throws {
        let board = OrderBoard()
        board.group(board.b, board.d) { $0.isLocked = true }
        #expect(board.store.node(board.b.node)?.isLocked == false)
        board.model.selection = .element(board.b)
        let before = try #require(board.store.placed(board.b))

        #expect(!board.model.canTurnSelection)
        board.model.rotateSelection(by: 30)
        #expect(board.store.placed(board.b)?.degrees == before.degrees)

        let drags = CanvasDrags()
        let owner = CanvasDrags.Owner()
        drags.moveNode(
            board.b,
            by: CGSize(width: 40, height: 40),
            startingAt: CGPoint(x: 1, y: 1),
            findsNewHome: false,
            owner: owner,
            model: board.model
        ) { _ in
            { origin, translation in
                (ElementLayout.resizedTurned(origin, degrees: before.degrees, from: .bottomRight, by: translation, kind: before.node.kind), [])
            }
        }
        drags.dropElement(board.b, findsNewHome: false, owner: owner, model: board.model)

        #expect(board.store.ownFrame(board.b.node) == before.frame)
        #expect(!drags.isDragging)
        #expect(!board.model.isAdjusting)
    }

    @Test func turningSeveralLeavesAMemberOfALockedGroupWhereItIs() throws {
        let board = OrderBoard()
        board.group(board.b, board.d) { $0.isLocked = true }
        board.model.selection = board.selection(board.a, board.b)
        let before = try #require(board.store.placed(board.b))

        board.model.rotateSelection(by: 30)

        #expect(board.store.placed(board.a)?.degrees == 30)
        #expect(board.store.ownFrame(board.b.node) == before.frame)
        #expect(board.store.placed(board.b)?.degrees == before.degrees)
    }

    @Test func resettingSeveralLeavesAMemberOfALockedGroupTurned() {
        let board = OrderBoard()
        board.store.update(board.a.node) { $0.rotation = 20 }
        board.store.update(board.b.node) { $0.rotation = 20 }
        board.group(board.b, board.d) { $0.isLocked = true }
        board.model.selection = board.selection(board.a, board.b)

        board.model.resetSelectionRotation()

        #expect(board.store.node(board.a.node)?.rotation == nil)
        #expect(board.store.node(board.b.node)?.rotation == 20)
    }

    @Test func theFormatPanelLeavesAMemberOfALockedGroupAlone() {
        let board = OrderBoard()
        board.group(board.b, board.d) { $0.isLocked = true }
        board.model.selection = board.selection(board.a, board.b)

        let unlocked = board.model.selectedThings.filter { !board.store.isLocked($0) }.compactMap { thing -> UUID? in
            if case .element(let ref) = thing { ref.node } else { nil }
        }
        #expect(unlocked == [board.a.node])
        board.model.changeNodes([board.a.node, board.b.node], unlockedOnly: true, where: { _ in true }, { $0.style.opacity = 0.5 })

        #expect(board.store.node(board.a.node)?.style.opacity == 0.5)
        #expect(board.store.node(board.b.node)?.style.opacity == nil)
    }
}

extension OrderBoard {
    fileprivate func screenOrder(calling groups: [NodeRef: String]) -> [String] {
        let called = Dictionary(groups.map { ($0.key.node, $0.value) }, uniquingKeysWith: { first, _ in first })
        return store.listed(on: .screen(screen)).map { called[$0.id] ?? $0.name ?? "" }
    }

    fileprivate func members(of group: NodeRef) -> [String] {
        store.members(of: group.node).map { $0.name ?? "" }
    }
}

@MainActor
@Suite("Group commands")
struct GroupCommandTests {
    @Test func groupingScatteredThingsGathersThemWhereTheFrontmostWas() throws {
        let board = OrderBoard()
        let b = try #require(board.store.canvasFrame(of: .element(board.b)))
        let d = try #require(board.store.canvasFrame(of: .element(board.d)))
        board.model.selection = board.selection(board.b, board.d)
        #expect(board.model.canGroupSelection)

        board.model.groupSelection()

        let g = try #require(board.model.selectedNode)
        #expect(board.model.selection == .element(g.ref))
        #expect(g.node.kind == .group)
        #expect(g.ref.host == .screen(board.screen))
        #expect(board.store.container(of: g.ref.node) == nil)
        #expect(g.node.name == nil)
        #expect(board.screenOrder(calling: [g.ref: "G"]) == ["A", "C", "B", "D", "G", "E"])
        #expect(board.members(of: g.ref) == ["B", "D"])
        #expect(board.store.canvasFrame(of: .element(g.ref)) == b.union(d))
        #expect(board.store.canvasFrame(of: .element(board.b)) == b)
        #expect(board.store.canvasFrame(of: .element(board.d)) == d)
        #expect(board.canvasOrder == ["note 1", "note 2", "drawing"])
    }

    @Test func aGroupOnTheOpenCanvasTakesItsFrontmostMembersScale() throws {
        let board = OrderBoard()
        let big = board.store.addOnCanvas(OrderBoard.element(.stickyNote, named: "big note", CGRect(x: 400, y: 300, width: 140, height: 130)), scale: 2)
        let small = try #require(board.store.canvasFrame(of: .element(board.note1)))
        let large = try #require(board.store.canvasFrame(of: .element(big)))

        let g = try #require(board.store.group(board.selection(board.note1, big)))

        #expect(g.host == .canvas)
        #expect(board.store.node(g.node)?.scale == 2)
        #expect(board.store.canvasFrame(of: .element(g)) == small.union(large))
        #expect(board.store.members(of: g.node).map(\.id) == [board.note1.node, big.node])
    }

    @Test func lockedThingsAndDrawingsAreLeftOut() throws {
        let board = OrderBoard()
        board.store.setLocked(true, .element(board.b))

        let g = try #require(board.store.group(board.selection(board.b, board.c, board.d)))

        #expect(board.members(of: g) == ["C", "D"])
        #expect(board.store.container(of: board.b.node) == nil)
        #expect(board.screenOrder(calling: [g: "G"]) == ["A", "B", "C", "D", "G", "E"])

        let refused = OrderBoard()
        refused.store.setLocked(true, .element(refused.b))
        let before = refused.store.tree
        refused.model.selection = refused.selection(refused.b, refused.c)
        #expect(!refused.store.canGroup(refused.selection(refused.b, refused.c)))
        #expect(!refused.model.canGroupSelection)
        #expect(refused.store.group(refused.selection(refused.b, refused.c)) == nil)
        refused.model.groupSelection()
        #expect(refused.store.tree == before)
        #expect(refused.model.selection == refused.selection(refused.b, refused.c))

        let drawn = OrderBoard()
        let notes = try #require(drawn.store.group(drawn.selection(drawn.note1, drawn.note2, drawn.drawing)))
        #expect(drawn.store.members(of: notes.node).map(\.id) == [drawn.note1.node, drawn.note2.node])
        #expect(drawn.store.container(of: drawn.drawing.node) == nil)
        #expect(!drawn.store.canGroup(drawn.selection(drawn.note2, drawn.drawing)))

        let locked = OrderBoard()
        locked.group(locked.b, locked.c, locked.d) { $0.isLocked = true }
        #expect(!locked.store.canGroup(locked.selection(locked.b, locked.c)))
    }

    @Test func thingsOnTwoScreensOrAScreenCantBeGrouped() {
        let board = OrderBoard()
        #expect(board.store.canGroup(board.selection(board.a, board.b)))
        #expect(!board.store.canGroup(board.selection(board.a)))

        board.model.selection = board.selection(board.a, board.note1)
        #expect(!board.store.canGroup(board.selection(board.a, board.note1)))
        #expect(!board.model.canGroupSelection)
        #expect(board.model.groupSelectionSpansHosts)
        let before = board.store.tree
        board.model.groupSelection()
        #expect(board.store.tree == before)
        #expect(board.model.selection == board.selection(board.a, board.note1))

        let other = board.store.addFreeScreen([], name: "Screen 2", origin: CGPoint(x: 1000, y: 50), scale: 0.5)
        let f = board.store.add([OrderBoard.element(.button, named: "F", CGRect(x: 40, y: 40, width: 300, height: 100))], onScreen: other)[0]
        board.model.selection = board.selection(board.a, f)
        #expect(!board.model.canGroupSelection)
        #expect(board.model.groupSelectionSpansHosts)

        #expect(!board.store.canGroup(CanvasSelection([.screen(board.screen), .element(board.a)])!))
        #expect(!board.store.canGroup(CanvasSelection([.screen(board.screen), .element(board.note1), .element(board.note2)])!))

        let grouped = OrderBoard()
        grouped.group(grouped.b, grouped.d)
        grouped.model.selection = grouped.selection(grouped.a, grouped.b)
        #expect(!grouped.model.canGroupSelection)
        #expect(!grouped.model.groupSelectionSpansHosts)
    }

    @Test func everyMemberOfAGroupIsNotGroupedAgain() throws {
        let board = OrderBoard()
        board.group(board.b, board.c, board.d) { $0.rotation = 20 }
        let before = board.store.tree
        let all = board.selection(board.b, board.c, board.d)

        #expect(!board.store.canGroup(all))
        #expect(board.store.group(all) == nil)
        #expect(board.store.tree == before)

        let locked = OrderBoard()
        let g = locked.group(locked.b, locked.c, locked.d)
        locked.store.setLocked(true, .element(locked.c))
        let inner = try #require(locked.store.group(locked.selection(locked.b, locked.c, locked.d)))
        #expect(locked.store.container(of: inner.node) == g.node)
        #expect(locked.members(of: inner) == ["B", "D"])
        #expect(locked.store.members(of: g.node).map(\.id) == [locked.c.node, inner.node])
    }

    @Test func undoingAGroupPutsTheOrderBack() throws {
        let board = OrderBoard()
        let before = board.store.tree
        #expect(!board.undo.canUndo)
        board.model.selection = board.selection(board.b, board.d)

        board.model.groupSelection()

        let g = try #require(board.model.selectedNode?.ref)
        #expect(board.screenOrder(calling: [g: "G"]) == ["A", "C", "B", "D", "G", "E"])
        #expect(board.undo.canUndo)
        #expect(board.undo.undoActionName.isEmpty)

        board.undo.undo()

        #expect(!board.undo.canUndo)
        #expect(board.store.tree == before)
        #expect(board.screenOrder == ["A", "B", "C", "D", "E"])
        #expect(!board.store.listed(on: .screen(board.screen)).contains { $0.kind == .group })
        #expect(board.store.container(of: board.b.node) == nil)
        #expect(board.store.container(of: board.d.node) == nil)

        board.undo.redo()
        #expect(board.screenOrder(calling: [g: "G"]) == ["A", "C", "B", "D", "G", "E"])
        #expect(board.members(of: g) == ["B", "D"])
    }

    @Test func ungroupingKeepsPlacesAndPassesLockAndHideDown() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d) { $0.isHidden = true }
        let b = try #require(board.store.placed(board.b))
        let d = try #require(board.store.placed(board.d))
        #expect(!b.node.isHidden)
        board.model.selection = .element(g)
        #expect(board.model.canUngroupSelection)

        board.model.ungroupSelection()

        #expect(board.store.node(g.node) == nil)
        #expect(board.screenOrder == ["A", "C", "B", "D", "E"])
        #expect(board.model.selection == board.selection(board.b, board.d))
        for (ref, was) in [(board.b, b), (board.d, d)] {
            let now = try #require(board.store.placed(ref.node))
            #expect(board.store.container(of: ref.node) == nil)
            #expect(now.node.isHidden)
            #expect(!now.node.isLocked)
            #expect(now.frame == was.frame)
        }
        #expect(board.store.node(board.a.node)?.isHidden == false)

        board.model.selection = .element(board.a)
        #expect(!board.model.canUngroupSelection)
        #expect(board.store.ungroup(board.a) == nil)

        let locked = OrderBoard()
        let l = locked.group(locked.b, locked.d) { $0.isLocked = true }
        locked.model.selection = .element(l)
        #expect(!locked.model.canUngroupSelection)
        locked.model.ungroupSelection()
        #expect(locked.store.node(l.node) != nil)
        #expect(locked.store.ungroup(l) == locked.selection(locked.b, locked.d))
        #expect(locked.store.node(locked.b.node)?.isLocked == true)
        #expect(locked.store.node(locked.d.node)?.isLocked == true)
    }

    @Test func undoingAnUngroupPutsTheGroupBack() throws {
        let board = OrderBoard()
        let start = board.store.tree
        let g = board.group(board.b, board.d) { $0.isHidden = true }
        let grouped = board.store.tree
        board.model.selection = .element(g)

        board.model.ungroupSelection()
        #expect(board.screenOrder == ["A", "C", "B", "D", "E"])
        #expect(board.undo.undoActionName.isEmpty)

        board.undo.undo()

        #expect(board.store.tree == grouped)
        #expect(board.screenOrder == ["A", "C", "B", "D", "G", "E"])
        #expect(board.members(of: g) == ["B", "D"])
        #expect(board.store.node(board.b.node)?.isHidden == false)
        board.undo.undo()
        #expect(board.store.tree == start)
    }

    @Test func aGroupInsideAGroup() throws {
        let board = OrderBoard()
        let g1 = try #require(board.store.group(board.selection(board.b, board.c)))
        let g2 = try #require(board.store.group(board.selection(g1, board.d)))
        let called = [g1: "G1", g2: "G2"]

        #expect(board.store.containers(above: board.b.node) == [g1.node, g2.node])
        #expect(board.screenOrder(calling: called) == ["A", "B", "C", "G1", "D", "G2", "E"])

        #expect(board.store.ungroup(g2) == board.selection(g1, board.d))

        #expect(board.store.containers(above: board.b.node) == [g1.node])
        #expect(board.store.container(of: g1.node) == nil)
        #expect(board.members(of: g1) == ["B", "C"])
        #expect(board.screenOrder(calling: called) == ["A", "B", "C", "G1", "D", "E"])

        let nested = OrderBoard()
        let outer = nested.group(nested.b, nested.c, nested.d)
        let inner = try #require(nested.store.group(nested.selection(nested.b, nested.c)))
        #expect(nested.store.container(of: inner.node) == outer.node)
        #expect(nested.store.containers(above: nested.b.node) == [inner.node, outer.node])
        #expect(nested.screenOrder(calling: [inner: "I"]) == ["A", "B", "C", "I", "D", "G", "E"])
        nested.store.ungroup(inner)
        #expect(nested.store.containers(above: nested.b.node) == [outer.node])
        #expect(nested.members(of: outer) == ["B", "C", "D"])
    }

    @Test func aGroupArrangesAsOneBlock() {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        board.store.setLocked(true, .element(board.b))

        board.store.arrange(.element(g), .back)
        #expect(board.screenOrder == ["B", "D", "G", "A", "C", "E"])

        board.store.arrange(.element(g), .forward)
        #expect(board.screenOrder == ["A", "B", "D", "G", "C", "E"])

        board.model.selection = .element(g)
        #expect(board.model.canArrangeSelection(.front))
        board.model.arrangeSelection(.front)
        #expect(board.screenOrder == ["A", "C", "E", "B", "D", "G"])
        #expect(!board.model.canArrangeSelection(.forward))

        let nested = OrderBoard()
        let inner = nested.group(nested.b, nested.c, named: "I") { $0.isLocked = true }
        let outer = nested.group(inner, nested.d)
        nested.store.arrange(.element(outer), .back)
        #expect(nested.screenOrder == ["B", "C", "I", "D", "G", "A", "E"])

        let canvas = OrderBoard()
        let note3 = canvas.addNote(named: "note 3", at: CGPoint(x: 900, y: 100))
        let notes = canvas.group(canvas.note1, note3)
        #expect(canvas.canvasOrder == ["note 2", "drawing", "note 1", "note 3", "G"])
        canvas.store.arrange(.element(notes), .back)
        #expect(canvas.canvasOrder == ["note 1", "note 3", "G", "drawing", "note 2"])
    }

    @Test func aThingNextToAGroupStepsPastAllOfIt() {
        let board = OrderBoard()
        board.group(board.b, board.d)
        #expect(board.screenOrder == ["A", "C", "B", "D", "G", "E"])

        #expect(board.store.canArrange(board.c, .forward))
        board.store.arrange(board.c, .forward)
        #expect(board.screenOrder == ["A", "B", "D", "G", "C", "E"])

        board.store.arrange(board.c, .backward)
        #expect(board.screenOrder == ["A", "C", "B", "D", "G", "E"])

        board.store.arrange(board.e, .backward)
        #expect(board.screenOrder == ["A", "C", "E", "B", "D", "G"])
    }

    @Test func siriArrangesAMemberWithinItsGroupAndSaysWhenItCantGoFurther() throws {
        let board = OrderBoard()
        board.group(board.b, board.d)

        try ArrangeElementIntent.arrange(board.b, in: board.model, .front, undoManager: nil)
        #expect(board.screenOrder == ["A", "C", "D", "B", "G", "E"])

        let inGroup = #expect(throws: LayerIntentError.self) {
            try ArrangeElementIntent.arrange(board.b, in: board.model, .forward, undoManager: nil)
        }
        #expect(inGroup.map { if case .cantGoFurther(withinGroup: true) = $0 { true } else { false } } == true)
        #expect(board.screenOrder == ["A", "C", "D", "B", "G", "E"])

        let alone = #expect(throws: LayerIntentError.self) {
            try ArrangeElementIntent.arrange(board.e, in: board.model, .front, undoManager: nil)
        }
        #expect(alone.map { if case .cantGoFurther(withinGroup: false) = $0 { true } else { false } } == true)
        #expect(board.screenOrder == ["A", "C", "D", "B", "G", "E"])
    }

    @Test func arrangingInsideAGroupStaysInside() {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        #expect(!board.store.canArrange(board.d, .front))
        #expect(!board.store.canArrange(board.d, .forward))
        #expect(!board.store.canArrange(board.b, .back))

        board.store.arrange(board.b, .front)

        #expect(board.screenOrder == ["A", "C", "D", "B", "G", "E"])
        #expect(board.members(of: g) == ["D", "B"])

        board.store.arrange(board.selection(board.a, board.d), .front)
        #expect(board.screenOrder == ["C", "B", "D", "G", "E", "A"])
        board.undo.undo()
        #expect(board.screenOrder == ["A", "C", "D", "B", "G", "E"])
    }
}

@MainActor
final class TapClock {
    private(set) var now = ContinuousClock.now

    init(_ model: AppModel) {
        model.now = { self.now }
    }

    func wait(_ milliseconds: Int) {
        now += .milliseconds(milliseconds)
    }
}

@MainActor
final class FingerTouches {
    private let clock: TapClock
    private var last: (landed: ContinuousClock.Instant, lifted: ContinuousClock.Instant)?

    init(_ model: AppModel, _ clock: TapClock) {
        self.clock = clock
        model.lastFingerTouch = { self.last }
    }

    func press(for milliseconds: Int) {
        let landed = clock.now
        clock.wait(milliseconds)
        last = (landed, clock.now)
    }
}

extension OrderBoard {
    fileprivate func middle(of ref: NodeRef) -> CGPoint {
        let frame = store.canvasFrame(of: .element(ref)) ?? .null
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    fileprivate func loop(round area: CGRect) -> [CGPoint] {
        [CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.minY), CGPoint(x: area.maxX, y: area.maxY), CGPoint(x: area.minX, y: area.maxY)]
    }
}

@MainActor
@Suite("Selecting groups")
struct SelectingGroupsTests {
    @Test func aTapOnAMemberPicksItsOutermostGroup() throws {
        let board = OrderBoard()
        let clock = TapClock(board.model)
        let g = board.group(board.b, board.d)
        let g2 = board.group(g, board.c, named: "G2")

        board.model.pick(.element(board.b))
        #expect(board.model.selection == .element(g2))

        board.model.selection = nil
        clock.wait(1000)
        let onB = board.middle(of: board.b)
        board.model.targetTapped(.element(g2), at: onB)
        #expect(board.model.selection == .element(g2))
        let hovered = try #require(board.model.hoverTarget(at: onB))
        #expect(hovered == .element(board.b))
        #expect(board.model.pickTarget(hovered) == .element(g2))

        clock.wait(1000)
        board.model.pick(.element(board.a))
        #expect(board.model.selection == .several([.element(g2), .element(board.a)]))
    }

    @Test func aSecondTapWithin350msGoesOneLevelIn() {
        let board = OrderBoard()
        let clock = TapClock(board.model)
        let g = board.group(board.b, board.d)
        board.model.pick(.element(board.b))
        #expect(board.model.selection == .element(g))
        clock.wait(100)
        board.model.pick(.element(board.b))
        #expect(board.model.selection == .element(board.b))

        let slow = OrderBoard()
        let slowClock = TapClock(slow.model)
        let h = slow.group(slow.b, slow.d)
        slow.model.pick(.element(slow.b))
        #expect(slow.model.selection == .element(h))
        slowClock.wait(500)
        slow.model.pick(.element(slow.b))
        #expect(slow.model.selection == nil)
    }

    @Test func aSecondTapIsTimedFromTheFirstLiftingToItsLanding() {
        let board = OrderBoard()
        let clock = TapClock(board.model)
        let finger = FingerTouches(board.model, clock)
        let g = board.group(board.b, board.d)
        finger.press(for: 30)
        board.model.pick(.element(board.b))
        #expect(board.model.selection == .element(g))
        clock.wait(340)
        finger.press(for: 33)
        clock.wait(7)
        board.model.pick(.element(board.b))
        #expect(board.model.selection == .element(board.b), "landed 340 ms after the first lifted")

        let slow = OrderBoard()
        let slowClock = TapClock(slow.model)
        let slowFinger = FingerTouches(slow.model, slowClock)
        let h = slow.group(slow.b, slow.d)
        slow.model.pick(.element(slow.b))
        #expect(slow.model.selection == .element(h))
        slowClock.wait(360)
        slowFinger.press(for: 10)
        slow.model.pick(.element(slow.b))
        #expect(slow.model.selection == nil, "landed 360 ms after the first lifted")
    }

    @Test func aFingerOnAControlDoesntMakeALaterPencilTapADoubleTap() {
        let board = OrderBoard()
        let clock = TapClock(board.model)
        let finger = FingerTouches(board.model, clock)
        let g = board.group(board.b, board.d)
        board.model.pick(.element(board.b))
        #expect(board.model.selection == .element(g))
        clock.wait(100)
        finger.press(for: 50)
        clock.wait(5000)
        board.model.pick(.element(board.b))
        #expect(board.model.selection == nil, "a Pencil tap 5 s later takes the group out")
    }

    @Test func aSecondPressHeldPastTheLongestTapIsntADoubleTap() {
        let board = OrderBoard()
        let clock = TapClock(board.model)
        let finger = FingerTouches(board.model, clock)
        let g = board.group(board.b, board.d)
        board.model.pick(.element(board.b))
        #expect(board.model.selection == .element(g))
        clock.wait(100)
        finger.press(for: 800)
        clock.wait(5)
        board.model.pick(.element(board.b))
        #expect(board.model.selection == nil, "held 800 ms")

        let held = OrderBoard()
        let heldClock = TapClock(held.model)
        let heldFinger = FingerTouches(held.model, heldClock)
        _ = held.group(held.b, held.d)
        held.model.pick(.element(held.b))
        heldClock.wait(100)
        heldFinger.press(for: 700)
        heldClock.wait(5)
        held.model.pick(.element(held.b))
        #expect(held.model.selection == .element(held.b), "held 700 ms")
    }

    @Test func aDoubleTapIsReadAgainstTheSelectionBeforeIt() {
        let board = OrderBoard()
        let clock = TapClock(board.model)
        let g = board.group(board.b, board.d)

        board.model.selection = .element(g)
        board.model.pick(.element(board.b))
        #expect(board.model.selection == nil)
        clock.wait(100)
        board.model.pick(.element(board.b))
        #expect(board.model.selection == .element(board.b))

        clock.wait(1000)
        board.model.selection = .element(board.a)
        board.model.pick(.element(board.b))
        #expect(board.model.selection == board.selection(board.a, g))
        clock.wait(100)
        board.model.pick(.element(board.b))
        #expect(board.model.selection == board.selection(board.a, board.b))
    }

    @Test func aDoubleTapNeverTakesAThingOut() {
        let board = OrderBoard()
        let clock = TapClock(board.model)
        board.model.pick(.element(board.a))
        clock.wait(100)
        board.model.pick(.element(board.a))
        #expect(board.model.selection == .element(board.a))
        clock.wait(1000)
        board.model.selection = .element(board.c)
        board.model.pick(.element(board.a))
        clock.wait(100)
        board.model.pick(.element(board.a))
        #expect(board.model.selection == board.selection(board.c, board.a))

        clock.wait(1000)
        board.model.selection = .element(board.a)
        board.model.pick(.element(board.a))
        #expect(board.model.selection == nil)
        clock.wait(100)
        board.model.pick(.element(board.a))
        #expect(board.model.selection == .element(board.a))

        let i = board.group(board.b, board.d, named: "I")
        board.group(i, board.c, named: "G2")
        clock.wait(1000)
        board.model.selection = .element(board.b)
        board.model.pick(.element(board.b))
        #expect(board.model.selection == nil)
        clock.wait(100)
        board.model.pick(.element(board.b))
        #expect(board.model.selection == .element(board.b))
    }

    @Test func quickTapsGoOneLevelFurtherInEach() {
        let board = OrderBoard()
        let clock = TapClock(board.model)
        let i = board.group(board.b, board.d, named: "I")
        let g2 = board.group(i, board.c, named: "G2")
        var picked: [CanvasSelection?] = []
        for _ in 0..<4 {
            board.model.pick(.element(board.b))
            picked.append(board.model.selection)
            clock.wait(100)
        }
        #expect(picked == [.element(g2), .element(i), .element(board.b), .element(board.b)])
    }

    @Test func tapsInsideAnEnteredGroupPickTheNextLevelOnly() {
        let board = OrderBoard()
        let clock = TapClock(board.model)
        let (x, y, z) = (board.b, board.d, board.c)
        let i = board.group(x, y, named: "I")
        let g2 = board.group(i, z, named: "G2")
        let h = board.group(board.a, board.e, named: "H")

        board.model.pick(.element(x))
        clock.wait(100)
        board.model.pick(.element(x))
        #expect(board.model.selection == .element(i))
        clock.wait(1000)
        board.model.pick(.element(x))
        clock.wait(100)
        board.model.pick(.element(x))
        #expect(board.model.selection == .element(x))
        #expect(board.model.enteredGroups == [i.node, g2.node])

        clock.wait(1000)
        board.model.pick(.element(y))
        #expect(board.model.selection == board.selection(x, y))
        clock.wait(1000)
        board.model.pick(.element(z))
        #expect(board.model.selection == board.selection(x, y, z))
        clock.wait(1000)
        board.model.pick(.element(board.a))
        #expect(board.model.selection == board.selection(x, y, z, h))
    }

    @Test func aTapInAGapInsideAGroupsBoxPicksTheGroup() throws {
        let board = OrderBoard()
        let clock = TapClock(board.model)
        board.model.tool = .select
        let g = board.group(board.b, board.d)
        let b = try #require(board.store.canvasFrame(of: .element(board.b)))
        let c = try #require(board.store.canvasFrame(of: .element(board.c)))
        let gap = CGPoint(x: b.midX, y: (b.maxY + c.minY) / 2)
        #expect(try #require(board.store.canvasShape(of: .element(g))).contains(gap))
        #expect(TreeTargets.leaf(at: gap, in: g.node, content: board.store.tree, index: board.store.index) == nil)

        board.model.targetTapped(.element(g), at: gap)
        #expect(board.model.selection == .element(g))

        clock.wait(1000)
        board.model.tool = .draw
        #expect(board.model.selection == nil)
        board.model.canvasTapped(at: gap)
        #expect(board.model.selection == .element(g))
        #expect(board.model.hoverTarget(at: gap) == .element(g))

        #expect(board.model.hoverTarget(at: gap, skippingDrawings: true) == .element(g))
    }

    @Test func aGroupIsOneTargetUntilItIsEntered() {
        let board = OrderBoard()
        let host = NodeRef.Host.screen(board.screen)
        let g = board.group(board.b, board.d)
        #expect(board.store.treeTargets(entered: []).refs(on: host) == [board.a, board.c, g, board.e])

        board.model.selection = .element(board.b)
        #expect(board.model.enteredGroups == [g.node])
        #expect(board.store.treeTargets(entered: board.model.enteredGroups).refs(on: host) == [board.a, board.c, board.b, board.d, board.e])

        let g2 = board.group(g, board.c, named: "G2")
        #expect(board.store.treeTargets(entered: []).refs(on: host) == [board.a, g2, board.e])
        #expect(board.store.treeTargets(entered: [g2.node]).refs(on: host) == [board.a, board.c, g, board.e])

        board.store.update(g2.node) { $0.isHidden = true }
        #expect(board.store.treeTargets(entered: []).refs(on: host) == [board.a, board.e])
        #expect(board.store.treeTargets(entered: [g.node, g2.node]).refs(on: host) == [board.a, board.e])

        #expect(board.store.treeTargets(entered: []).refs(on: .canvas) == [board.note1, board.note2])
    }

    @Test func aLoopPicksWholeGroupsNeverMembersAlone() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        let b = try #require(board.store.canvasFrame(of: .element(board.b)))
        #expect(board.store.things(enclosedBy: board.loop(round: b.insetBy(dx: -5, dy: -5))).isEmpty)

        let box = try #require(board.store.canvasFrame(of: .element(g)))
        #expect(Set(board.store.things(enclosedBy: board.loop(round: box.insetBy(dx: -5, dy: -5)))) == [.element(g), .element(board.c)])

        let all = try #require(board.store.canvasFrame(of: board.selection(board.a, board.e))).insetBy(dx: -5, dy: -5)
        #expect(Set(board.store.things(enclosedBy: board.loop(round: all))) == [.element(board.a), .element(board.c), .element(g), .element(board.e)])

        board.store.setLocked(true, .element(g))
        #expect(Set(board.store.things(enclosedBy: board.loop(round: all))) == [.element(board.a), .element(board.c), .element(board.e)])
        board.store.setLocked(false, .element(g))
        board.store.update(g.node) { $0.isHidden = true }
        #expect(Set(board.store.things(enclosedBy: board.loop(round: all))) == [.element(board.a), .element(board.c), .element(board.e)])
    }

    @Test func aDragOnAGroupsTargetSelectsTheGroup() throws {
        let board = OrderBoard()
        board.store.updateCanvas { $0.snapsToGuides = false }
        board.model.tool = .select
        let g = board.group(board.b, board.d)
        let drags = CanvasDrags()
        board.model.drags = drags
        func drag(by dx: CGFloat, from start: CGPoint, owner: CanvasDrags.Owner) throws {
            _ = try #require(board.store.placed(g))
            drags.moveOnTarget(g, by: CGSize(width: dx, height: 0), startingAt: start, owner: owner, model: board.model)
        }

        for before in [nil, CanvasSelection.element(board.a)] {
            board.model.selection = before
            let owner = CanvasDrags.Owner()
            let start = board.middle(of: board.b)
            try drag(by: 10, from: start, owner: owner)
            #expect(board.model.selection == .element(g))
            #expect(drags.isDragging)
            #expect(board.store.isEditing)
            #expect(drags.groupOrigins.map { Set($0.keys) } == [.element(g)])
            #expect(drags.elementOrigin == nil)
            try drag(by: 20, from: start, owner: owner)
            drags.dropOnTarget(g, startingAt: start, owner: owner, model: board.model)
            #expect(!drags.isDragging)
            #expect(!board.store.isEditing)
            #expect(board.model.selection == .element(g))
        }

        board.model.selection = board.selection(board.a, g)
        let a = try #require(board.store.canvasFrame(of: .element(board.a)))
        let owner = CanvasDrags.Owner()
        let start = board.middle(of: board.d)
        try drag(by: 10, from: start, owner: owner)
        #expect(board.model.selection == board.selection(board.a, g))
        #expect(board.store.isEditing)
        #expect(board.store.canvasFrame(of: .element(board.a)) == a.offsetBy(dx: 10, dy: 0))
        drags.dropOnTarget(g, startingAt: start, owner: owner, model: board.model)
        #expect(!board.store.isEditing)
        #expect(board.model.selection == board.selection(board.a, g))
    }

    @Test func aDoubleTapOnASelectedGroupAmongSeveralGoesIntoIt() {
        let board = OrderBoard()
        let clock = TapClock(board.model)
        let g = board.group(board.b, board.d)
        board.model.selection = board.selection(board.a, g)
        let onB = board.middle(of: board.b)
        board.model.targetTapped(.element(g), at: onB)
        #expect(board.model.selection == .element(board.a))
        clock.wait(100)
        board.model.targetTapped(.element(g), at: onB)
        #expect(board.model.selection == board.selection(board.a, board.b))
    }

    @Test func hoverWorksOutTheTargetsOnceUntilSomethingChanges() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        let (onA, onB) = (board.middle(of: board.a), board.middle(of: board.b))
        let b = try #require(board.store.canvasFrame(of: .element(board.b)))
        let c = try #require(board.store.canvasFrame(of: .element(board.c)))
        let gap = CGPoint(x: b.midX, y: (b.maxY + c.minY) / 2)
        let start = CanvasWork.targetPasses
        for step in 0..<50 {
            _ = board.model.hoverTarget(at: step.isMultiple(of: 2) ? onA : onB)
        }
        #expect(CanvasWork.targetPasses - start == 1)
        #expect(board.model.hoverTarget(at: gap) == .element(g))

        board.model.selection = .element(board.b)
        #expect(board.model.hoverTarget(at: gap) == .screen(board.screen))
        #expect(board.model.hoverTarget(at: onB) == .element(board.b))
        #expect(CanvasWork.targetPasses - start == 2)

        board.model.selection = nil
        board.store.update(g.node) { $0.isHidden = true }
        #expect(board.model.hoverTarget(at: onB) == .screen(board.screen))
        #expect(CanvasWork.targetPasses - start == 3)
    }

    @Test func aDoubleTapWithAFingerRestingKeepsWhatItHolds() {
        let board = OrderBoard()
        let clock = TapClock(board.model)
        let g = board.group(board.b, board.d)
        let i = board.group(board.c, board.e, named: "I")
        let onB = board.middle(of: board.b)
        board.model.restingFingers = { [onB] }
        board.model.pick(.element(board.c))
        #expect(board.model.selection == board.selection(g, i))
        clock.wait(100)
        board.model.pick(.element(board.c))
        #expect(board.model.selection == board.selection(g, board.c))

        board.model.restingFingers = { [] }
        board.model.fingersLifted()
        clock.wait(1000)
        board.model.targetTapped(.element(g), at: onB)
        #expect(board.model.selection == board.selection(g, board.c))
    }

    @Test func aFingerRestingOnAMemberHoldsItsGroup() {
        let board = OrderBoard()
        _ = TapClock(board.model)
        let g = board.group(board.b, board.d)
        let onB = board.middle(of: board.b)
        board.model.restingFingers = { [onB] }
        board.model.pick(.element(board.a))
        #expect(board.model.selection == board.selection(g, board.a))

        board.model.restingFingers = { [] }
        board.model.fingersLifted()
        board.model.targetTapped(.element(g), at: onB)
        #expect(board.model.selection == board.selection(g, board.a))
    }
}

extension OrderBoard {
    fileprivate func addSecondScreen() -> TreeScreen.ID {
        store.addFreeScreen([], name: "Screen \(store.tree.screens.count + 1)", origin: CGPoint(x: 900, y: 50), scale: 0.5)
    }

    fileprivate func frame(of ref: NodeRef) -> CGRect? {
        store.ownFrame(ref.node)
    }

    fileprivate func canvasCentre(of ref: NodeRef) -> CGPoint? {
        guard let here = store.placed(ref.node) else { return nil }
        let rect = here.placement.canvasRect(for: here.frame)
        return CGPoint(x: rect.midX, y: rect.midY)
    }

    fileprivate func dragTarget(_ ref: NodeRef, by translation: CGSize, from start: CGPoint, owner: CanvasDrags.Owner, drags: CanvasDrags) {
        guard store.placed(ref) != nil else { return }
        drags.moveOnTarget(ref, by: translation, startingAt: start, owner: owner, model: model)
    }
}

extension OrderBoard {
    fileprivate func offsets(in group: NodeRef, of members: [NodeRef]) -> [CGPoint] {
        guard let box = store.ownFrame(group.node) else { return [] }
        return members.compactMap { store.ownFrame($0.node) }.map { CGPoint(x: $0.midX - box.midX, y: $0.midY - box.midY) }
    }
}

private func isNear(_ a: CGPoint?, _ b: CGPoint, within slack: CGFloat) -> Bool {
    guard let a else { return false }
    return abs(a.x - b.x) <= slack && abs(a.y - b.y) <= slack
}

@MainActor
@Suite("Group geometry")
struct GroupGeometryTests {
    @Test func movingAGroupMovesItsMembers() throws {
        let board = OrderBoard()
        board.store.updateCanvas { $0.snapsToGuides = false }
        board.model.tool = .select
        let g = board.group(board.b, board.d)
        let drags = CanvasDrags()
        board.model.drags = drags
        let (a, b, d) = (try #require(board.frame(of: board.a)), try #require(board.frame(of: board.b)), try #require(board.frame(of: board.d)))

        let others = board.store.canvasFrames(besides: [.element(g)])
        #expect(!others.contains(try #require(board.store.canvasFrame(of: .element(board.b)))))
        #expect(!others.contains(try #require(board.store.canvasFrame(of: .element(board.d)))))
        #expect(others.contains(try #require(board.store.canvasFrame(of: .element(board.a)))))

        let before = board.store.tree
        let mark = board.store.historyMark
        let owner = CanvasDrags.Owner()
        let start = board.middle(of: board.b)
        for dx in [5.0, 12.0, 20.0] {
            board.dragTarget(g, by: CGSize(width: dx, height: 0), from: start, owner: owner, drags: drags)
        }
        drags.dropOnTarget(g, startingAt: start, owner: owner, model: board.model)

        #expect(board.frame(of: board.b) == b.offsetBy(dx: 40, dy: 0))
        #expect(board.frame(of: board.d) == d.offsetBy(dx: 40, dy: 0))
        #expect(board.frame(of: board.a) == a)
        #expect(board.model.selection == .element(g))
        #expect(board.screenOrder == ["A", "C", "B", "D", "G", "E"])
        #expect(board.store.historyMark == mark + 1, "the drag is one step")
        #expect(board.undo.undoActionName == "Move")
        board.undo.undo()
        #expect(board.store.tree == before)

        board.model.selection = .element(g)
        let again = board.store.historyMark
        let other = CanvasDrags.Owner()
        drags.moveGroup(by: CGSize(width: 0, height: 4), startingAt: start, owner: other, model: board.model)
        drags.moveGroup(by: CGSize(width: 0, height: 10), startingAt: start, owner: other, model: board.model)
        drags.dropGroup(owner: other, model: board.model)
        #expect(board.frame(of: board.b) == b.offsetBy(dx: 0, dy: 20))
        #expect(board.frame(of: board.d) == d.offsetBy(dx: 0, dy: 20))
        #expect(board.store.historyMark == again + 1)
    }

    @Test func aLockedGroupDoesntMoveAndNeitherDoItsMembers() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        let box = try #require(board.store.canvasFrame(of: .element(g)))
        let (b, d) = (try #require(board.frame(of: board.b)), try #require(board.frame(of: board.d)))

        board.store.position([.element(g): CGPoint(x: box.minX + 20, y: box.minY)])
        #expect(board.frame(of: board.b) == b.offsetBy(dx: 40, dy: 0))
        #expect(board.frame(of: board.d) == d.offsetBy(dx: 40, dy: 0))
        #expect(board.store.canvasFrame(of: .element(g)) == box.offsetBy(dx: 20, dy: 0))

        board.store.setLocked(true, .element(g))
        let locked = board.store.tree
        board.store.position([.element(g): CGPoint(x: box.minX + 60, y: box.minY)])
        board.store.position([.element(board.b): CGPoint(x: box.minX - 40, y: box.minY)])
        #expect(board.store.tree == locked)
    }

    @Test func aMemberLockedOnItsOwnMovesWithItsGroup() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        board.store.update(board.b.node) { $0.isLocked = true }
        let box = try #require(board.store.canvasFrame(of: .element(g)))
        let (b, d) = (try #require(board.frame(of: board.b)), try #require(board.frame(of: board.d)))

        board.store.position([.element(g): CGPoint(x: box.minX + 20, y: box.minY - 10)])

        #expect(board.frame(of: board.b) == b.offsetBy(dx: 40, dy: -20))
        #expect(board.frame(of: board.d) == d.offsetBy(dx: 40, dy: -20))
        #expect(board.store.node(board.b.node)?.isLocked == true)
    }

    @Test func droppingAGroupOnAnotherScreenMovesItWhole() throws {
        let board = OrderBoard()
        board.store.updateCanvas { $0.snapsToGuides = false }
        board.model.tool = .select
        let second = board.addSecondScreen()
        let g = board.group(board.b, board.c, board.d)
        let drags = CanvasDrags()
        board.model.drags = drags
        let members = [board.b, board.c, board.d]
        let centres = try members.map { try #require(board.canvasCentre(of: $0)) }
        let before = board.store.tree
        let mark = board.store.historyMark

        let owner = CanvasDrags.Owner()
        let start = board.middle(of: board.c)
        board.dragTarget(g, by: CGSize(width: 400, height: 0), from: start, owner: owner, drags: drags)
        board.dragTarget(g, by: CGSize(width: 800, height: 0), from: start, owner: owner, drags: drags)
        drags.dropOnTarget(g, startingAt: start, owner: owner, model: board.model)

        let moved = NodeRef(host: .screen(second), node: g.node)
        #expect(board.model.selection == .element(moved))
        #expect(board.order(on: .screen(second)) == ["B", "C", "D", "G"])
        #expect(board.screenOrder == ["A", "E"])
        for (ref, centre) in zip(members, centres) {
            #expect(board.store.hostScreen(of: ref.node) == second)
            #expect(board.store.container(of: ref.node) == g.node)
            #expect(isNear(board.canvasCentre(of: ref), CGPoint(x: centre.x + 800, y: centre.y), within: 0.25))
        }
        #expect(board.store.historyMark == mark + 1, "the drag and its landing are one step")
        board.undo.undo()
        #expect(board.store.tree == before)

        let notes = board.group(board.note1, board.note2, named: "N")
        let note1 = try #require(board.canvasCentre(of: board.note1))
        let other = CanvasDrags.Owner()
        let onNote = board.middle(of: board.note1)
        board.dragTarget(notes, by: CGSize(width: -500, height: 0), from: onNote, owner: other, drags: drags)
        drags.dropOnTarget(notes, startingAt: onNote, owner: other, model: board.model)
        #expect(board.model.selection == .element(notes))
        for ref in [board.note1, board.note2, notes] {
            #expect(board.store.hostScreen(of: ref.node) == nil)
        }
        #expect(board.store.container(of: board.note1.node) == notes.node)
        #expect(isNear(board.canvasCentre(of: board.note1), CGPoint(x: note1.x - 500, y: note1.y), within: 0.001))
    }

    enum CutShort: CaseIterable {
        case swiftUICancels, toolChanges, twistTakesOver, pencilLands
    }

    @Test(arguments: CutShort.allCases)
    func aGroupDragCutShortLandsWhole(by cut: CutShort) throws {
        let board = OrderBoard()
        board.store.updateCanvas { $0.snapsToGuides = false }
        board.model.tool = .select
        let second = board.addSecondScreen()
        let g = board.group(board.b, board.c, board.d)
        let drags = CanvasDrags()
        board.model.drags = drags
        let landed = NodeRef(host: .screen(second), node: g.node)
        let before = board.store.tree
        let mark = board.store.historyMark

        let owner = CanvasDrags.Owner()
        let start = board.middle(of: board.c)
        if cut == .pencilLands {
            board.model.tool = .draw
            board.model.selection = .element(g)
            drags.moveGroup(by: CGSize(width: 400, height: 0), startingAt: start, owner: owner, model: board.model)
            drags.moveGroup(by: CGSize(width: 800, height: 0), startingAt: start, owner: owner, model: board.model)
        } else {
            board.dragTarget(g, by: CGSize(width: 400, height: 0), from: start, owner: owner, drags: drags)
            board.dragTarget(g, by: CGSize(width: 800, height: 0), from: start, owner: owner, drags: drags)
        }
        let box = try #require(board.store.canvasShape(of: .element(g)))
        let centres = try [board.b, board.c, board.d].map { try #require(board.canvasCentre(of: $0)) }

        switch cut {
        case .swiftUICancels:
            drags.cancel(owner, model: board.model)
            #expect(board.model.selection == .element(landed))
        case .toolChanges:
            board.model.tool = .draw
        case .twistTakesOver:
            #expect(board.model.beginTwist())
            #expect(board.model.selection == .element(landed), "it lands on the second screen as the twist begins")
            board.model.twist(by: 30)
            board.model.endTwist()
            board.dragTarget(landed, by: CGSize(width: 820, height: 0), from: start, owner: owner, drags: drags)
            drags.dropOnTarget(landed, startingAt: start, owner: owner, model: board.model)
            #expect(board.store.rotation(of: g.node) == 30)
            for (ref, centre) in zip([board.b, board.c, board.d], centres) {
                #expect(board.store.rotation(of: ref.node) == 30)
                #expect(isNear(board.canvasCentre(of: ref), Rotation.rotate(centre, about: box.centre, by: 30), within: 0.5))
            }
            #expect(board.undo.undoActionName == "Move and Rotate")
        case .pencilLands:
            let selected = try #require(board.model.selectionViewRect)
            board.model.pencilTouched(at: CGPoint(x: selected.midX, y: selected.midY))
            #expect(board.model.selection == nil)
            drags.cancel(owner, model: board.model)
            #expect(board.model.selection == nil, "let go of, it isn't selected again")
        }

        #expect(!drags.isDragging && !board.store.isEditing && !board.model.isAdjusting)
        #expect(board.order(on: .screen(second)) == ["B", "C", "D", "G"])
        #expect(board.members(of: landed) == ["B", "C", "D"])
        #expect(board.screenOrder == ["A", "E"])
        #expect(board.store.historyMark == mark + 1, "the drag and its landing are one step")
        board.undo.undo()
        #expect(board.store.tree == before)
    }

    @Test func aGroupLandingWhereThingsAreDrawnAtAnotherScaleArrivesWhole() throws {
        let board = OrderBoard()
        let big = try #require(board.store.addScreen(.iPhone, at: Placement(origin: CGPoint(x: 900, y: 50), scale: 1))).id
        let pair = board.store.add([
            OrderBoard.element(.button, named: "P", CGRect(x: 40, y: 760, width: 100, height: 40)),
            OrderBoard.element(.button, named: "Q", CGRect(x: 150, y: 760, width: 100, height: 40)),
        ], onScreen: board.screen)
        let g = board.group(pair[0], pair[1])
        let offsets = board.offsets(in: g, of: pair)
        let box = try #require(board.store.canvasFrame(of: .element(g)))
        let middle = CGPoint(x: box.midX + 900, y: box.midY)

        board.store.position([.element(g): CGPoint(x: box.minX + 900, y: box.minY)])
        let landed = board.store.rehost(g)
        #expect(landed == NodeRef(host: .screen(big), node: g.node))
        for (now, was) in zip(board.offsets(in: landed, of: pair), offsets) { #expect(isNear(now, was, within: 0.5)) }
        let (p, q) = (try #require(board.frame(of: pair[0])), try #require(board.frame(of: pair[1])))
        #expect(q.minX - p.maxX == 10, "still 10 of their own points apart")
        #expect(p.size == CGSize(width: 100, height: 40))
        let now = try #require(board.store.canvasFrame(of: .element(landed)))
        #expect(isNear(CGPoint(x: now.midX, y: now.midY), middle, within: 0.5), "its middle stays where it was dropped")

        let loose = [
            board.store.addOnCanvas(OrderBoard.element(.button, named: "R", CGRect(x: 500, y: 600, width: 100, height: 40)), scale: 1),
            board.store.addOnCanvas(OrderBoard.element(.button, named: "S", CGRect(x: 610, y: 600, width: 100, height: 40)), scale: 1),
        ]
        let h = board.group(loose[0], loose[1], named: "H")
        let looseOffsets = board.offsets(in: h, of: loose)
        let looseBox = try #require(board.store.canvasFrame(of: .element(h)))
        board.store.position([.element(h): CGPoint(x: looseBox.minX - 405, y: looseBox.minY - 320)])
        let onScreen = board.store.rehost(h)
        #expect(onScreen == NodeRef(host: .screen(board.screen), node: h.node))
        for (now, was) in zip(board.offsets(in: onScreen, of: loose), looseOffsets) { #expect(isNear(now, was, within: 0.5)) }
        #expect(board.frame(of: loose[0])?.size == CGSize(width: 100, height: 40))
    }

    @Test func aTwistCuttingShortADragOntoAnotherScaleGoesOnWithoutAJump() throws {
        let board = OrderBoard()
        board.store.updateCanvas { $0.snapsToGuides = false }
        board.model.tool = .select
        let big = try #require(board.store.addScreen(.iPhone, at: Placement(origin: CGPoint(x: 900, y: 50), scale: 1))).id
        let g = board.group(board.b, board.d)
        let drags = CanvasDrags()
        board.model.drags = drags
        let offsets = board.offsets(in: g, of: [board.b, board.d])

        let owner = CanvasDrags.Owner()
        let start = board.middle(of: board.b)
        board.dragTarget(g, by: CGSize(width: 800, height: 0), from: start, owner: owner, drags: drags)
        #expect(board.model.beginTwist())
        let landed = NodeRef(host: .screen(big), node: g.node)
        #expect(board.model.selection == .element(landed))
        for (now, was) in zip(board.offsets(in: landed, of: [board.b, board.d]), offsets) { #expect(isNear(now, was, within: 0.5)) }
        let frames = try [board.b, board.d].map { try #require(board.frame(of: $0)) }
        let box = try #require(board.store.canvasShape(of: .element(landed)))
        let centres = try [board.b, board.d].map { try #require(board.canvasCentre(of: $0)) }

        board.model.twist(by: 0)
        #expect(try [board.b, board.d].map { try #require(board.frame(of: $0)) } == frames, "held where it landed, nothing moves")
        board.model.twist(by: 30)
        for (ref, centre) in zip([board.b, board.d], centres) {
            #expect(board.store.rotation(of: ref.node) == 30)
            #expect(isNear(board.canvasCentre(of: ref), Rotation.rotate(centre, about: box.centre, by: 30), within: 0.75))
        }
        board.model.endTwist()
        drags.cancel(owner, model: board.model)
    }

    @Test func aMemberDraggedAloneToAnotherScreenLeavesTheGroup() throws {
        let board = OrderBoard()
        board.store.updateCanvas { $0.snapsToGuides = false }
        board.model.tool = .select
        let second = board.addSecondScreen()
        let g = board.group(board.b, board.c, board.d)
        let drags = CanvasDrags()
        board.model.drags = drags
        board.model.selection = .element(board.b)
        let owner = CanvasDrags.Owner()
        let start = board.middle(of: board.b)
        board.dragTarget(board.b, by: CGSize(width: 800, height: 0), from: start, owner: owner, drags: drags)
        drags.dropOnTarget(board.b, startingAt: start, owner: owner, model: board.model)

        #expect(board.model.selection == .element(NodeRef(host: .screen(second), node: board.b.node)))
        #expect(board.store.hostScreen(of: board.b.node) == second)
        #expect(board.store.container(of: board.b.node) == nil)
        #expect(board.members(of: g) == ["C", "D"])
        #expect(board.screenOrder == ["A", "C", "D", "G", "E"])
    }

    @Test func turningAGroupTurnsItsMembersAboutItsMiddleAndKeepsItsAngle() throws {
        let board = OrderBoard()
        let button = board.store.addOnCanvas(OrderBoard.element(.button, named: "button", CGRect(x: 480, y: 560, width: 320, height: 60)), scale: 1)
        let inner = board.group(board.note1, board.note2, named: "I") { $0.rotation = 10 }
        let g = board.group(button, inner)
        board.model.selection = .element(g)
        let before = board.store.tree
        let box = try #require(board.store.canvasShape(of: .element(g)))
        #expect(box.degrees == 0)
        let members = [button, board.note1, board.note2]
        let centres = try members.map { try #require(board.canvasCentre(of: $0)) }
        let outline = try #require(board.model.selectionShape)
        #expect(outline.degrees == 0 && close(outline.rect, box.rect, within: 0.000_1))

        #expect(board.model.canTurnSelection)
        #expect(board.model.beginTurn())
        board.model.turnSelection(by: 30, snaps: false)
        board.model.endTurn()

        #expect(board.store.rotation(of: g.node) == 30)
        #expect(board.store.rotation(of: inner.node) == 40)
        for (ref, centre) in zip(members, centres) {
            #expect(board.store.rotation(of: ref.node) == 30)
            #expect(isNear(board.canvasCentre(of: ref), Rotation.rotate(centre, about: box.centre, by: 30), within: 0.5))
        }
        #expect(board.model.selectionShape?.degrees == 30)
        #expect(board.store.canvasShape(of: .element(g))?.degrees == 30)
        #expect(board.model.selectionTurn == 30)
        #expect(board.undo.undoActionName == "Rotate")

        board.model.beginTurn()
        board.model.turnSelection(by: -30, snaps: false)
        board.model.endTurn()
        #expect(board.store.tree == before)

        board.model.rotateSelection(by: 20)
        board.model.selection = nil
        board.model.selection = .element(g)
        board.model.rotateSelection(by: 30)
        #expect(board.store.rotation(of: g.node) == 50)
        board.model.resetSelectionTurn()
        #expect(board.store.rotation(of: g.node) == nil)
        #expect(board.store.rotation(of: inner.node) == 10)
        #expect(board.store.rotation(of: button.node) == nil)
    }

    @Test func aMemberLockedOnItsOwnTurnsWithItsGroup() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        board.store.update(board.b.node) { $0.isLocked = true }
        board.model.selection = .element(g)
        let box = try #require(board.store.canvasShape(of: .element(g)))
        let centres = try [board.b, board.d].map { try #require(board.canvasCentre(of: $0)) }
        #expect(board.model.canTurnSelection)

        board.model.rotateSelection(by: 30)

        #expect(board.store.rotation(of: g.node) == 30)
        for (ref, centre) in zip([board.b, board.d], centres) {
            #expect(board.store.rotation(of: ref.node) == 30)
            #expect(isNear(board.canvasCentre(of: ref), Rotation.rotate(centre, about: box.centre, by: 30), within: 0.5))
        }

        board.model.selection = .element(board.b)
        #expect(!board.model.canTurnSelection)
        board.store.setLocked(true, .element(g))
        board.model.selection = .element(g)
        let locked = board.store.tree
        #expect(!board.model.canTurnSelection)
        board.model.rotateSelection(by: 30)
        board.model.resetSelectionTurn()
        #expect(board.store.tree == locked)
    }

    @Test func aSelectedGroupsOutlineGoesRoundRigidly() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        board.model.selection = .element(g)
        let before = try #require(board.model.selectionShape)

        board.model.rotateSelection(by: 30)

        let after = try #require(board.model.selectionShape)
        #expect(after.rect == before.rect && after.degrees == 30)
        #expect(board.store.canvasShape(of: .element(g)) == after, "the group's box is the outline, turned as one piece")
    }

    @Test func manyTurnsOfAGroupAddUpWithoutDrift() {
        let board = OrderBoard()
        let button = board.store.addOnCanvas(OrderBoard.element(.button, named: "button", CGRect(x: 480, y: 560, width: 320, height: 60)), scale: 1)
        board.store.update(button.node) { $0.rotation = 20 }
        let inner = board.group(board.note1, board.note2, named: "I") { $0.rotation = 10 }
        let g = board.group(button, inner)
        board.model.selection = .element(g)
        let before = board.store.tree

        for (index, angle) in [17.0, 29, 101, -147].enumerated() {
            #expect(board.model.beginTurn())
            board.model.turnSelection(by: angle, snaps: false)
            board.model.endTurn()
            if index == 1 {
                #expect(board.store.rotation(of: g.node) == 46)
                #expect(board.store.rotation(of: inner.node) == 56)
                #expect(board.store.rotation(of: button.node) == 66)
            }
        }
        #expect(board.store.tree == before)
    }

    @Test func aGroupsHandlesResizeItInProportion() {
        let frame = CGRect(x: 10, y: 20, width: 300, height: 400)
        let drag = CGSize(width: 60, height: -20)
        let group = CanvasDrags.resizeRule(for: .group, degrees: 30, corner: .bottomRight)(frame, drag).0
        let button = CanvasDrags.resizeRule(for: .button, degrees: 30, corner: .bottomRight)(frame, drag).0
        #expect(group == ElementLayout.resizedProportionally(frame, degrees: 30, from: .bottomRight, by: drag))
        #expect(button == ElementLayout.resizedTurned(frame, degrees: 30, from: .bottomRight, by: drag, kind: .button))
        #expect(group != button)
    }

    @Test func aCornerShrinksAsReadilyAsItGrows() {
        let box = CGRect(x: 0, y: 0, width: 300, height: 400)
        let shrunk = ElementLayout.resizedProportionally(box, degrees: 0, from: .bottomRight, by: CGSize(width: -30, height: 0))
        #expect(close(shrunk, CGRect(x: 0, y: 0, width: 270, height: 360), within: 0.001))
        let grown = ElementLayout.resizedProportionally(box, degrees: 0, from: .bottomRight, by: CGSize(width: 30, height: 0))
        #expect(close(grown, CGRect(x: 0, y: 0, width: 330, height: 440), within: 0.001))
        let mixed = ElementLayout.resizedProportionally(box, degrees: 0, from: .bottomRight, by: CGSize(width: -30, height: 10))
        #expect(close(mixed, CGRect(x: 0, y: 0, width: 270, height: 360), within: 0.001))
        let fromTop = ElementLayout.resizedProportionally(box, degrees: 0, from: .topLeft, by: CGSize(width: 30, height: 0))
        #expect(close(fromTop, CGRect(x: 30, y: 40, width: 270, height: 360), within: 0.001))
    }

    @Test func aGroupShrinksNoFurtherThanWhatIsInItCanGo() throws {
        let board = OrderBoard()
        let line = board.store.add([OrderBoard.element(.divider, named: "line", CGRect(x: 40, y: 300, width: 200, height: 1))], onScreen: board.screen)[0]
        let g = board.group(board.b, line)
        let box = try #require(board.frame(of: g))
        #expect(box == CGRect(x: 40, y: 190, width: 300, height: 111))

        board.store.resizeGroup(g, to: CGRect(x: box.minX, y: box.minY, width: box.width / 20, height: box.height / 20))

        let b = try #require(board.frame(of: board.b))
        #expect(close(b, CGRect(x: 40, y: 190, width: 48, height: 16), within: 0.001))
        let divider = try #require(board.frame(of: line))
        #expect(divider.height == 1)
        #expect(abs(divider.width - 32) < 0.001)
        #expect(abs(divider.midY - (190 + 110.5 * 0.16)) < 0.001)

        let small = try #require(board.frame(of: g))
        board.store.resizeGroup(g, to: CGRect(x: small.minX, y: small.minY, width: small.width * 2, height: small.height * 2))
        #expect(board.frame(of: line)?.height == 1)
        #expect(board.frame(of: board.b).map { abs($0.height - 32) < 0.001 } == true)
    }

    @Test func resizingAGroupScalesItsMembersInProportion() throws {
        let board = OrderBoard()
        var text = OrderBoard.element(.text, named: "T", CGRect(x: 40, y: 300, width: 200, height: 30))
        text.style.fontSize = 17
        let t = board.store.add([text], onScreen: board.screen)[0]
        let g = board.group(board.b, t, board.d)
        let members = [board.b, t, board.d]
        let box = try #require(board.frame(of: g))
        #expect(box == CGRect(x: 40, y: 190, width: 300, height: 400))
        let frames = try members.map { try #require(board.frame(of: $0)) }

        let doubled = ElementLayout.resizedProportionally(box, degrees: 0, from: .bottomRight, by: CGSize(width: 300, height: 200))
        #expect(doubled == CGRect(x: 40, y: 190, width: 600, height: 800))
        board.store.resizeGroup(g, to: doubled)

        for (ref, was) in zip(members, frames) {
            #expect(board.frame(of: ref) == CGRect(x: 40 + (was.minX - 40) * 2, y: 190 + (was.minY - 190) * 2, width: was.width * 2, height: was.height * 2))
        }
        #expect(board.frame(of: g) == doubled)
        #expect(board.store.node(t.node)?.style.fontSize == 17)

        let doubledFrames = try members.map { try #require(board.frame(of: $0)) }
        let item = try #require(board.store.placed(g))
        let drags = CanvasDrags()
        board.model.drags = drags
        let owner = CanvasDrags.Owner()
        let reach = Array(1...15) + Array((0...14).reversed())
        for (index, step) in reach.enumerated() {
            let translation = CGSize(width: CGFloat(step) * 4, height: CGFloat(step) * 3)
            drags.moveNode(g, by: translation, startingAt: CGPoint(x: 1, y: 1), findsNewHome: false, owner: owner, model: board.model) { _ in
                { origin, translation in
                    (ElementLayout.resizedProportionally(origin, degrees: item.degrees, from: .bottomRight, by: translation), [])
                }
            }
            if index == 14 {
                #expect(board.frame(of: g).map { close($0, CGRect(x: 40, y: 190, width: 720, height: 960), within: 0.001) } == true)
                #expect(board.frame(of: board.b).map { abs($0.width - 720) < 0.001 && abs($0.height - 240) < 0.001 } == true)
                #expect(board.undo.undoActionName == "Resize")
            }
        }
        drags.dropElement(g, findsNewHome: false, owner: owner, model: board.model)
        #expect(try members.map { try #require(board.frame(of: $0)) } == doubledFrames)
        #expect(board.frame(of: g) == doubled)
        #expect(!board.store.isEditing)
    }

    @Test func aTurnedGroupResizesWithoutShear() throws {
        let board = OrderBoard()
        board.store.update(board.b.node) { $0.rotation = 10 }
        let g = board.group(board.b, board.d) { $0.rotation = 30 }
        let item = try #require(board.store.placed(g))
        let placement = item.placement
        let fixed = TurnedRect(rect: placement.canvasRect(for: item.frame), degrees: 30).corner(.topLeft)
        let (b, d) = (try #require(board.frame(of: board.b)), try #require(board.frame(of: board.d)))

        let frame = ElementLayout.resizedProportionally(item.frame, degrees: 30, from: .bottomRight, by: CGSize(width: 60, height: 20))
        let s = frame.width / item.frame.width
        #expect(s > 1)
        #expect(abs(frame.height / item.frame.height - s) < 0.000_001)
        board.store.resizeGroup(g, to: frame)

        #expect(board.store.rotation(of: board.b.node) == 10)
        #expect(board.store.rotation(of: board.d.node) == nil)
        #expect(board.store.rotation(of: g.node) == 30)
        for (ref, was) in [(board.b, b), (board.d, d)] {
            let now = try #require(board.frame(of: ref))
            #expect(abs(now.width - was.width * s) < 0.000_1 && abs(now.height - was.height * s) < 0.000_1)
        }
        let now = try #require(board.store.canvasShape(of: .element(g)))
        let shapes = try [board.b, board.d].map { ref in
            let member = try #require(board.store.placed(ref))
            return TurnedRect(rect: member.frame, degrees: member.degrees)
        }
        let exact = try #require(TurnedRect.enclosing(shapes, at: 30))
        let start = TurnedRect(rect: frame, degrees: 30).corner(.topLeft)
        #expect(close(now.rect, placement.canvasRect(for: wholePointBox(round: exact.corners, at: 30, ownPointsFrom: start))))
        #expect(isNear(now.corner(.topLeft), fixed, within: 0.001))
    }
}

@MainActor
@Suite("A group as one thing")
struct GroupAsOneThingTests {
    @Test func duplicatingANestedGroupCopiesItWhole() throws {
        let board = OrderBoard()
        board.store.update(board.e.node) { $0.isLocked = true }
        let i = board.group(board.c, board.e, named: "I")
        let g = board.group(board.a, i, named: "G")
        #expect(board.screenOrder == ["B", "D", "A", "C", "E", "I", "G"])
        let before = board.store.tree
        board.model.selection = .element(g)

        board.model.duplicateSelection()

        #expect(board.screenOrder == ["B", "D", "A", "C", "E", "I", "G", "A", "C", "E", "I", "G"])
        let copies = Array(board.store.listed(on: .screen(board.screen)).suffix(5))
        let everything = before.listed(on: board.screen) + before.listed(on: nil)
        let originals = Set(everything.map(\.id))
        #expect(copies.allSatisfy { !originals.contains($0.id) }, "every copy is new")
        let copy = Dictionary(copies.map { ($0.name ?? "", $0) }, uniquingKeysWith: { first, _ in first })
        func container(_ name: String) -> UUID? { copy[name].flatMap { board.store.container(of: $0.id) } }
        let copiedG = try #require(copy["G"]?.id)
        let copiedI = try #require(copy["I"]?.id)
        #expect(board.model.selection == .element(.init(host: g.host, node: copiedG)), "the copy is selected")
        #expect(container("G") == nil)
        #expect(container("A") == copiedG && container("I") == copiedG)
        #expect(container("C") == copiedI && container("E") == copiedI)
        #expect(copy["E"]?.isLocked == true, "a member locked on its own is copied as it is")
        for name in ["A", "C", "E"] {
            let original = try #require(before.listed(on: board.screen).first { $0.name == name })
            let copied = try #require(copy[name])
            #expect(board.store.ownFrame(copied.id) == before.ownFrame(original.id)?.offsetBy(dx: 16, dy: 16),
                    "\(name) is copied 16 points down and to the right")
        }
        for node in everything {
            #expect(board.store.node(node.id) == node)
        }

        board.undo.undo()
        #expect(board.store.tree == before, "one step")
    }

    @Test func duplicatingAMemberPutsTheCopyJustInFrontOfItInItsGroup() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        #expect(board.screenOrder == ["A", "C", "B", "D", "G", "E"])
        let before = board.store.tree
        board.model.selection = .element(board.b)

        board.model.duplicateSelection()

        #expect(board.screenOrder == ["A", "C", "B", "B", "D", "G", "E"])
        guard case .element(let copy)? = board.model.selection else {
            Issue.record("the copy should be selected")
            return
        }
        #expect(copy != board.b)
        #expect(board.store.container(of: copy.node) == g.node)
        #expect(board.frame(of: copy) == before.ownFrame(board.b.node)?.offsetBy(dx: 16, dy: 16))
        board.undo.undo()
        #expect(board.store.tree == before, "one step")

        let nested = OrderBoard()
        let i = nested.group(nested.c, nested.e, named: "I")
        let outer = nested.group(nested.a, i, named: "G")
        nested.model.selection = .element(i)
        nested.model.duplicateSelection()
        #expect(nested.screenOrder == ["B", "D", "A", "C", "E", "I", "C", "E", "I", "G"])
        guard case .element(let copiedI)? = nested.model.selection else {
            Issue.record("the copy should be selected")
            return
        }
        #expect(nested.store.container(of: copiedI.node) == outer.node)
        #expect(nested.store.members(of: copiedI.node).map { $0.name ?? "" } == ["C", "E"])
    }

    @Test func duplicatingAScreenCopiesItsGroups() throws {
        let board = OrderBoard()
        let i = board.group(board.c, board.e, named: "I") { $0.isHidden = true }
        board.group(board.a, i, named: "G") { $0.isLocked = true }
        let before = board.store.tree
        board.model.selection = .screen(board.screen)

        board.model.duplicateSelection()

        guard case .screen(let copyID)? = board.model.selection else {
            Issue.record("the copy should be selected")
            return
        }
        #expect(copyID != board.screen)
        let copied = board.store.listed(on: .screen(copyID))
        #expect(copied.map { $0.name ?? "" } == board.screenOrder)
        let originals = Set((before.listed(on: board.screen) + before.listed(on: nil)).map(\.id))
        #expect(copied.allSatisfy { !originals.contains($0.id) }, "every copy is new")
        let copy = Dictionary(copied.map { ($0.name ?? "", $0) }, uniquingKeysWith: { first, _ in first })
        func container(_ name: String) -> UUID? { copy[name].flatMap { board.store.container(of: $0.id) } }
        #expect(copy["G"]?.kind == .group && copy["I"]?.kind == .group)
        #expect(container("G") == nil && container("B") == nil)
        #expect(container("A") == copy["G"]?.id && container("I") == copy["G"]?.id)
        #expect(container("C") == copy["I"]?.id && container("E") == copy["I"]?.id)
        #expect(copy["G"]?.isLocked == true && copy["I"]?.isHidden == true, "the groups keep their own lock and hide")
        #expect(copy["A"]?.isLocked == false && copy["C"]?.isHidden == false, "and the members theirs")
        #expect(board.store.listed(on: .screen(board.screen)) == before.listed(on: board.screen))

        board.undo.undo()
        #expect(board.store.tree == before, "one step")
    }

    @Test func deletingAGroupDeletesItsMembersEvenLockedOnes() {
        let board = OrderBoard()
        board.store.update(board.e.node) { $0.isLocked = true }
        let i = board.group(board.c, board.e, named: "I")
        let g = board.group(board.a, i, named: "G")
        let before = board.store.tree
        board.model.selection = .element(g)

        board.model.deleteSelection()

        #expect(board.screenOrder == ["B", "D"])
        #expect(board.model.selection == nil)
        board.undo.undo()
        #expect(board.store.tree == before, "one step")

        board.store.update(g.node) { $0.isLocked = true }
        let locked = board.store.tree
        board.model.selection = .element(g)
        board.model.deleteSelection()
        board.store.delete(.element(g))
        board.model.selection = .element(i)
        board.model.deleteSelection()
        #expect(board.store.tree == locked)

        board.store.update(g.node) { $0.isLocked = false }
        board.model.selection = board.selection(board.b, g)
        board.model.deleteSelection()
        #expect(board.screenOrder == ["D"])
    }

    @Test func hidingAGroupHidesItsMembersOnTheBoard() {
        let board = OrderBoard()
        let i = board.group(board.c, board.e, named: "I")
        let g = board.group(board.b, board.d)
        board.model.selection = .element(board.b)

        board.model.toggleHidden(g)

        #expect(board.store.node(g.node)?.isHidden == true, "the group's own flag")
        #expect(board.store.shownLeaves(on: board.screen).filter(\.isHidden).map { $0.name ?? "" } == ["B", "D"])
        #expect(board.store.node(board.b.node)?.isHidden == false && board.store.node(board.d.node)?.isHidden == false)
        #expect(board.model.selection == nil, "the member selected is let go of")

        board.model.toggleHidden(g)
        board.model.selection = board.selection(board.a, board.c)
        board.model.toggleHidden(i)
        #expect(board.model.selection == .element(board.a))
        board.model.toggleHidden(i)
        #expect(board.model.selection == .element(board.a))
    }

    @Test func aGroupsWidthFieldResizesInProportion() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        let box = try #require(board.frame(of: g))
        #expect(box == CGRect(x: 40, y: 190, width: 300, height: 400))

        board.model.setGroupBox(g, width: box.width * 2)

        #expect(board.frame(of: g) == CGRect(x: 40, y: 190, width: 600, height: 800))
        #expect(board.frame(of: board.b) == CGRect(x: 40, y: 190, width: 600, height: 200))
        #expect(board.frame(of: board.d) == CGRect(x: 40, y: 790, width: 600, height: 200))
        #expect(board.undo.undoActionName == "Format")
    }

    @Test func setGroupBoxGivenSuccessiveWidthsKeepsTheGroupSelectedAndEndsAtTheLast() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        board.model.selection = .element(g)
        let box = try #require(board.frame(of: g))

        for width: CGFloat in [box.width / 10, 3, 7, 70, 706] {
            board.model.setGroupBox(g, width: width)
            #expect(board.model.selection == .element(g), "the group stays selected after \(width)")
            #expect(board.store.node(g.node) != nil)
        }

        let frame = try #require(board.frame(of: g))
        #expect(abs(frame.width - 706) < 1, "the group should be 706 wide, not \(frame.width)")
    }

    @Test func aGroupsHeightFieldResizesInProportion() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        let box = try #require(board.frame(of: g))

        board.model.setGroupBox(g, height: box.height * 2)

        #expect(board.frame(of: g) == CGRect(x: 40, y: 190, width: 600, height: 800))
        #expect(board.frame(of: board.b) == CGRect(x: 40, y: 190, width: 600, height: 200))
        #expect(board.frame(of: board.d) == CGRect(x: 40, y: 790, width: 600, height: 200))
    }

    @Test func aGroupsXFieldMovesItInTheScreensPoints() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        let box = try #require(board.frame(of: g))
        let canvas = try #require(board.store.canvasShape(of: .element(g))?.rect)

        board.model.setGroupBox(g, x: box.minX + 10)

        #expect(board.frame(of: board.b)?.minX == 50)
        #expect(board.frame(of: board.d)?.minX == 50)
        #expect(board.frame(of: g) == box.offsetBy(dx: 10, dy: 0))
        #expect(board.store.canvasShape(of: .element(g))?.rect == canvas.offsetBy(dx: 5, dy: 0))

        board.model.setGroupBox(g, y: box.minY - 20)
        #expect(board.frame(of: board.b)?.minY == 170)
        #expect(board.frame(of: board.d)?.minY == 470)
        #expect(board.undo.undoActionName == "Format")
    }

    @Test func aLockedGroupsFieldsChangeNothing() {
        let board = OrderBoard()
        let g = board.group(board.b, board.d) { $0.isLocked = true }
        board.model.selection = .element(g)
        let before = board.store.tree

        board.model.setGroupBox(g, x: 0, y: 0)
        board.model.setGroupBox(g, width: 30)
        board.model.setGroupRotation(g, to: 45)

        #expect(board.store.tree == before)
    }

    @Test func aGroupsRotationFieldTurnsItAsOnePiece() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        board.model.selection = .element(g)
        let middle = try #require(board.store.canvasShape(of: .element(g))?.centre)
        let starts = try [board.b, board.d].map { try #require(board.canvasCentre(of: $0)) }

        board.model.setGroupRotation(g, to: 90)

        #expect(board.store.rotation(of: g.node) == 90)
        #expect(board.store.rotation(of: board.b.node) == 90)
        #expect(board.store.rotation(of: board.d.node) == 90)
        for (ref, start) in zip([board.b, board.d], starts) {
            #expect(isNear(board.canvasCentre(of: ref), Rotation.rotate(start, about: middle, by: 90), within: 0.5))
        }
        #expect(board.undo.undoActionName == "Format")

        board.model.setGroupRotation(g, to: 45)
        #expect(board.store.rotation(of: g.node) == 45)
        #expect(board.store.rotation(of: board.b.node) == 45)
    }

    @Test func aGroupAlignsWithItsScreenAsOneBlock() throws {
        let board = OrderBoard()
        board.store.update(board.d.node) { $0.frame.origin.x = 80 }
        let g = board.group(board.b, board.d)
        let offsets = board.offsets(in: g, of: [board.b, board.d])
        let width = try #require(board.store.device(of: board.screen)?.size.width)

        board.store.align(g, .right)

        #expect(board.frame(of: g)?.maxX == width)
        #expect(board.offsets(in: g, of: [board.b, board.d]) == offsets)
        board.store.align(g, .top)
        #expect(board.frame(of: g)?.minY == 0)
        #expect(board.frame(of: board.b)?.minY == 0)
    }

    @Test func aGroupIsStyledThroughItsMembers() {
        let board = OrderBoard()
        let i = board.group(board.c, board.e, named: "I")
        let g = board.group(board.b, i)
        board.model.selection = .element(g)
        #expect(board.model.selectedLeafNodes.map(\.ref) == [board.b, board.c, board.e])

        board.model.selection = board.selection(board.a, g)
        #expect(board.model.selectedLeafNodes.map(\.ref) == [board.a, board.b, board.c, board.e])
        let red = RGBColor(hex: 0xFF0000)
        board.model.changeNodes(board.model.selectedLeafNodes.map(\.ref.node), where: \.hasFill) { $0.style.tint = red }
        for ref in [board.a, board.b, board.c, board.e] {
            #expect(board.store.node(ref.node)?.style.tint == red)
        }
        #expect(board.store.node(board.d.node)?.style.tint != red)
        #expect(board.undo.undoActionName == "Format")
    }

    @Test func severalThingsTurnAGroupAmongThemAsOnePiece() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        board.model.selection = board.selection(board.a, g)
        let middle = try #require(board.store.canvasShape(of: .element(g))?.centre)
        let (a, b) = (try #require(board.canvasCentre(of: board.a)), try #require(board.canvasCentre(of: board.b)))

        board.model.setAngle(of: [board.a, g], to: 90)

        #expect(board.store.rotation(of: board.a.node) == 90)
        #expect(isNear(board.canvasCentre(of: board.a), a, within: 0.5), "A turns on its own pivot")
        #expect(board.store.rotation(of: g.node) == 90)
        #expect(board.store.rotation(of: board.b.node) == 90)
        #expect(isNear(board.canvasCentre(of: board.b), Rotation.rotate(b, about: middle, by: 90), within: 0.5), "B goes round G's middle")
        #expect(board.undo.undoActionName == "Format")
    }
}

@MainActor
@Suite("The layers tree")
struct LayerTreeTests {
    private func rows(_ board: OrderBoard, on host: TreeIndex.Host) -> [LayerLine] {
        let tree = board.store.tree
        func containers(_ node: LayerNode) -> [UUID] { (node.isContainer ? [node.id] : []) + node.children.flatMap(containers) }
        let open = Set((tree.screens.map(\.root) + tree.canvas).flatMap(containers))
        return LayerRows.lines(on: host, in: tree, index: board.store.index, open: open)
    }

    private func names(_ lines: [LayerLine]) -> [String] {
        lines.map(\.name)
    }

    @Test func theTreeListsTopmostFirstWithMembersUnderTheirGroup() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        let outer = board.group(board.a, g, named: "H")
        let lines = rows(board, on: .screen(board.screen))
        #expect(names(lines) == ["E", "H", "G", "D", "B", "A", "C"])
        #expect(lines.map(\.depth) == [0, 0, 1, 2, 2, 1, 0])
        #expect(lines.map(\.id) == [board.e, outer, g, board.d, board.b, board.a, board.c].map(\.node))
        #expect(names(rows(board, on: .canvas)) == ["note 2", "note 1"])
    }

    @Test func rowsKnowWhatIsHiddenAndLockedAboveThem() throws {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        board.store.update(g.node) { $0.isLocked = true; $0.isHidden = true }
        let lines = rows(board, on: .screen(board.screen))
        let node = try #require(lines.first { $0.ref == g })
        #expect(node.isDimmed && (node.isLocked || node.isLockedByAncestor))
        for child in lines.filter({ $0.list == .node(g.node) }) {
            #expect(child.isDimmed && (child.isLocked || child.isLockedByAncestor))
            #expect(!child.isHidden && !child.isLocked, "its own flags are its own")
        }
        #expect(lines.filter { $0.list == .node(g.node) }.count == 2)
        let other = try #require(lines.first { $0.name == "E" })
        #expect(!other.isDimmed && !(other.isLocked || other.isLockedByAncestor))
    }

    @Test func drawingsAreNotInTheTree() {
        let board = OrderBoard()
        #expect(!rows(board, on: .canvas).contains { $0.ref == board.drawing })
        #expect(LayerRows.drawings(in: board.store.tree) == [board.drawing.node])
        board.addNote(named: "note 3", at: CGPoint(x: 900, y: 100))
        #expect(LayerRows.drawings(in: board.store.tree) == [board.drawing.node])
    }

    @Test func aRowTapAddsOrTakesOutExactlyThatThing() {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)

        board.model.selection = .element(g)
        board.model.pickInList(.element(board.b))
        #expect(board.model.selection == .element(board.b), "the group is B's container, so B replaces it")

        board.model.selection = .element(board.a)
        board.model.pickInList(.element(board.b))
        #expect(board.model.selection == board.selection(board.a, board.b))

        board.model.pickInList(.element(board.b))
        #expect(board.model.selection == .element(board.a), "a selected thing is taken out")

        board.model.selection = .element(board.b)
        board.model.pickInList(.element(g))
        #expect(board.model.selection == .element(g), "adding the group folds B into it")
        #expect(board.model.tool == .select)
    }

    @Test func addingAGroupFoldsInWhatIsSelectedAtAnyDepth() {
        let board = OrderBoard()
        let i = board.group(board.c, board.e, named: "I")
        let g = board.group(board.a, i, named: "G")
        board.model.selection = board.selection(board.c, board.b)
        board.model.pickInList(.element(g))
        #expect(board.model.selection == board.selection(board.b, g))
    }

    @Test func aGroupAddedFromThePanelIsNeverDuplicatedWithItsMember() {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        board.model.selection = .element(board.b)
        board.model.pickInList(.element(g))
        board.model.duplicateSelection()
        #expect(board.screenOrder.filter { $0 == "B" }.count == 2, "B is copied once, with its group")
        #expect(board.screenOrder.filter { $0 == "D" }.count == 2)
        #expect(board.screenOrder.filter { $0 == "G" }.count == 2)
    }

    @Test func aCanvasTapOnAGroupFoldsItsSelectedMembersToo() {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        board.model.selection = board.selection(board.a, board.b)
        board.model.pick(.element(g))
        #expect(board.model.selection == board.selection(board.a, g), "the tap picks the group, and B goes into it")
    }

    @Test func unlockingAMemberLockedOnlyByItsGroupUnlocksTheGroup() {
        let board = OrderBoard()
        let g = board.group(board.b, board.d)
        board.store.update(g.node) { $0.isLocked = true }
        #expect(board.store.isLockedWithItsContainers(board.b.node))
        board.model.toggleLock(board.b)
        #expect(board.store.node(g.node)?.isLocked == false)
        #expect(board.store.node(board.b.node)?.isLocked == false, "never locks the member it was asked to unlock")
        board.model.toggleLock(board.b)
        #expect(board.store.node(board.b.node)?.isLocked == true)
    }

    @Test func aLockedDrawingIsTouchedAboveTheNoteItIsDrawnAbove() throws {
        let board = OrderBoard()
        board.store.update(board.drawing.node) { $0.isLocked = true }
        let note = board.addNote(named: "note 3", at: CGPoint(x: 540, y: 380))
        let ink = try #require(board.store.ownFrame(board.drawing.node))
        let point = CGPoint(x: ink.midX, y: ink.midY)
        #expect(board.store.ownFrame(note.node)?.contains(point) == true, "they overlap there")

        #expect(board.model.hoverTarget(at: point) == .element(board.drawing))
        let targets = board.store.treeTargets(entered: []).refs(on: .canvas)
        let drawingIndex = try #require(targets.firstIndex(of: board.drawing))
        let noteIndex = try #require(targets.firstIndex(of: note))
        #expect(drawingIndex > noteIndex, "the targets lie as the canvas draws")
        let elements = try #require(board.store.treeTargets(entered: []).byHost[.canvas])
        #expect(elements.last?.id == board.drawing.node)
    }
}
