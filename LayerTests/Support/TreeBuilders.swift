import CoreGraphics
import Foundation
@testable import Layer
import Testing

extension LayerNode {
    static func leaf(_ kind: ElementKind, frame: CGRect, text: String = "", tint: RGBColor? = nil, symbol: String? = nil,
                     shape: ShapeKind? = nil, imageID: UUID? = nil, fontSize: CGFloat? = nil, fontWeight: FontWeightChoice? = nil,
                     textColor: RGBColor? = nil, cornerRadius: CGFloat? = nil, opacity: Double? = nil,
                     textAlignment: TextAlignmentChoice? = nil, borderColor: RGBColor? = nil, borderWidth: CGFloat? = nil,
                     hasShadow: Bool = false, rotation: Double? = nil, name: String? = nil, isLocked: Bool = false,
                     isHidden: Bool = false, isOn: Bool = true, value: Double? = nil, buttonLook: ButtonLook? = nil,
                     id: UUID = UUID()) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.id = id
        node.frame = frame
        node.rotation = rotation
        node.name = name
        node.isLocked = isLocked
        node.isHidden = isHidden

        node.content.text = text
        node.content.symbol = symbol
        node.content.shape = shape
        node.content.imageID = imageID
        node.content.isOn = isOn
        node.content.value = value
        node.content.buttonLook = buttonLook

        node.style.tint = tint
        node.style.fontSize = fontSize
        node.style.fontWeight = fontWeight
        node.style.textColor = textColor
        node.style.textAlignment = textAlignment
        node.style.cornerRadius = cornerRadius
        node.style.opacity = opacity
        node.style.borderColor = borderColor
        node.style.borderWidth = borderWidth
        node.style.hasShadow = hasShadow
        return node
    }

    static func container(_ kind: ElementKind = .group, layout: LayerNode.Layout? = nil, frame: CGRect = .zero,
                          width: LayerNode.Sizing = .init(.fit), height: LayerNode.Sizing = .init(.fit), padding: CGFloat = 0,
                          rotation: Double? = nil, children: [LayerNode], id: UUID = UUID()) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.id = id
        node.layout = layout
        node.frame = frame
        node.width = width
        node.height = height
        node.padding = LayerNode.Padding(all: padding)
        node.rotation = rotation
        node.children = children
        return node
    }
}

@MainActor
extension DesignStore {
    @discardableResult
    func addFreeScreen(_ nodes: [LayerNode], name: String = "Screen 1", device: DeviceFrame = .iPhone,
                       origin: CGPoint = .zero, scale: CGFloat = 1) -> TreeScreen.ID {
        addBuiltScreen(nodes, layout: nil, name: name, device: device, origin: origin, scale: scale)
    }

    @discardableResult
    func addColumnScreen(_ nodes: [LayerNode], name: String = "Screen 1", spacing: CGFloat = 24, device: DeviceFrame = .iPhone,
                         origin: CGPoint = .zero, scale: CGFloat = 1) -> TreeScreen.ID {
        addBuiltScreen(nodes, layout: .stack(LayerNode.Stack(axis: .vertical, spacing: spacing)), name: name, device: device,
                       origin: origin, scale: scale)
    }

    @discardableResult
    func addEmptyScreen(_ device: DeviceFrame, at placement: Placement) -> TreeScreen.ID {
        guard let screen = addScreen(device, at: placement) else {
            Issue.record("The store refused an empty \(device.name) screen")
            return UUID()
        }
        return screen.id
    }

    @discardableResult
    func addCanvasNode(_ node: LayerNode, scale: CGFloat = 1) -> UUID {
        var drawn = node
        drawn.scale = scale
        if !add(drawn, to: .canvas) { Issue.record("The store refused a node for the canvas: \(node.kind)") }
        return drawn.id
    }

    func ownFrame(_ id: UUID) -> CGRect? {
        index.ownPose(of: id, in: tree)?.frame
    }

    func screenLeaves(_ screenID: TreeScreen.ID) -> [LayerNode] {
        tree.leaves(on: screenID)
    }

    func sketched(_ kind: ElementKind, from sketch: CGRect, to screenID: TreeScreen.ID) -> (id: UUID, frame: CGRect)? {
        guard self.screenID(under: sketch) == screenID,
              let id = addSketched(kind, from: sketch, confidence: 1, decidedBy: .rules),
              let frame = ownFrame(id) else { return nil }
        return (id, frame)
    }

    private func addBuiltScreen(_ nodes: [LayerNode], layout: LayerNode.Layout?, name: String, device: DeviceFrame,
                                origin: CGPoint, scale: CGFloat) -> TreeScreen.ID {
        var root = LayerNode(kind: .group)
        root.layout = layout
        root.children = nodes
        let screen = TreeScreen(name: name, origin: origin, scale: scale, deviceID: device == .iPhone ? nil : device.id, root: root)
        if addScreen(screen) == nil { Issue.record("The store refused the screen \"\(name)\"") }
        return screen.id
    }
}

enum TreeFixture {
    struct Login {
        var model: AppModel
        var undo: UndoManager
        var designID: String
        var screen: TreeScreen.ID
        var title, card, about, body, row, label, toggle, note: UUID
    }

    @MainActor
    static func loginWithACardAndARow() -> Login {
        let model = AppModel(document: LayerDocument(file: DesignFile()))
        model.canvasSize = CGSize(width: 1210, height: 834)
        model.viewport = Viewport(offset: .zero, scale: 1)

        let title = LayerNode.leaf(.title, frame: CGRect(x: 20, y: 80, width: 228, height: 40), text: "Welcome")
        let about = LayerNode.leaf(.text, frame: CGRect(x: 16, y: 16, width: 200, height: 24), text: "About me")
        let body = LayerNode.leaf(.body, frame: CGRect(x: 16, y: 48, width: 321, height: 40), text: "Designing better experiences.")
        let card = LayerNode.container(.card, frame: CGRect(x: 20, y: 140, width: 353, height: 160), width: .init(.fixed),
                                       height: .init(.fixed), padding: 16, children: [about, body])
        let label = LayerNode.leaf(.text, frame: CGRect(x: 0, y: 0, width: 80, height: 24), text: "Wi-Fi")
        let toggle = LayerNode.leaf(.toggle, frame: CGRect(x: 0, y: 0, width: 51, height: 31), isOn: true)
        let row = LayerNode.container(layout: .stack(LayerNode.Stack(axis: .horizontal, spacing: 12, alignment: .center)),
                                      frame: CGRect(x: 20, y: 320, width: 0, height: 0), children: [label, toggle])
        let note = LayerNode.leaf(.stickyNote, frame: CGRect(x: 600, y: 100, width: 150, height: 150), text: "Idea")

        let store = model.store
        let screen = store.addFreeScreen([title, card, row], name: "Login")
        store.addCanvasNode(note, scale: 0.5)
        let undo = UndoManager()
        undo.groupsByEvent = false
        store.undoManager = undo

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = folder.appendingPathComponent("Untitled.layer")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try model.document.current.wrapper().write(to: file, options: .atomic, originalContentsURL: nil)
        } catch {
            Issue.record("The fixture's design couldn't be saved: \(error)")
        }
        model.fileURL = file
        if model.designID == nil { Issue.record("The fixture's design has no id") }

        return Login(model: model, undo: undo, designID: model.designID ?? "", screen: screen, title: title.id, card: card.id,
                     about: about.id, body: body.id, row: row.id, label: label.id, toggle: toggle.id, note: note.id)
    }
}
