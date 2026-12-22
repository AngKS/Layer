import CoreGraphics
import Foundation
@testable import Layer
import Testing

@Suite struct FlowPlayTests {
    private let screens = ["Home", "A", "B", "C"].map { TreeScreen(name: $0, origin: .zero, scale: 1, deviceID: nil) }
    private var ids: [UUID] { screens.map(\.id) }

    private func play(_ actions: [LayerInteraction]) -> PreviewPlay.Session {
        actions.reduce(PreviewPlay.start(on: ids[0])) { PreviewPlay.applying($1, to: $0, screens: screens) }
    }

    private func names(_ session: PreviewPlay.Session) -> [[String]] {
        session.layers.map { layer in layer.entries.map { entry in screens.first { $0.id == entry.screenID }?.name ?? "?" } }
    }

    @Test func everyActionFromEveryPlaceLandsWhereIOSWould() {
        let push = LayerInteraction.push(screenID: ids[3]), sheet = LayerInteraction.presentSheet(screenID: ids[3])
        let cover = LayerInteraction.fullScreenCover(screenID: ids[3]), tab = LayerInteraction.switchTab(screenID: ids[3])
        let places: [(actions: [LayerInteraction], layers: [[String]], back: [[String]])] = [
            ([], [["Home"]], [["Home"]]),
            ([.push(screenID: ids[1])], [["Home", "A"]], [["Home"]]),
            ([.presentSheet(screenID: ids[1])], [["Home"], ["A"]], [["Home"]]),
            ([.fullScreenCover(screenID: ids[1])], [["Home"], ["A"]], [["Home"]]),
            ([.presentSheet(screenID: ids[1]), .push(screenID: ids[2])], [["Home"], ["A", "B"]], [["Home"], ["A"]]),
            ([.push(screenID: ids[1]), .presentSheet(screenID: ids[2])], [["Home", "A"], ["B"]], [["Home", "A"]]),
            ([.presentSheet(screenID: ids[1]), .presentSheet(screenID: ids[2])], [["Home"], ["A"], ["B"]], [["Home"], ["A"]]),
            ([.switchTab(screenID: ids[1])], [["A"]], [["A"]]),
        ]
        for place in places {
            let session = play(place.actions)
            #expect(names(session) == place.layers)
            #expect(names(PreviewPlay.goingBack(session)) == place.back)
            #expect(names(PreviewPlay.applying(.dismiss(), to: session, screens: screens)) == place.back)
            var pushed = place.layers
            pushed[pushed.count - 1].append("C")
            #expect(names(PreviewPlay.applying(push, to: session, screens: screens)) == pushed)
            #expect(names(PreviewPlay.applying(sheet, to: session, screens: screens)) == place.layers + [["C"]])
            #expect(names(PreviewPlay.applying(cover, to: session, screens: screens)) == place.layers + [["C"]])
            #expect(names(PreviewPlay.applying(tab, to: session, screens: screens)) == [["C"]])
            #expect(names(PreviewPlay.closingModal(session)) == (place.layers.count > 1 ? Array(place.layers.dropLast()) : place.layers))
        }
    }

    @Test func randomPlayAlwaysKeepsAScreenAndAWayBack() {
        var random = Seeded(state: 20_261_222)
        for _ in 0..<300 {
            var session = PreviewPlay.start(on: ids[0])
            for _ in 0..<40 {
                let target = ids.randomElement(using: &random)!
                let transition = FlowTransition(animation: FlowTransition.Animation.allCases.randomElement(using: &random)!)
                let before = session
                let actions: [LayerInteraction] = [
                    .push(screenID: target, transition: transition), .presentSheet(screenID: target, transition: transition),
                    .fullScreenCover(screenID: target, transition: transition), .switchTab(screenID: target, transition: transition),
                    .dismiss(transition: transition), .push(screenID: UUID()),
                ]
                let action = actions.randomElement(using: &random)!
                session = PreviewPlay.applying(action, to: session, screens: screens)
                #expect(ids.contains(session.shown))
                #expect(session.layers.allSatisfy { !$0.entries.isEmpty })
                #expect(session.layers[0].presentation == .root)
                switch action {
                case .presentSheet, .fullScreenCover:
                    #expect(PreviewPlay.closingModal(session).layers == before.layers)
                case .push where session != before:
                    #expect(PreviewPlay.goingBack(session).layers == before.layers)
                default:
                    break
                }
                let planes = FlowStage.planes(of: session)
                #expect(Set(planes.map(\.id)).count == planes.count)
                #expect(planes.allSatisfy { Set($0.pages.map(\.id)).count == $0.pages.count })
                #expect(FlowStage.planes(of: session, settled: true).last?.pages.map(\.screenID) == [session.shown])
            }
            for _ in 0..<100 where session.canGoBack { session = PreviewPlay.goingBack(session) }
            #expect(!session.canGoBack)
        }
    }

    @Test func aPushSlidesOneCopyOfEachScreenAndBackRunsItInReverse() throws {
        let pushed = play([.push(screenID: ids[1])])
        let forward = try #require(FlowStage.planes(of: pushed).first)
        #expect(forward.pages.map(\.screenID) == [ids[0], ids[1]])
        #expect(forward.pages[0].path == FlowStage.Path(to: FlowStage.Pose(x: -0.3)))
        #expect(forward.pages[1].path == FlowStage.Path(from: FlowStage.Pose(x: 1)))
        let back = try #require(FlowStage.planes(of: PreviewPlay.goingBack(pushed)).first)
        #expect(back.pages.map(\.screenID) == [ids[0], ids[1]])
        #expect(back.pages[0].path == FlowStage.Path(from: FlowStage.Pose(x: -0.3)))
        #expect(back.pages[1].path == FlowStage.Path(to: FlowStage.Pose(x: 1)))
    }

    @Test func modalsRiseOverAScreenThatStaysPutAndFallAwayAgain() throws {
        for modal in [LayerInteraction.presentSheet(screenID: ids[1]), .fullScreenCover(screenID: ids[1])] {
            let open = play([modal])
            let rising = FlowStage.planes(of: open)
            #expect(rising.map { $0.pages.map(\.screenID) } == [[ids[0]], [ids[1]]])
            #expect(rising[0].path == FlowStage.Path())
            #expect(rising[1].path == FlowStage.Path(from: FlowStage.Pose(y: 1)))
            let falling = FlowStage.planes(of: PreviewPlay.goingBack(open))
            #expect(falling[0].path == FlowStage.Path())
            #expect(falling[1].path == FlowStage.Path(to: FlowStage.Pose(y: 1)))
        }
    }

    @Test func aChosenAnimationIsUsedForModalsAndForDismissLinks() throws {
        let side = play([.fullScreenCover(screenID: ids[1], transition: FlowTransition(animation: .slideLeft))])
        #expect(FlowStage.planes(of: side).last?.path.from == FlowStage.Pose(x: 1))
        let left = PreviewPlay.applying(.dismiss(transition: FlowTransition(animation: .slideLeft)), to: side, screens: screens)
        #expect(FlowStage.planes(of: left).last?.path.to == FlowStage.Pose(x: -1))
        let reversed = PreviewPlay.goingBack(side)
        #expect(FlowStage.planes(of: reversed).last?.path.to == FlowStage.Pose(x: 1))
        let instant = play([.push(screenID: ids[1], transition: FlowTransition(animation: .instant))])
        #expect(FlowStage.planes(of: instant) == FlowStage.planes(of: instant, settled: true))
        #expect(!FlowStage.movesOnScreen(try #require(PreviewPlay.goingBack(instant).step)))
    }

    @Test func aTapReachesTurnedClippedAndScrolledThings() throws {
        var turned = LayerNode(kind: .button)
        turned.frame = CGRect(x: 100, y: 100, width: 200, height: 40)
        turned.rotation = 90
        turned.interaction = .dismiss()
        var row = LayerNode(kind: .group)
        row.frame = CGRect(x: 20, y: 400, width: 200, height: 60)
        row.layout = .stack(LayerNode.Stack(axis: .horizontal, scrolls: true))
        row.children = (0..<4).map { index in
            var button = LayerNode(kind: .button)
            button.frame = CGRect(x: CGFloat(index) * 100, y: 0, width: 90, height: 60)
            button.interaction = .push(screenID: ids[1])
            return button
        }
        var screen = screens[0]
        screen.root.children = [turned, row]
        #expect(PreviewPlay.hit(CGPoint(x: 200, y: 40), in: screen.root, components: [])?.node.id == turned.id)
        #expect(PreviewPlay.hit(CGPoint(x: 110, y: 120), in: screen.root, components: []) == nil)
        #expect(PreviewPlay.hit(CGPoint(x: 250, y: 430), in: screen.root, components: []) == nil)
        let area = try #require(PreviewPlay.scrollArea(at: CGPoint(x: 60, y: 430), in: screen, components: []))
        #expect(area.limit == 190)
        var session = PreviewPlay.start(on: screen.id)
        session.scrolls[area.slot] = area.limit
        let live = PreviewPlay.applyingLive(session, to: screen, components: [])
        #expect(PreviewPlay.hit(CGPoint(x: 200, y: 430), in: live.root, components: [])?.node.id == row.children[3].id)
        #expect(PreviewPlay.scrollArea(at: CGPoint(x: 60, y: 430), in: live, scrolled: session.scrolls, components: []) == area)
    }

    @Test func onlyButtonsAndLinkedElementsHaveAHandle() {
        var button = LayerNode(kind: .button), text = LayerNode(kind: .text), linked = LayerNode(kind: .text), placed = LayerNode(kind: .group)
        button.frame = CGRect(x: 20, y: 80, width: 120, height: 44)
        text.frame = CGRect(x: 20, y: 180, width: 120, height: 44)
        linked.frame = CGRect(x: 20, y: 280, width: 120, height: 44)
        linked.interaction = .push(screenID: ids[1])
        let component = UserComponent(name: "Go", root: button)
        placed.instance = ComponentInstance(componentID: component.id)
        placed.frame = CGRect(x: 20, y: 380, width: 120, height: 44)
        var screen = screens[0]
        screen.root.children = [button, text, linked, placed]
        let items = FlowGeometry.linkableItems(on: screen, components: [component])
        #expect(items.map { $0.instanceID ?? $0.node.id } == [button.id, text.id, linked.id, placed.id])
        button.controlState = .disabled
        screen.root.children = [button]
        #expect(FlowGeometry.linkableItems(on: screen, components: []).isEmpty)
    }

    @Test @MainActor func tappingAgainInFlowPicksWhatIsAroundAndEverythingCanBeLinked() throws {
        let (model, _) = linkedModel()
        let screens = model.store.tree.screens
        var photo = LayerNode(kind: .image), card = LayerNode(kind: .card)
        photo.frame = CGRect(x: 10, y: 10, width: 80, height: 80)
        card.frame = CGRect(x: 40, y: 500, width: 200, height: 100)
        card.children = [photo]
        model.store.apply { $0.screens[0].root.children += [card] }
        model.setCanvasMode(.flow)
        let home = try #require(model.store.treeScreen(screens[0].id))
        func tap(_ id: UUID) throws {
            let item = try #require(FlowItem.all(in: home.root, components: []).first { $0.node.id == id })
            let place = model.viewport.viewRect(for: FlowGeometry.nodeCanvasFrame(item.frame, on: home))
            model.flowTapped(at: CGPoint(x: place.midX, y: place.midY))
        }
        try tap(photo.id)
        #expect(model.flowLink?.nodeID == photo.id)
        #expect(model.flowNodeWithoutLink?.id == photo.id)
        try tap(photo.id)
        #expect(model.flowLink?.nodeID == card.id)
        model.wireFlow(from: AppModel.FlowDraft(nodeID: card.id, sourceScreenID: home.id, point: .zero), to: screens[1].id)
        #expect(model.store.node(card.id)?.interaction == .push(screenID: screens[1].id))
        model.selection = nil
        #expect(model.flowLink == nil)
        try tap(photo.id)
        #expect(model.flowLink?.nodeID == card.id)
        model.selection = .element(try #require(model.store.ref(of: photo.id)))
        #expect(model.flowLink?.nodeID == photo.id)
    }

    @Test func aWireToAScreenOnTheLeftEndsAtItsNearEdge() {
        let connector = FlowGeometry.connector(from: CGRect(x: 600, y: 100, width: 100, height: 40), to: CGRect(x: 0, y: 0, width: 393, height: 852))
        #expect(connector.end == CGPoint(x: 393, y: 426))
        #expect(connector.control1.x > connector.start.x)
        #expect(connector.control2.x > connector.end.x)
    }

    @Test func aPhoneDesignFillsAPhoneAndIsFramedOnATablet() {
        let design = CGSize(width: 393, height: 852)
        for phone in [CGSize(width: 402, height: 874), CGSize(width: 440, height: 956), CGSize(width: 375, height: 667)] {
            #expect(FlowStage.fills(design, in: phone))
            #expect(FlowStage.area(for: design, in: phone) == phone)
        }
        let tablet = CGSize(width: 1210, height: 834)
        #expect(!FlowStage.fills(design, in: tablet))
        #expect(FlowStage.area(for: design, in: tablet).height == 834)
        #expect(FlowStage.fills(CGSize(width: 820, height: 1180), in: CGSize(width: 834, height: 1210)))
        #expect(!FlowStage.fills(design, in: .zero))
    }

    @Test func aTouchLandsOnTheSamePlaceInTheDesign() {
        let design = CGSize(width: 400, height: 800)
        #expect(FlowStage.screenPoint(CGPoint(x: 220, y: 100), on: design, in: CGSize(width: 440, height: 900)) == CGPoint(x: 200, y: 100 / 1.1))
        #expect(FlowStage.screenPoint(CGPoint(x: 500, y: 200), on: design, in: CGSize(width: 1000, height: 400)) == CGPoint(x: 200, y: 400))
    }

    @Test func onlyMovesThatLeaveWithTheFingerFollowIt() {
        let screens = (0..<2).map { TreeScreen(name: "\($0)", origin: .zero, scale: 1, deviceID: nil) }
        let start = PreviewPlay.start(on: screens[0].id)
        func undone(_ interaction: LayerInteraction) -> PreviewPlay.Session {
            PreviewPlay.goingBack(PreviewPlay.applying(interaction, to: start, screens: screens))
        }
        let id = screens[1].id
        #expect(FlowStage.followsFinger(undone(.push(screenID: id))))
        #expect(FlowStage.followsFinger(undone(.presentSheet(screenID: id))))
        #expect(!FlowStage.followsFinger(undone(.push(screenID: id, transition: FlowTransition(animation: .slideRight)))))
        #expect(!FlowStage.followsFinger(undone(.push(screenID: id, transition: FlowTransition(animation: .instant)))))
        #expect(!FlowStage.followsFinger(start))
    }

    @Test func halfwayThroughAMoveIsHalfwayBetweenItsPoses() {
        let path = FlowStage.Path(from: FlowStage.Pose(x: 1, opacity: 0), to: FlowStage.Pose(y: 1))
        #expect(path.pose(at: 0) == path.from)
        #expect(path.pose(at: 0.5) == FlowStage.Pose(x: 0.5, y: 0.5, opacity: 0.5))
        #expect(path.pose(at: 1) == path.to)
    }

    @Test func aPressDimsOnlyWhatIsPressed() {
        var button = LayerNode(kind: .button)
        button.style.opacity = 0.8
        let inside = LayerNode(kind: .button)
        var group = LayerNode(kind: .group)
        group.children = [inside, LayerNode(kind: .title)]
        let component = UserComponent(name: "Row", root: group)
        var instance = LayerNode(kind: .group)
        instance.instance = ComponentInstance(componentID: component.id)
        instance.frame = CGRect(x: 5, y: 6, width: 70, height: 80)
        var screen = TreeScreen(name: "Home", origin: .zero, scale: 1, deviceID: nil)
        screen.root.children = [button, instance]
        var session = PreviewPlay.start(on: screen.id)
        #expect(PreviewPlay.applyingLive(session, to: screen, components: [component]) == screen)
        session.pressed = PreviewPlay.LiveSlot(nodeID: button.id)
        let first = PreviewPlay.applyingLive(session, to: screen, components: [component]).root.children
        #expect(abs((first[0].style.opacity ?? 1) - 0.44) < 0.001)
        #expect(first[1] == instance)
        session.pressed = PreviewPlay.LiveSlot(nodeID: inside.id, instanceID: instance.id)
        let second = PreviewPlay.applyingLive(session, to: screen, components: [component]).root.children
        #expect(second[0] == button)
        #expect(second[1].frame == instance.frame)
        #expect(second[1].children[0].style.opacity == 0.55)
        #expect(second[1].children[1].style.opacity == nil)
    }

    @Test @MainActor func wiringEditingAndDeletingAreEachOneUndoStep() throws {
        let (model, button) = linkedModel()
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.store.undoManager = undo
        let home = model.store.tree.screens[0].id, detail = model.store.tree.screens[1].id
        let draft = AppModel.FlowDraft(nodeID: button, sourceScreenID: home, point: .zero)
        model.wireFlow(from: draft, to: home)
        #expect(model.store.node(button)?.interaction == nil)
        model.wireFlow(from: draft, to: detail)
        #expect(model.store.node(button)?.interaction == .push(screenID: detail))
        #expect(model.flowLink?.nodeID == button)
        model.updateFlowInteraction(.presentSheet(screenID: detail))
        undo.undo()
        #expect(model.store.node(button)?.interaction == .push(screenID: detail))
        undo.undo()
        #expect(model.store.node(button)?.interaction == nil)
        #expect(model.flowNodeWithoutLink?.id == button)
        model.wireFlow(from: draft, to: detail)
        model.updateFlowInteraction(nil)
        #expect(model.store.node(button)?.interaction == nil)
        undo.undo()
        #expect(model.store.node(button)?.interaction == .push(screenID: detail))
    }

    @Test @MainActor func aComponentKeepsItsOwnLinkInOnePlace() throws {
        let (model, button) = linkedModel()
        let screens = model.store.tree.screens
        model.store.asOneStep { model.store.wire(button, to: .push(screenID: screens[1].id)) }
        _ = model.store.makeComponent(from: try #require(model.store.node(button)), named: "Go")
        let links = FlowGeometry.links(in: model.store.tree)
        #expect(links.map(\.instanceID) == [button])
        let placed = try #require(model.store.node(button))
        #expect(model.store.linkSource(of: placed).interaction == .push(screenID: screens[1].id))
        model.selection = .element(try #require(model.store.ref(of: button)))
        model.setCanvasMode(.flow)
        #expect(model.flowLink?.instanceID == button)
        let code = SwiftUICodeGenerator.code(for: model.store.tree.screens[0], in: SwiftUICodeGenerator.Context(model.store.tree),
                                             settings: CodeSettings(layout: .structure, includesPreview: false, usesNavigationTitle: false))
        #expect(code.components(separatedBy: "NavigationLink {").count == 2)
        #expect(code.contains("struct Detail: View {"))
        #expect(code.contains("Text(button)"))
        model.selectFlowLink(links[0])
        model.updateFlowInteraction(nil)
        #expect(FlowGeometry.links(in: model.store.tree).isEmpty)
    }

    @Test @MainActor func aLinkInAComponentInsideAComponentCanBeEdited() {
        let (model, _) = linkedModel()
        let detail = model.store.tree.screens[1].id
        var button = LayerNode(kind: .button)
        button.frame = CGRect(x: 0, y: 0, width: 80, height: 40)
        button.interaction = .push(screenID: detail)
        func group(_ children: [LayerNode], of component: UserComponent? = nil, at y: CGFloat = 0) -> LayerNode {
            var group = LayerNode(kind: .group)
            group.frame = CGRect(x: 0, y: y, width: 100, height: 50)
            group.children = children
            group.instance = component.map { ComponentInstance(componentID: $0.id) }
            return group
        }
        let inner = UserComponent(name: "Inner", root: group([button]))
        let outer = UserComponent(name: "Outer", root: group([group([], of: inner)]))
        model.store.apply {
            $0.components = [inner, outer]
            $0.screens[0].root.children += [group([], of: outer, at: 300), group([], of: outer, at: 400)]
        }
        let links = FlowGeometry.links(in: model.store.tree)
        #expect(links.count == 2)
        #expect(Set(links.map(\.id)).count == 2)
        model.selectFlowLink(links[0])
        model.updateFlowInteraction(.presentSheet(screenID: detail))
        #expect(FlowGeometry.links(in: model.store.tree).allSatisfy { $0.interaction == .presentSheet(screenID: detail) })
    }

    @Test func exportedTabsInsideAComponentReplaceTheWholeScreen() throws {
        var tab = LayerNode(kind: .button), card = LayerNode(kind: .card), instance = LayerNode(kind: .group), root = LayerNode(kind: .group)
        tab.frame = CGRect(x: 0, y: 0, width: 80, height: 40)
        tab.interaction = .switchTab(screenID: ids[1])
        root.frame = CGRect(x: 0, y: 0, width: 200, height: 40)
        root.children = [tab]
        let bar = UserComponent(name: "Bar", root: root)
        instance.instance = ComponentInstance(componentID: bar.id)
        instance.frame = CGRect(x: 20, y: 700, width: 200, height: 40)
        card.frame = CGRect(x: 20, y: 100, width: 200, height: 100)
        card.interaction = .push(screenID: ids[1])
        var info = LayerNode(kind: .button), home = screens[0], detail = screens[1]
        info.frame = CGRect(x: 20, y: 100, width: 200, height: 40)
        info.interaction = .push(screenID: ids[2])
        home.root.children = [card, instance]
        detail.root.children = [info]
        var content = TreeContent()
        content.components = [bar]
        content.screens = [home, detail, screens[2]]
        let files = SwiftUICodeGenerator.files(for: content, settings: CodeSettings(layout: .structure, includesPreview: false, usesNavigationTitle: false))
        let name = "showsTab\(SwiftUICodeGenerator.sheetToken(ids[1]))"
        let screen = try #require(files.first { $0.name == "Home.swift" || $0.name == "HomeScreen.swift" }?.source)
        let component = try #require(files.first { $0.name == "UserComponents.swift" }?.source)
        #expect(component.contains("var \(name): Binding<Bool>"))
        #expect(component.contains("\(name).wrappedValue = true"))
        #expect(!component.contains("if \(name)"))
        #expect(screen.contains("\(name): $\(name)"))
        #expect(screen.contains("if \(name) {\n            NavigationStack { "))
        #expect(screen.contains("NavigationLink {"))
    }

    @Test @MainActor func slidingTheDurationIsOneUndoStep() {
        let (model, button) = linkedModel()
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.store.undoManager = undo
        let screens = model.store.tree.screens
        model.wireFlow(from: AppModel.FlowDraft(nodeID: button, sourceScreenID: screens[0].id, point: .zero), to: screens[1].id)
        for step in 1...20 { model.slideFlowDuration(to: 0.2 + Double(step) * 0.04) }
        model.finishSlidingFlowDuration()
        #expect(abs((model.store.node(button)?.interaction?.transition.duration ?? 0) - 1) < 0.001)
        undo.undo()
        #expect(model.store.node(button)?.interaction == .push(screenID: screens[1].id))
        undo.undo()
        #expect(model.store.node(button)?.interaction == nil)
    }

    @Test @MainActor func deletingAScreenDropsTheLinksToItAndUndoBringsThemBack() {
        let (model, button) = linkedModel()
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.store.undoManager = undo
        let detail = model.store.tree.screens[1].id
        model.store.asOneStep { model.store.wire(button, to: .push(screenID: detail)) }
        model.store.deleteScreen(detail)
        #expect(model.store.node(button)?.interaction == nil)
        undo.undo()
        #expect(model.store.node(button)?.interaction == .push(screenID: detail))
    }

    @Test @MainActor func aLinkInsideAComponentIsEditedInTheComponent() throws {
        let (model, button) = linkedModel()
        let detail = model.store.tree.screens[1].id
        var group = LayerNode(kind: .group)
        group.frame = CGRect(x: 0, y: 300, width: 200, height: 100)
        var inner = LayerNode(kind: .button)
        inner.frame = CGRect(x: 10, y: 10, width: 90, height: 44)
        inner.interaction = .push(screenID: detail)
        group.children = [inner]
        let component = UserComponent(name: "Bar", root: group)
        var first = LayerNode(kind: .group), second = LayerNode(kind: .group)
        for (index, frame) in [CGRect(x: 0, y: 300, width: 200, height: 100), CGRect(x: 0, y: 500, width: 200, height: 100)].enumerated() {
            var instance = LayerNode(kind: .group)
            instance.instance = ComponentInstance(componentID: component.id)
            instance.frame = frame
            if index == 0 { first = instance } else { second = instance }
        }
        model.store.apply {
            $0.components = [component]
            $0.screens[0].root.children += [first, second]
        }
        let links = FlowGeometry.links(in: model.store.tree)
        #expect(links.count == 2)
        #expect(Set(links.map(\.id)).count == 2)
        model.selectFlowLink(links[0])
        model.updateFlowInteraction(.presentSheet(screenID: detail))
        #expect(FlowGeometry.links(in: model.store.tree).allSatisfy { $0.interaction == .presentSheet(screenID: detail) })
        #expect(model.store.node(button)?.interaction == nil)
    }

    @Test @MainActor func previewNeverChangesTheDocument() {
        let (model, button) = linkedModel()
        model.store.asOneStep { model.store.wire(button, to: .push(screenID: model.store.tree.screens[1].id)) }
        let before = model.store.tree
        model.startPreview()
        #expect(model.isPreviewing)
        #expect(model.previewStart == before.screens[0].id)
        if let node = model.store.node(button) {
            let session = PreviewPlay.tapping(PreviewPlay.Target(node: node), in: PreviewPlay.start(on: before.screens[0].id), screens: before.screens)
            #expect(session.shown == before.screens[1].id)
        }
        model.stopPreview()
        #expect(!model.isPreviewing)
        #expect(model.store.tree == before)
    }

    @Test @MainActor func pickingUpThePencilLeavesFlow() {
        let (model, _) = linkedModel()
        model.setCanvasMode(.flow)
        #expect(model.tool == .select)
        model.tool = .draw
        #expect(model.canvasMode == .design)
    }

    @Test func exportedLinksAreTheControlsThemselves() {
        var content = TreeContent()
        var home = screens[0]
        home.root.children = [
            LayerInteraction.push(screenID: ids[1]), .presentSheet(screenID: ids[2]), .fullScreenCover(screenID: ids[3]),
            .switchTab(screenID: ids[1]), .push(screenID: UUID()),
        ].enumerated().map { index, interaction in
            var button = LayerNode(kind: .button)
            button.content.text = "Link \(index)"
            button.frame = CGRect(x: 40, y: 100 + CGFloat(index) * 70, width: 200, height: 50)
            button.interaction = interaction
            return button
        }
        content.screens = [home] + screens.dropFirst()
        for layout in [CodeSettings.Layout.structure, .absolute] {
            let code = SwiftUICodeGenerator.code(for: home, in: SwiftUICodeGenerator.Context(content),
                                                 settings: CodeSettings(layout: layout, includesPreview: false, usesNavigationTitle: false))
            #expect(code.components(separatedBy: "Button {\n").count == 2)
            #expect(code.contains("NavigationLink {"))
            #expect(code.components(separatedBy: "NavigationStack {").count == 2)
            #expect(!code.contains("Screen()"))
        }
    }

    @MainActor private func linkedModel() -> (model: AppModel, button: UUID) {
        var button = LayerNode(kind: .button)
        button.frame = CGRect(x: 20, y: 80, width: 120, height: 44)
        var home = screens[0]
        home.root.children = [button]
        var content = TreeContent()
        content.screens = [home, TreeScreen(name: "Detail", origin: CGPoint(x: 500, y: 0), scale: 1, deviceID: nil)]
        let model = AppModel(document: LayerDocument())
        model.store.apply { $0.screens = content.screens }
        return (model, button.id)
    }

    private struct Seeded: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = (state ^ (state >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }
}
