import CoreGraphics
import Foundation
@testable import Layer
import Testing

@Suite struct FlowEngineTests {
    @Test func legacyInteractionsDecodeWithoutTransitions() throws {
        let id = UUID()
        let push = try decode(#"{"kind":"push","screenID":"\#(id.uuidString)"}"#)
        #expect(push == .push(screenID: id, transition: .default))
        let sheet = try decode(#"{"kind":"sheet","screenID":"\#(id.uuidString)"}"#)
        #expect(sheet == .presentSheet(screenID: id, transition: .default))
        let named = try decode(#"{"kind":"presentSheet","screenID":"\#(id.uuidString)"}"#)
        #expect(named == .presentSheet(screenID: id, transition: .default))
        let dismiss = try decode(#"{"kind":"dismiss"}"#)
        #expect(dismiss.isDismiss)
        #expect(dismiss.transition == .default)
    }

    @Test func newInteractionsRoundTripWithClampedTransitions() throws {
        let id = UUID()
        let transition = FlowTransition(animation: .slideUp, duration: 4, easing: .easeOut)
        #expect(transition.duration == 1.20)
        let cover = LayerInteraction.fullScreenCover(screenID: id, transition: transition)
        let tab = LayerInteraction.switchTab(screenID: id, transition: FlowTransition(animation: .dissolve, duration: 0.01, easing: .linear))
        #expect(tab.transition.duration == 0.10)
        #expect(try JSONDecoder().decode(LayerInteraction.self, from: JSONEncoder().encode(cover)) == cover)
        #expect(try JSONDecoder().decode(LayerInteraction.self, from: JSONEncoder().encode(tab)) == tab)
        let decoded = try JSONDecoder().decode(LayerInteraction.self, from: JSONEncoder().encode(LayerInteraction.dismiss(transition: transition)))
        #expect(decoded.transition == transition)
    }

    @Test func startScreenIDDefaultsWhenMissingAndRoundTrips() throws {
        var content = TreeContent()
        let home = TreeScreen(name: "Home", origin: .zero, scale: 1, deviceID: nil)
        let detail = TreeScreen(name: "Detail", origin: CGPoint(x: 500, y: 0), scale: 1, deviceID: nil)
        content.screens = [home, detail]
        let encoded = try TreeManifest.encode(content, fileName: nil)
        let json = try #require(String(data: encoded, encoding: .utf8))
        #expect(!json.contains("startScreenID"))
        let decoded = try TreeManifest.decode(encoded).content
        #expect(decoded.startScreenID == nil)
        #expect(decoded.resolvedStartScreenID == home.id)
        content.startScreenID = detail.id
        let again = try TreeManifest.decode(try TreeManifest.encode(content, fileName: nil)).content
        #expect(again.startScreenID == detail.id)
        #expect(PreviewPlay.startScreen(in: again, selectedScreenID: home.id) == detail.id)
        #expect(PreviewPlay.startScreen(in: decoded, selectedScreenID: detail.id) == detail.id)
        #expect(PreviewPlay.startScreen(in: decoded, selectedScreenID: nil) == home.id)
    }

    @Test func previewSessionPushesCoversTabsAndDismisses() {
        let home = UUID(), detail = UUID(), sheet = UUID(), cover = UUID(), tab = UUID()
        var screens = [
            TreeScreen(name: "Home", origin: .zero, scale: 1, deviceID: nil),
            TreeScreen(name: "Detail", origin: .zero, scale: 1, deviceID: nil),
            TreeScreen(name: "Sheet", origin: .zero, scale: 1, deviceID: nil),
            TreeScreen(name: "Cover", origin: .zero, scale: 1, deviceID: nil),
            TreeScreen(name: "Tab", origin: .zero, scale: 1, deviceID: nil),
        ]
        screens[0].id = home
        screens[1].id = detail
        screens[2].id = sheet
        screens[3].id = cover
        screens[4].id = tab
        var session = PreviewPlay.start(on: home)
        session = PreviewPlay.applying(.push(screenID: detail, transition: FlowTransition(animation: .slideLeft)), to: session, screens: screens)
        #expect(session.shown == detail)
        #expect(session.transition.animation == .slideLeft)
        session = PreviewPlay.applying(.presentSheet(screenID: sheet), to: session, screens: screens)
        #expect(session.shown == sheet)
        #expect(session.underlying == detail)
        session = PreviewPlay.applying(.dismiss(), to: session, screens: screens)
        #expect(session.shown == detail)
        session = PreviewPlay.applying(.fullScreenCover(screenID: cover), to: session, screens: screens)
        #expect(session.shown == cover)
        #expect(session.presentsModal)
        session = PreviewPlay.applying(.dismiss(), to: session, screens: screens)
        #expect(session.shown == detail)
        session = PreviewPlay.applying(.switchTab(screenID: tab), to: session, screens: screens)
        #expect(session.shown == tab)
        #expect(session.stack == [tab])
        session = PreviewPlay.applying(.push(screenID: UUID()), to: session, screens: screens)
        #expect(session.shown == tab)
    }

    @Test func hitTestingSkipsDisabledAndFindsNestedAndComponentButtons() {
        var nested = LayerNode(kind: .button)
        nested.content.text = "Go"
        nested.frame = CGRect(x: 10, y: 12, width: 80, height: 32)
        nested.interaction = .push(screenID: UUID())
        var group = LayerNode(kind: .group)
        group.frame = CGRect(x: 40, y: 50, width: 200, height: 120)
        group.children = [nested]
        var disabled = LayerNode(kind: .button)
        disabled.frame = CGRect(x: 40, y: 200, width: 80, height: 32)
        disabled.interaction = .dismiss()
        disabled.controlState = .disabled
        var inner = LayerNode(kind: .button)
        inner.frame = CGRect(x: 8, y: 8, width: 70, height: 28)
        inner.interaction = .presentSheet(screenID: UUID())
        var definition = LayerNode(kind: .group)
        definition.frame = CGRect(x: 0, y: 0, width: 120, height: 60)
        definition.children = [inner]
        let component = UserComponent(name: "Chip", root: definition)
        var instance = LayerNode(kind: .group)
        instance.instance = ComponentInstance(componentID: component.id)
        instance.frame = CGRect(x: 16, y: 260, width: 120, height: 60)
        var root = LayerNode(kind: .group)
        root.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        root.children = [group, disabled, instance]

        let nestedHit = PreviewPlay.hit(CGPoint(x: 60, y: 70), in: root, components: [component])
        #expect(nestedHit?.node.id == nested.id)
        #expect(PreviewPlay.hit(CGPoint(x: 50, y: 210), in: root, components: [component]) == nil)
        let componentHit = PreviewPlay.hit(CGPoint(x: 30, y: 276), in: root, components: [component])
        #expect(componentHit?.node.id == inner.id)
        #expect(componentHit?.instanceID == instance.id)
        #expect(PreviewPlay.hit(CGPoint(x: 5, y: 5), in: root, components: [component]) == nil)
    }

    @Test func liveToggleDoesNotNeedADocumentWrite() {
        var toggle = LayerNode(kind: .toggle)
        toggle.frame = CGRect(x: 20, y: 20, width: 60, height: 32)
        toggle.content.isOn = true
        var screen = TreeScreen(name: "Home", origin: .zero, scale: 1, deviceID: nil)
        screen.root.children = [toggle]
        var session = PreviewPlay.start(on: screen.id)
        let target = PreviewPlay.Target(node: toggle, instanceID: nil, frame: toggle.frame)
        session = PreviewPlay.toggling(target, in: session, documentOn: true)
        #expect(session.live[PreviewPlay.LiveSlot(nodeID: toggle.id, instanceID: nil)] == false)
        let shown = PreviewPlay.applyingLive(session, to: screen, components: [])
        #expect(shown.root.children[0].content.isOn == false)
        #expect(toggle.content.isOn == true)
    }

    @Test func bezierConnectorAndArrowStayOnTheWire() {
        let source = CGRect(x: 10, y: 20, width: 80, height: 40)
        let target = CGRect(x: 300, y: 80, width: 200, height: 400)
        let connector = FlowGeometry.connector(from: source, to: target)
        #expect(connector.start == CGPoint(x: source.maxX, y: source.midY))
        #expect(connector.end == CGPoint(x: target.minX, y: target.midY))
        #expect(FlowGeometry.point(on: connector, t: 0) == connector.start)
        #expect(FlowGeometry.point(on: connector, t: 1) == connector.end)
        #expect(FlowGeometry.distance(from: connector.start, to: connector) < 0.5)
        let arrow = FlowGeometry.arrow(at: connector.end, from: connector.control2)
        #expect(arrow.count == 3)
        #expect(arrow[0] == connector.end)
        let handle = FlowGeometry.handle(on: source)
        #expect(abs(handle.midX - source.maxX) < 0.1)
        #expect(abs(handle.midY - source.midY) < 0.1)
    }

    @Test func swipeGesturesMatchTheThresholds() {
        #expect(PreviewPlay.swipeBack(from: CGPoint(x: 10, y: 40), translation: CGSize(width: 90, height: 8)))
        #expect(!PreviewPlay.swipeBack(from: CGPoint(x: 80, y: 40), translation: CGSize(width: 90, height: 8)))
        #expect(PreviewPlay.swipeDown(translation: CGSize(width: 4, height: 100)))
        #expect(!PreviewPlay.swipeDown(translation: CGSize(width: 40, height: 20)))
    }

    @Test func generatedSwiftUIWritesCoverAndTabDestinations() {
        var home = TreeScreen(name: "Home", origin: .zero, scale: 1, deviceID: nil)
        home.root.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 16, alignment: .fill))
        let cover = TreeScreen(name: "Cover", origin: CGPoint(x: 500, y: 0), scale: 1, deviceID: nil)
        let tab = TreeScreen(name: "Tab", origin: CGPoint(x: 1000, y: 0), scale: 1, deviceID: nil)
        var open = LayerNode(kind: .button)
        open.content.text = "Cover"
        open.interaction = .fullScreenCover(screenID: cover.id)
        var jump = LayerNode(kind: .button)
        jump.content.text = "Tab"
        jump.interaction = .switchTab(screenID: tab.id)
        home.root.children = [open, jump]
        var content = TreeContent()
        content.screens = [home, cover, tab]
        let code = SwiftUICodeGenerator.code(for: home, in: SwiftUICodeGenerator.Context(content), settings: CodeSettings())
        #expect(code.contains(".fullScreenCover(isPresented:"))
        #expect(code.contains(".navigationDestination(isPresented:"))
        #expect(code.contains("NavigationStack"))
    }

    @Test @MainActor func wiringALinkIsOneUndoableStoreMutation() throws {
        var home = TreeScreen(name: "Home", origin: .zero, scale: 1, deviceID: nil)
        var button = LayerNode(kind: .button)
        button.frame = CGRect(x: 20, y: 80, width: 120, height: 44)
        home.root.children = [button]
        let detail = TreeScreen(name: "Detail", origin: CGPoint(x: 500, y: 0), scale: 1, deviceID: nil)
        var content = TreeContent()
        content.screens = [home, detail]
        let store = DesignStore(content: content)
        store.undoManager = UndoManager()
        store.asOneStep { store.wire(button.id, to: .push(screenID: detail.id)) }
        #expect(store.node(button.id)?.interaction?.screenID == detail.id)
        store.setStartScreen(detail.id)
        #expect(store.tree.startScreenID == detail.id)
        store.undoManager?.undo()
        #expect(store.tree.startScreenID == nil)
        store.undoManager?.undo()
        #expect(store.node(button.id)?.interaction == nil)
    }

    private func decode(_ json: String) throws -> LayerInteraction {
        try JSONDecoder().decode(LayerInteraction.self, from: Data(json.utf8))
    }
}
