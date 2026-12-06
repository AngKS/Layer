@_weakLinked import AppIntents
import CoreGraphics
import Foundation

struct DesignSnapshot: Sendable {
    let id: String
    let name: String
    let content: TreeContent
    let modified: Date?
    var isRead = true
    var index: TreeIndex?

    var entity: DesignEntity {
        DesignEntity(id: id, content: content, fallbackName: name, modified: modified)
    }

    var screens: [ScreenEntity] {
        content.screens.map { ScreenEntity(design: id, designName: name, screen: $0, settings: content.settings) }
    }

    var elements: [ElementEntity] {
        let index = index ?? TreeIndex(content)
        func entity(_ leaf: LayerNode, on host: TreeIndex.Host, called hostName: String) -> ElementEntity {
            let entry = index[leaf.id]
            return ElementEntity(design: id, host: host, hostName: hostName, node: leaf,
                                 isLocked: entry?.isLockedWithAncestors ?? leaf.isLocked,
                                 isHidden: entry?.isHiddenWithAncestors ?? leaf.isHidden)
        }
        return content.screens.flatMap { screen in
            screen.root.leaves.map { entity($0, on: .screen(screen.id), called: screen.name) }
        } + content.canvasLeaves.map { entity($0, on: .canvas, called: "Canvas") }
    }
}

@MainActor
enum DesignActions {
    static func snapshot(of model: AppModel) -> DesignSnapshot? {
        guard let id = model.designID else { return nil }
        let name = model.store.title ?? model.fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
        return DesignSnapshot(id: id, name: name, content: model.store.tree, modified: .now, index: model.store.index)
    }

    static func snapshot(design id: String) async -> DesignSnapshot? {
        if let model = OpenDesigns.shared.model(forDesign: id), let open = snapshot(of: model) {
            return DesignSnapshot(id: id, name: open.name, content: open.content, modified: open.modified, index: open.index)
        }
        guard let summary = await DesignLibrary.summary(for: OpenDesigns.shared.currentID(for: id)) else { return nil }
        return DesignSnapshot(id: id, name: summary.title, content: summary.content, modified: summary.modified)
    }

    static func allSnapshots() async -> [DesignSnapshot] {
        snapshots(with: await DesignLibrary.all())
    }

    static func snapshots(with saved: [DesignSummary]) -> [DesignSnapshot] {
        let open = OpenDesigns.shared.all.compactMap(snapshot(of:))
        let openIDs = Set(open.map(\.id))
        let rest = saved
            .filter { !openIDs.contains($0.id) }
            .map { DesignSnapshot(id: $0.id, name: $0.title, content: $0.content, modified: $0.modified, isRead: $0.isRead) }
        return open.reversed() + rest
    }

    static func model(for designID: String?) async throws -> AppModel {
        if let designID { return try await OpenDesigns.shared.open(design: designID) }
        guard let model = OpenDesigns.shared.current else { throw LayerIntentError.noOpenDesign }
        return model
    }

    static func model(for design: DesignEntity?) async throws -> AppModel {
        try await model(for: design?.id)
    }

    static func screen(_ entity: ScreenEntity) async throws -> (model: AppModel, screen: TreeScreen) {
        guard let id = entity.screenID else { throw LayerIntentError.screenNotFound }
        let model = try await model(for: entity.designID)
        guard let screen = model.store.treeScreen(id) else { throw LayerIntentError.screenNotFound }
        return (model, screen)
    }

    static func requireUnlocked(_ ref: NodeRef, in model: AppModel) throws {
        guard !model.store.isLocked(.element(ref)) else { throw LayerIntentError.locked }
    }

    static func node(_ entity: ElementEntity) async throws -> (model: AppModel, ref: NodeRef, node: LayerNode) {
        guard let ref = entity.ref else { throw LayerIntentError.elementNotFound }
        let model = try await model(for: entity.designID)
        guard let placed = model.store.placed(ref) else { throw LayerIntentError.elementNotFound }
        return (model, ref, placed.node)
    }

    static func nodeOrSelected(_ entity: ElementEntity?) async throws -> (model: AppModel, ref: NodeRef, node: LayerNode) {
        if let entity { return try await node(entity) }
        let model = try await model(for: nil as String?)
        let selected = try selected(in: model)
        return (model, selected.ref, selected.node)
    }

    static func selected(in model: AppModel) throws -> PlacedNode {
        guard let selected = selectedLeaf(in: model) else { throw LayerIntentError.elementNotFound }
        return selected
    }

    static func selectedLeaf(in model: AppModel) -> PlacedNode? {
        guard let selected = model.selectedNode, !selected.node.isContainer else { return nil }
        return selected
    }

    static func screenOrCurrent(_ entity: ScreenEntity?) async throws -> (model: AppModel, screen: TreeScreen) {
        if let entity { return try await screen(entity) }
        let model = try await model(for: nil as String?)
        if let id = model.selectedScreenID, let screen = model.store.treeScreen(id) { return (model, screen) }
        if let selected = model.selectedNode, case .screen(let id) = selected.ref.host, let screen = model.store.treeScreen(id) {
            return (model, screen)
        }
        guard let screen = model.store.tree.screens.last else { throw LayerIntentError.screenNotFound }
        return (model, screen)
    }

    static func suggested(_ elements: [ElementEntity], in model: AppModel) -> [ElementEntity] {
        guard let selected = selectedLeaf(in: model),
              let index = elements.firstIndex(where: { $0.ref?.node == selected.node.id }) else {
            return elements
        }
        var elements = elements
        elements.insert(elements.remove(at: index), at: 0)
        return elements
    }

    static func entity(for ref: NodeRef, in model: AppModel) -> ElementEntity? {
        guard let id = model.designID, let placed = model.store.placed(ref), !placed.node.isContainer,
              let host = model.store.index[ref.node]?.host else { return nil }
        let hostName = switch host {
        case .screen(let screenID): model.store.treeScreen(screenID)?.name ?? "Screen"
        case .canvas: "Canvas"
        }
        return ElementEntity(design: id, host: host, hostName: hostName, node: placed.node,
                             isLocked: placed.isLocked, isHidden: placed.isHidden)
    }

    static func entity(for screenID: TreeScreen.ID, in model: AppModel) -> ScreenEntity? {
        guard let snapshot = snapshot(of: model), let screen = snapshot.content.screens.first(where: { $0.id == screenID }) else {
            return nil
        }
        return ScreenEntity(design: snapshot.id, designName: snapshot.name, screen: screen, settings: snapshot.content.settings)
    }

    static func edit<T>(_ model: AppModel, undoManager: UndoManager?, actionName: String, _ body: () throws -> T) rethrows -> T {
        let before = model.store.content
        let edit = model.store.beginEdit(by: .app)
        model.store.name(edit, actionName)
        defer {
            model.store.endEdit(edit)
            let after = model.store.content
            if before != after, let undoManager, undoManager !== model.store.undoManager {
                let action = TakenAction(name: actionName, before: before, after: after, model: model, undoManager: undoManager)
                model.takenActions.append(action)
                undoManager.beginUndoGrouping()
                undoManager.registerUndo(withTarget: action) { [action] _ in
                    MainActor.assumeIsolated { action.takeBack() }
                }
                undoManager.setActionName(actionName)
                undoManager.endUndoGrouping()
            }
        }
        return try model.store.act(for: edit, body)
    }

    static func reveal(_ target: CanvasSelection, in model: AppModel, selecting: Bool = true) {
        model.tool = .select
        if selecting { model.selection = target }
        let area: CGRect? = switch target {
        case .element, .several:
            model.store.canvasFrame(of: target)
        case .screen(let id):
            model.store.treeScreen(id).map { screen in
                let device = model.store.tree.device(of: screen)
                return screen.canvasFrame(on: device).union(screen.labelFrame(on: device))
            }
        }
        if let area { model.ink?.glide(toShow: area) }
    }

    static func placementForNewScreen(_ device: DeviceFrame, in model: AppModel, near point: CGPoint? = nil) -> Placement {
        let tree = model.store.tree
        let screens = tree.screens
        let scale = screens.last?.scale ?? 0.6
        func frame(of screen: TreeScreen) -> CGRect { screen.canvasFrame(on: tree.device(of: screen)) }
        if let point {
            let nameHeight = 34 * scale
            let top = point.y.rounded()
            var taken = CGRect(
                x: point.x.rounded(), y: top - nameHeight,
                width: device.size.width * scale, height: device.size.height * scale + nameHeight
            )
            let covered = screens.map { frame(of: $0).union($0.labelFrame(on: tree.device(of: $0))) }
            while let blocking = covered.first(where: { $0.intersects(taken) }) {
                taken.origin.x = (blocking.maxX + 60).rounded()
            }
            return Placement(origin: CGPoint(x: taken.minX, y: top), scale: scale)
        }
        if let rightmost = screens.max(by: { frame(of: $0).maxX < frame(of: $1).maxX }) {
            return Placement(origin: CGPoint(x: (frame(of: rightmost).maxX + 60).rounded(), y: rightmost.origin.y), scale: scale)
        }
        let middle = CGPoint(x: Viewport.canvasSize.width / 2, y: Viewport.canvasSize.height / 2)
        let size = CGSize(width: device.size.width * scale, height: device.size.height * scale)
        return Placement(origin: CGPoint(x: (middle.x - size.width / 2).rounded(), y: (middle.y - size.height / 2).rounded()), scale: scale)
    }

    static func device(_ choice: DeviceChoice?, custom: String?, in model: AppModel) throws -> DeviceFrame? {
        let name = custom?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else { return choice?.frame }
        guard let device = model.store.tree.settings.customDevice(named: name), device.problems.isEmpty else {
            throw LayerIntentError.deviceNotFound(name)
        }
        return device
    }
}

@MainActor
final class TakenAction {
    let name: String
    private let before: TreeContent
    private let after: TreeContent
    private weak var model: AppModel?
    private weak var undoManager: UndoManager?

    init(name: String, before: TreeContent, after: TreeContent, model: AppModel, undoManager: UndoManager) {
        self.name = name
        self.before = before
        self.after = after
        self.model = model
        self.undoManager = undoManager
    }

    func canTakeBack(from content: TreeContent) -> Bool {
        if content == after { return true }
        var taken = content
        taken.takeBack(after, to: before)
        return taken != content
    }

    func withdraw() {
        undoManager?.removeAllActions(withTarget: self)
    }

    func takeBack() {
        guard let model else { return }
        model.takenActions.removeAll { $0 === self }
        guard !model.isClosed else { return }
        let store = model.store
        if store.content == after {
            store.asOwnStep { store.restore(before) }
        } else if canTakeBack(from: store.content) {
            store.asOwnStep { store.apply { $0.takeBack(after, to: before) } }
        } else {
            model.undoNotice = "Siri couldn't undo “\(name)”: everything it changed has been changed since. Use Undo in Layer to go back step by step."
        }
    }
}

struct DesignQuery: EntityStringQuery, EnumerableEntityQuery {
    static let findIntentDescription: IntentDescription? = IntentDescription(
        "Finds Layer designs by name or by the names of their screens.",
        categoryName: "Designs"
    )

    func entities(for identifiers: [DesignEntity.ID]) async throws -> [DesignEntity] {
        var found: [DesignEntity] = []
        for id in identifiers {
            if let snapshot = await DesignActions.snapshot(design: id) { found.append(snapshot.entity) }
        }
        return found
    }

    func suggestedEntities() async throws -> [DesignEntity] {
        Array(await DesignActions.allSnapshots().prefix(20).map(\.entity))
    }

    func allEntities() async throws -> [DesignEntity] {
        await DesignActions.allSnapshots().map(\.entity)
    }

    func entities(matching string: String) async throws -> [DesignEntity] {
        let words = string.lowercased()
        return await DesignActions.allSnapshots().map(\.entity).filter { design in
            design.name.lowercased().contains(words) || design.screenNames.contains { $0.lowercased().contains(words) }
        }
    }
}

struct ScreenQuery: EntityStringQuery {
    func entities(for identifiers: [ScreenEntity.ID]) async throws -> [ScreenEntity] {
        var found: [ScreenEntity] = []
        var snapshots: [String: DesignSnapshot] = [:]
        for id in identifiers {
            guard let key = EntityKey.parseScreen(id) else { continue }
            if snapshots[key.design] == nil { snapshots[key.design] = await DesignActions.snapshot(design: key.design) }
            if let screen = snapshots[key.design]?.screens.first(where: { $0.id == id }) { found.append(screen) }
        }
        return found
    }

    func suggestedEntities() async throws -> [ScreenEntity] {
        Array(await DesignActions.allSnapshots().prefix(5).flatMap(\.screens).prefix(40))
    }

    func entities(matching string: String) async throws -> [ScreenEntity] {
        let words = string.lowercased()
        return await DesignActions.allSnapshots().flatMap(\.screens).filter {
            $0.name.lowercased().contains(words) || $0.summary.lowercased().contains(words)
        }
    }
}

struct ElementQuery: EntityStringQuery {
    func entities(for identifiers: [ElementEntity.ID]) async throws -> [ElementEntity] {
        var found: [ElementEntity] = []
        var snapshots: [String: DesignSnapshot] = [:]
        var elements: [String: [ElementEntity.ID: ElementEntity]] = [:]
        for id in identifiers {
            guard let key = EntityKey.parseElement(id) else { continue }
            if snapshots[key.design] == nil { snapshots[key.design] = await DesignActions.snapshot(design: key.design) }
            guard let snapshot = snapshots[key.design] else { continue }
            if elements[key.design] == nil {
                elements[key.design] = Dictionary(snapshot.elements.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            }
            if let element = elements[key.design]?[id] { found.append(element) }
        }
        return found
    }

    func suggestedEntities() async throws -> [ElementEntity] {
        await MainActor.run {
            guard let model = OpenDesigns.shared.current, let snapshot = DesignActions.snapshot(of: model) else { return [] }
            return DesignActions.suggested(snapshot.elements, in: model)
        }
    }

    func entities(matching string: String) async throws -> [ElementEntity] {
        let words = string.lowercased()
        return await MainActor.run {
            OpenDesigns.shared.all.reversed().compactMap(DesignActions.snapshot(of:)).flatMap(\.elements).filter {
                $0.text.lowercased().contains(words) || $0.name.lowercased().contains(words) || $0.kind.name.lowercased() == words
            }
        }
    }
}

enum DesignDescriber {
    static func summary(of screen: TreeScreen, in content: TreeContent) -> String {
        summary(of: screen, on: content.device(of: screen))
    }

    static func summary(of screen: TreeScreen, on device: DeviceFrame) -> String {
        var alone = TreeContent()
        alone.screens = [screen]
        let index = TreeIndex(alone)
        let visible = screen.root.leaves
            .compactMap { leaf -> (leaf: LayerNode, top: CGFloat)? in
                guard let entry = index[leaf.id], !entry.isHiddenWithAncestors else { return nil }
                return (leaf, entry.hostShape.rect.minY)
            }
            .sorted { $0.top < $1.top }
        guard !visible.isEmpty else { return "An empty \(device.name) screen." }
        return visible.map { describe($0.leaf) }.joined(separator: ", ")
    }

    static func describe(_ node: LayerNode) -> String {
        describe(kind: node.kind, text: node.writtenWords, symbol: node.content.symbol)
    }

    private static func describe(kind: ElementKind, text: String, symbol: String?) -> String {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = kind.layerName.lowercased()
        if kind == .symbol, let symbol { return "\(symbol) symbol" }
        return words.isEmpty ? name : "\(name) “\(words)”"
    }

    static func describe(_ snapshot: DesignSnapshot) -> String {
        let content = snapshot.content
        let screens = content.screens
        var lines = ["\(snapshot.name) has \(screens.count == 1 ? "1 screen" : "\(screens.count) screens")."]
        for screen in screens {
            let device = content.device(of: screen)
            lines.append("\(screen.name) (\(device.name)): \(summary(of: screen, on: device))")
        }
        let loose = content.canvasLeaves.count
        if loose > 0 { lines.append("Plus \(loose == 1 ? "1 element" : "\(loose) elements") on the open canvas.") }
        return lines.joined(separator: "\n")
    }
}
