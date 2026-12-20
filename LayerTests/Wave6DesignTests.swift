import CoreGraphics
import Foundation
@testable import Layer
import Testing

@Suite struct Wave6DesignTests {
    @Test func overridesReplaceOnlyTheNamedFields() {
        var title = LayerNode(kind: .title)
        title.content.text = "Card"
        var toggle = LayerNode(kind: .toggle)
        toggle.content.isOn = true
        var root = LayerNode(kind: .group)
        root.children = [title, toggle]
        let resolved = ComponentResolver.applying(
            [ComponentOverride(nodeID: title.id, text: "Hello"), ComponentOverride(nodeID: toggle.id, isOn: false)],
            to: root
        )
        #expect(resolved.children[0].content.text == "Hello")
        #expect(resolved.children[1].content.isOn == false)
        #expect(root.children[0].content.text == "Card")
    }

    @Test func editingADefinitionUpdatesInstancesAndKeepsOverrides() {
        var title = LayerNode(kind: .title)
        title.content.text = "Card"
        var root = LayerNode(kind: .group)
        root.children = [title]
        var component = UserComponent(name: "Info Card", root: root)
        var instance = LayerNode(kind: .group)
        instance.instance = ComponentInstance(componentID: component.id, overrides: [ComponentOverride(nodeID: title.id, text: "Hello")])
        var content = TreeContent()
        content.components = [component]
        #expect(ComponentResolver.resolved(instance, in: content.components).children[0].content.text == "Hello")
        content.components[0].root.children[0].content.text = "Updated"
        let drawn = ComponentResolver.resolved(instance, in: content.components)
        #expect(drawn.children[0].content.text == "Hello")
        instance.instance?.overrides = []
        #expect(ComponentResolver.resolved(instance, in: content.components).children[0].content.text == "Updated")
    }

    @Test func typedInteractionsRoundTripAndLegacyJSONStillOpens() throws {
        var node = LayerNode(kind: .button)
        node.interaction = .push(screenID: UUID())
        let encoded = try JSONEncoder().encode(node)
        #expect(try JSONDecoder().decode(LayerNode.self, from: encoded).interaction == node.interaction)
        node.interaction = .presentSheet(screenID: UUID())
        #expect(try JSONDecoder().decode(LayerNode.self, from: JSONEncoder().encode(node)).interaction == node.interaction)
        node.interaction = .dismiss()
        #expect(try JSONDecoder().decode(LayerNode.self, from: JSONEncoder().encode(node)).interaction?.isDismiss == true)

        let legacy = """
        {"id":"\(UUID().uuidString)","kind":"button","interaction":{"tap":"next"}}
        """
        let opened = try JSONDecoder().decode(LayerNode.self, from: Data(legacy.utf8))
        #expect(opened.interaction == nil)
        #expect(opened.kind == .button)
    }

    @Test func existingV4FilesDefaultComponentsAndControlState() throws {
        var content = TreeContent()
        var screen = TreeScreen(name: "Home", origin: .zero, scale: 1, deviceID: nil)
        screen.root.children = [LayerNode(kind: .button)]
        content.screens = [screen]
        let data = try TreeManifest.encode(content, fileName: nil)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(!json.contains("\"components\""))
        #expect(!json.contains("controlState"))
        let decoded = try TreeManifest.decode(data).content
        #expect(decoded.components.isEmpty)
        #expect(decoded.screens[0].root.children[0].controlState == .normal)
        #expect(decoded.screens[0].root.children[0].instance == nil)
    }

    @Test func previewPlayPushesSheetsAndDismisses() {
        let home = UUID(), detail = UUID(), sheet = UUID()
        let screens = [
            TreeScreen(name: "Home", origin: .zero, scale: 1, deviceID: nil),
            TreeScreen(name: "Detail", origin: .zero, scale: 1, deviceID: nil),
            TreeScreen(name: "Sheet", origin: .zero, scale: 1, deviceID: nil),
        ]
        var named = screens
        named[0].id = home
        named[1].id = detail
        named[2].id = sheet
        var session = PreviewPlay.start(on: home)
        session = PreviewPlay.applying(.push(screenID: detail), to: session, screens: named)
        #expect(session.shown == detail)
        session = PreviewPlay.applying(.presentSheet(screenID: sheet), to: session, screens: named)
        #expect(session.shown == sheet)
        session = PreviewPlay.applying(.dismiss(), to: session, screens: named)
        #expect(session.shown == detail)
        session = PreviewPlay.applying(.dismiss(), to: session, screens: named)
        #expect(session.shown == home)
    }

    @Test func controlStatesChangeOpacityAndGeneratedModifiers() {
        var disabled = LayerNode(kind: .button)
        disabled.controlState = .disabled
        #expect(disabled.resolvedOpacity == 0.4)
        #expect(SwiftUICodeGenerator.controlStateModifiers(disabled) == ["    .disabled(true)"])
        var selected = LayerNode(kind: .button)
        selected.controlState = .selected
        #expect(selected.showsSelectedChrome)
        #expect(SwiftUICodeGenerator.controlStateModifiers(selected).contains { $0.contains("Color.accentColor") })
        var error = LayerNode(kind: .textField)
        error.controlState = .error
        #expect(error.showsErrorChrome)
        #expect(SwiftUICodeGenerator.controlStateModifiers(error).contains { $0.contains("Color.red") })
    }

    @Test func generatedSwiftUIExtractsComponentStructsAndNavigation() {
        var title = LayerNode(kind: .title)
        title.content.text = "Card"
        var root = LayerNode(kind: .group)
        root.layout = .stack(LayerNode.Stack(axis: .vertical))
        root.children = [title]
        let component = UserComponent(name: "Info Card", root: root)
        var home = TreeScreen(name: "Home", origin: .zero, scale: 1, deviceID: nil)
        home.root.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 16, alignment: .fill))
        var detail = TreeScreen(name: "Detail", origin: CGPoint(x: 500, y: 0), scale: 1, deviceID: nil)
        var open = LayerNode(kind: .button)
        open.content.text = "Open"
        open.interaction = .push(screenID: detail.id)
        var instance = LayerNode(kind: .group)
        instance.instance = ComponentInstance(componentID: component.id, overrides: [ComponentOverride(nodeID: title.id, text: "Hello")])
        home.root.children = [open, instance]
        var content = TreeContent()
        content.screens = [home, detail]
        content.components = [component]
        let files = SwiftUICodeGenerator.files(for: content, settings: CodeSettings())
        #expect(files.contains { $0.name == "UserComponents.swift" && $0.source.contains("struct InfoCard: View") })
        let homeCode = SwiftUICodeGenerator.code(for: home, in: SwiftUICodeGenerator.Context(content), settings: CodeSettings())
        #expect(homeCode.contains("struct InfoCard: View"))
        #expect(homeCode.contains("InfoCard("))
        #expect(homeCode.contains("NavigationLink"))
        #expect(homeCode.contains("NavigationStack"))
        var sheet = home
        sheet.root.children[0].interaction = .presentSheet(screenID: detail.id)
        content.screens[0] = sheet
        let sheetCode = SwiftUICodeGenerator.code(for: sheet, in: SwiftUICodeGenerator.Context(content), settings: CodeSettings())
        #expect(sheetCode.contains(".sheet(isPresented:"))
        var dismiss = detail
        var close = LayerNode(kind: .button)
        close.content.text = "Close"
        close.interaction = .dismiss()
        dismiss.root.children = [close]
        let dismissCode = SwiftUICodeGenerator.code(for: dismiss, in: SwiftUICodeGenerator.Context(content), settings: CodeSettings())
        #expect(dismissCode.contains("@Environment(\\.dismiss)"))
        #expect(dismissCode.contains("dismiss()"))
    }

    @Test @MainActor func storePropagatesDefinitionEditsAndKeepsOverrides() throws {
        var title = LayerNode.standard(.title)
        title.content.text = "Card"
        var root = LayerNode(kind: .group)
        root.layout = .stack(LayerNode.Stack(axis: .vertical))
        root.frame = CGRect(x: 20, y: 80, width: 200, height: 80)
        root.children = [title]
        var screen = TreeScreen(name: "Home", origin: .zero, scale: 1, deviceID: nil)
        screen.root.children = [root]
        var content = TreeContent()
        content.screens = [screen]
        let store = DesignStore(content: content)
        let component = store.makeComponent(from: root, named: "Info Card")
        let instanceID = store.tree.screens[0].root.children.first { $0.instance?.componentID == component.id }?.id ?? root.id
        store.update(instanceID) { node in
            node.instance = ComponentInstance(componentID: component.id, overrides: [ComponentOverride(nodeID: title.id, text: "Hello")])
        }
        store.updateComponent(component.id) { $0.root.children[0].content.text = "Updated" }
        let placed = try #require(store.node(instanceID))
        #expect(placed.instance?.overrides.first?.text == "Hello")
        #expect(ComponentResolver.resolved(placed, in: store.tree.components).children[0].content.text == "Hello")
        store.update(instanceID) { $0.instance?.overrides = [] }
        let cleared = try #require(store.node(instanceID))
        #expect(ComponentResolver.resolved(cleared, in: store.tree.components).children[0].content.text == "Updated")
    }
}
