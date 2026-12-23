import CoreGraphics
import Foundation
import Observation

@MainActor @Observable
final class DesignStore {
    private(set) var content: TreeContent {
        didSet {
            guard content != oldValue else { return }
            targets = nil
            changeCount += 1
            if !isChanging { onChange?(content) }
        }
    }

    @ObservationIgnored private var isChanging = false
    @ObservationIgnored private var keepsPlacementIntents = false

    @ObservationIgnored private var changeCount = 0

    @ObservationIgnored private var laidOutAhead: [TreeScreen.ID: LayerNode] = [:]

    var contentVersion: Int {
        _ = content
        return changeCount
    }

    @ObservationIgnored var undoManager: UndoManager? {
        didSet { undoManager?.levelsOfUndo = Self.undoLevels }
    }
    static let undoLevels = 50
    @ObservationIgnored var onChange: ((TreeContent) -> Void)?
    @ObservationIgnored private(set) var historyMark = 0

    private struct KeptIndex {
        var index: TreeIndex
        var content: TreeContent
        var version: Int
    }
    @ObservationIgnored private var keptIndex: KeptIndex?

    #if DEBUG
    @ObservationIgnored private(set) var timesIndexed = 0
    #endif

    @ObservationIgnored private let followsTheRules: Bool
    @ObservationIgnored private let ink = SharedInk()

    init(content: TreeContent = TreeContent()) {
        var held = content
        ink.share(&held)
        self.content = held
        followsTheRules = Self.rulesLeaveAsItIs(held)
    }

    private static func rulesLeaveAsItIs(_ content: TreeContent) -> Bool {
        var applied = content
        TreeRules.apply(to: &applied, after: nil)
        return applied == content
    }

    var tree: TreeContent { content }

    var index: TreeIndex {
        let content = content
        if let keptIndex, keptIndex.version == changeCount { return keptIndex.index }
        let index: TreeIndex
        if var kept = keptIndex {
            keptIndex = nil
            index = kept.index.refresh(from: kept.content, to: content) ? kept.index : TreeIndex(content)
        } else {
            index = TreeIndex(content)
        }
        #if DEBUG
        timesIndexed += 1
        #endif
        keptIndex = KeptIndex(index: index, content: content, version: changeCount)
        return index
    }

    #if DEBUG
    var uniqueHistoryInkBlobs: Int { historyInkIdentity().blobs }
    var uniqueHistoryInkBytes: Int { historyInkIdentity().bytes }

    private func historyInkIdentity() -> (blobs: Int, bytes: Int) {
        var seen: Set<UInt> = []
        var bytes = 0
        func take(_ tree: TreeContent) {
            tree.eachInk { ink in
                ink.withUnsafeBytes { buffer in
                    guard let base = buffer.baseAddress else { return }
                    let id = UInt(bitPattern: base)
                    guard seen.insert(id).inserted else { return }
                    bytes += ink.count
                }
            }
        }
        take(content)
        for steps in [undoable, redoable] {
            for weak in steps {
                guard let step = weak.step else { continue }
                for run in step.runs {
                    take(run.before)
                    take(run.after)
                }
            }
        }
        return (seen.count, bytes)
    }
    #endif

    @ObservationIgnored private var targets: (entered: Set<UUID>, found: TreeTargets)?

    func treeTargets(entered: Set<UUID>) -> TreeTargets {
        _ = content
        if let targets, targets.entered == entered { return targets.found }
        #if DEBUG
        CanvasWork.targetPasses += 1
        #endif
        let found = TreeTargets(tree, index: index, entered: entered)
        targets = (entered, found)
        return found
    }

    var title: String? { content.title }
    var canvas: CanvasSettings { content.settings }

    var contentBounds: CGRect? {
        let tree = tree, index = index
        var rects = tree.screens.map { screen in
            let device = tree.device(of: screen)
            return screen.canvasFrame(on: device).union(screen.labelFrame(on: device))
        }
        func cover(_ node: LayerNode) {
            if let shape = index.canvasShape(of: node.id, in: tree) { rects.append(shape.bounds) }
            node.children.forEach(cover)
        }
        tree.canvas.forEach(cover)
        return rects.dropFirst().reduce(rects.first) { $0?.union($1) }
    }

    var looseScale: CGFloat { tree.screens.last?.scale ?? 0.66 }

    @discardableResult
    func addScreen(from sketch: CGRect) -> TreeScreen? {
        let device = canvas.sketchDevice
        return addScreen(device, at: ElementLayout.screenPlacement(for: sketch, device: device))
    }

    @discardableResult
    func addScreen(_ device: DeviceFrame, at placement: Placement) -> TreeScreen? {
        guard device.problems.isEmpty else { return nil }
        var screen = TreeScreen(name: "Screen \(tree.screens.count + 1)", origin: placement.origin, scale: placement.scale,
                                deviceID: device == .iPhone ? nil : device.id)
        screen.root.id = screen.id
        return addScreen(screen).flatMap(treeScreen)
    }

    func delete(_ refs: [NodeRef]) {
        delete(nodes: Set(refs.map(\.node)))
    }

    func delete(_ ref: NodeRef) {
        guard placed(ref) != nil else { return }
        delete(nodes: [ref.node])
    }

    func tellTheReadingLogOfDeleted(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        #if DEBUG
        CanvasWork.readingLogTasks += 1
        #endif
        Task { await SketchReadingLog.shared.noteDeleted(ids) }
    }

    @discardableResult
    func duplicate(_ ref: NodeRef) -> NodeRef? {
        guard placed(ref) != nil, let copy = duplicate(node: ref.node) else { return nil }
        return NodeRef(host: ref.host, node: copy)
    }

    @discardableResult
    func duplicateScreen(_ id: TreeScreen.ID) -> TreeScreen? {
        duplicateTreeScreen(id).flatMap { treeScreen($0) }
    }

    @discardableResult
    func duplicateTreeScreen(_ id: TreeScreen.ID) -> TreeScreen.ID? {
        let tree = tree
        guard let original = tree.screens.first(where: { $0.id == id }) else { return nil }
        let frame = original.canvasFrame(on: tree.device(of: original))
        var copy = original
        copy.id = UUID()
        copy.root = TreeEdit.copyWithNewIDs(original.root)
        copy.root.id = copy.id
        copy.name = Self.copyName(for: original.name, among: tree.screens.map(\.name))
        copy.isLocked = nil
        copy.origin.x = frame.maxX + 60
        return addScreen(keepingItsDevice: copy)
    }

    static func copyName(for name: String, among names: [String]) -> String {
        let base = "\(name) Copy"
        guard names.contains(base) else { return base }
        var number = 2
        while names.contains("\(base) \(number)") { number += 1 }
        return "\(base) \(number)"
    }

    enum Arrangement: CaseIterable, Sendable {
        case front, forward, backward, back

        var name: String {
            switch self {
            case .front: "Bring to Front"
            case .forward: "Bring Forward"
            case .backward: "Send Backward"
            case .back: "Send to Back"
            }
        }

        var symbol: String {
            switch self {
            case .front: "square.3.layers.3d.top.filled"
            case .forward: "square.2.layers.3d.top.filled"
            case .backward: "square.2.layers.3d.bottom.filled"
            case .back: "square.3.layers.3d.bottom.filled"
            }
        }
    }

    func arrange(_ ref: NodeRef, _ arrangement: Arrangement) {
        arrange(.element(ref), arrangement)
    }

    func canArrange(_ ref: NodeRef, _ arrangement: Arrangement) -> Bool {
        canArrange(.element(ref), arrangement)
    }

    func align(_ ref: NodeRef, _ alignment: ElementLayout.Alignment) {
        guard case .screen(let id) = ref.host, let screen = treeScreen(id), let placed = placed(ref) else { return }
        let shape = TurnedRect(rect: placed.frame, degrees: placed.degrees).bounds
        let aligned = ElementLayout.aligned(shape, alignment, in: tree.device(of: screen).size)
        let distance = CGSize(width: aligned.minX - shape.minX, height: aligned.minY - shape.minY)
        guard placed.node.isContainer else {
            place(ref.node, at: placed.frame.offsetBy(dx: distance.width, dy: distance.height))
            return
        }
        let box = placed.canvasShape.bounds, scale = screen.placement.scale
        position([.element(ref): CGPoint(x: box.minX + distance.width * scale, y: box.minY + distance.height * scale)])
    }

    func deleteScreen(_ id: TreeScreen.ID) {
        change {
            $0.screens.removeAll { $0.id == id }
            if $0.startScreenID == id { $0.startScreenID = nil }
            for index in $0.screens.indices { $0.screens[index].root.unlink(from: id) }
            for index in $0.canvas.indices { $0.canvas[index].unlink(from: id) }
            for index in $0.components.indices { $0.components[index].root.unlink(from: id) }
        }
    }

    func setStartScreen(_ id: UUID?) {
        let resolved = id.flatMap { candidate in content.screens.contains(where: { $0.id == candidate }) ? candidate : nil }
        guard content.startScreenID != resolved else { return }
        change { $0.startScreenID = resolved }
    }

    func wire(_ nodeID: UUID, inInstance instanceID: UUID? = nil, to interaction: LayerInteraction?) {
        guard let instanceID else {
            update(nodeID) { $0.interaction = interaction }
            return
        }
        guard let componentID = placedInstance(instanceID)?.instance?.componentID else { return }
        updateComponent(componentID) { component in
            component.root.change(nodeID) { $0.interaction = interaction }
        }
    }

    func flowNode(_ nodeID: UUID, inInstance instanceID: UUID?) -> LayerNode? {
        guard let instanceID else { return node(nodeID) }
        guard let instance = placedInstance(instanceID) else { return nil }
        return ComponentResolver.resolved(instance, in: tree.components).descendant(nodeID)
    }

    func linkSource(of node: LayerNode) -> (nodeID: UUID, instanceID: UUID?, interaction: LayerInteraction?) {
        if node.interaction == nil, let instance = node.instance,
           let root = ComponentResolver.component(instance.componentID, in: tree.components)?.root, root.interaction != nil {
            return (root.id, node.id, root.interaction)
        }
        return (node.id, nil, node.interaction)
    }

    private func placedInstance(_ id: UUID) -> LayerNode? {
        let found = node(id) ?? tree.components.lazy.compactMap { $0.root.descendant(id) }.first
        return found?.instance == nil ? nil : found
    }

    func setTitle(_ title: String?, undoable: Bool = true) {
        let cleaned = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = cleaned?.isEmpty == false ? cleaned : nil
        if undoable {
            change { $0.title = value }
        } else {
            content.title = value
        }
    }

    func numberTitle(_ numbered: String, for title: String) {
        guard content.title == title, numbered != title else { return }
        internLive()
        let before = content
        isChanging = true
        content.title = numbered
        internLive()
        isChanging = false
        for steps in [undoable, redoable] {
            steps.last { $0.step?.lastNamed == title }?.step?.record(from: before, to: content, change: changeCount)
        }
        onChange?(content)
    }

    func updateCanvas(_ body: (inout CanvasSettings) -> Void) {
        change { body(&$0.settings) }
    }

    func restore(_ previous: TreeContent) {
        change { $0 = previous }
    }

    @discardableResult
    func rehost(_ ref: NodeRef) -> NodeRef {
        guard let placed = placed(ref) else { return ref }
        let middle = placed.canvasShape.centre
        let goesOnScreens = placed.node.isContainer || placed.node.kind.belongsOnScreens
        let target = goesOnScreens ? treeScreen(at: middle) : nil
        let host: NodeRef.Host = target.map { .screen($0.id) } ?? .canvas
        if host != ref.host, let target, !canvas.keepsLayout { loosen([target.root.id]) }
        guard host != ref.host, move(ref.node, to: target.map { .screen($0.id) } ?? .canvas) else { return ref }
        return self.ref(of: ref.node) ?? ref
    }

    @discardableResult
    func move(_ ref: NodeRef, toScreen screenID: TreeScreen.ID?, origin: CGPoint?) -> NodeRef? {
        guard let placed = placed(ref) else { return nil }
        if let screenID {
            guard treeScreen(screenID) != nil, placed.node.isContainer || placed.node.kind.belongsOnScreens else { return nil }
        }
        let host: NodeRef.Host = screenID.map { .screen($0) } ?? .canvas

        guard host != ref.host else {
            var frame = placed.frame
            if let origin {
                frame.origin = origin
            } else {
                let onCanvas = placed.placement.canvasRect(for: placed.frame)
                let center = placed.placement.localPoint(for: CGPoint(x: onCanvas.midX, y: onCanvas.midY))
                frame.origin = CGPoint(x: (center.x - placed.frame.width / 2).rounded(), y: (center.y - placed.frame.height / 2).rounded())
            }
            let distance = CGSize(width: frame.minX - placed.frame.minX, height: frame.minY - placed.frame.minY)
            if placed.node.isContainer, let moved = self.origin(of: ref.node, movedBy: distance) {
                update(ref.node) { $0.frame.origin = moved }
            } else {
                place(ref.node, at: frame)
            }
            return ref
        }
        var moved = false
        asOneStep {
            moved = move(ref.node, to: screenID.map { .screen($0) } ?? .canvas)
            if moved, let origin { update(ref.node) { $0.frame.origin = origin } }
        }
        return moved ? NodeRef(host: host, node: ref.node) : nil
    }

    enum Editor: Hashable, Sendable {
        case hand
        case turn
        case app
    }

    @MainActor final class Edit {
        fileprivate(set) var editor: Editor
        fileprivate var step: HistoryStep? {
            didSet { later = [] }
        }
        fileprivate var later: [Weak] = []
        fileprivate var nested = 0
        fileprivate(set) var isOpen = true
        fileprivate var takesOnlyItsOwn = false
        fileprivate var name: String?

        fileprivate init(editor: Editor) {
            self.editor = editor
        }

        var isInHistory: Bool { step != nil }
    }

    fileprivate struct Weak {
        weak var step: HistoryStep?
    }

    @ObservationIgnored private var edits: [Edit] = []
    @ObservationIgnored private var acting: Edit?

    @discardableResult
    func beginEdit(by editor: Editor = .hand) -> Edit {
        if let acting {
            acting.nested += 1
            return acting
        }
        let edit = Edit(editor: editor)
        edits.append(edit)
        return edit
    }

    func beginEdit(by editor: Editor = .hand, takingOnlyItsOwn: Bool) -> Edit {
        let edit = beginEdit(by: editor)
        if edit !== acting { edit.takesOnlyItsOwn = takingOnlyItsOwn }
        return edit
    }

    func name(_ edit: Edit?, _ name: String) {
        guard let edit, edit.step == nil, edit !== acting else { return }
        edit.name = name
    }

    func rename(_ edit: Edit?, _ name: String) {
        guard let edit, edit !== acting else { return }
        edit.name = name
        guard let step = edit.step, step.name != name else { return }
        guard let undoManager, step === lastStep, !undoManager.isUndoing, !undoManager.isRedoing, !undoManager.canRedo else {
            step.name = name
            return
        }
        let renamed = step.renamed(name)
        let mark = historyMark
        withdraw(step)
        register(renamed)
        historyMark = mark
        edit.step = renamed
    }

    func beginEdit(by editor: Editor, takingOver edit: Edit?) -> Edit {
        guard let edit, edit.isOpen, acting == nil else {
            if let edit, edit !== acting { endEdit(edit) }
            return beginEdit(by: editor)
        }
        edit.editor = editor
        return edit
    }

    func beginEditOfItsOwn(by editor: Editor) -> Edit {
        let edit = Edit(editor: editor)
        edits.append(edit)
        return edit
    }

    func endEdit(_ edit: Edit) {
        if edit.nested > 0 {
            edit.nested -= 1
            return
        }
        guard edit.isOpen else { return }
        edit.isOpen = false
        edits.removeAll { $0 === edit }
        guard let step = edit.step else { return }
        if step.changesNothing {
            withdraw(step)
            edit.step = nil
            return
        }
        if edit.editor == .app || !isInHistory(step) { putOnTop(edit) }
        markNeedsSaving()
    }

    func endEdit(by editor: Editor = .hand) {
        if let acting, acting.nested > 0 {
            acting.nested -= 1
            return
        }
        guard let edit = edits.last(where: { $0.editor == editor }) else { return }
        endEdit(edit)
    }

    func endAllEdits() {
        for edit in edits.reversed() {
            edit.nested = 0
            endEdit(edit)
        }
    }

    func act<T>(for edit: Edit?, _ body: () throws -> T) rethrows -> T {
        guard let edit, edit.isOpen else { return try body() }
        let outer = acting
        acting = edit
        defer { acting = outer }
        return try body()
    }

    var actingEdit: Edit? { acting }

    var isEditing: Bool { edits.contains { $0.editor != .app } }

    private var implicitOwner: Edit? {
        edits.last { $0.editor == .hand && !$0.takesOnlyItsOwn } ?? edits.last { $0.editor == .turn }
    }

    func isEditing(by editor: Editor) -> Bool { edits.contains { $0.editor == editor } }

    var editIsInHistory: Bool { edits.last { $0.editor != .app }?.step != nil }

    private func putOnTop(_ edit: Edit) {
        guard let step = edit.step, let undoManager, !undoManager.isUndoing, !undoManager.isRedoing, !undoManager.canRedo else { return }
        let above = edit.later.compactMap(\.step)
        let underWay = above.compactMap { step in edits.first { $0.step === step } }
        let finished = above.filter { step in !underWay.contains { $0.step === step } }
        guard !isInHistory(step) || (!finished.isEmpty && !finished.contains(where: { $0.touched.meets(step.touched) })) else { return }
        for moving in [edit] + underWay { moveStepToTop(of: moving) }
    }

    private func moveStepToTop(of edit: Edit) {
        guard let step = edit.step else { return }
        let moved = HistoryStep(runs: step.runs)
        moved.isCommand = step.isCommand
        moved.name = step.name
        withdraw(step)
        register(moved)
        edit.step = moved
    }

    func recordedRuns(of edit: Edit) -> Int { edit.step?.runs.count ?? 0 }

    func isLastStep(_ edit: Edit) -> Bool {
        guard let step = edit.step else { return false }
        return step === lastStep
    }

    func onlyScreen(changedBy edit: Edit) -> TreeScreen.ID? {
        edit.step?.onlyScreen
    }

    func markNeedsSaving() {
        guard let undoManager else { return }
        NotificationCenter.default.post(name: .NSUndoManagerWillCloseUndoGroup, object: undoManager)
    }

    @ObservationIgnored private(set) var heldEdit: Edit?

    var isHoldingEdit: Bool { heldEdit != nil }

    @discardableResult
    func beginHeldEdit(named name: String? = nil) -> Edit {
        if let heldEdit {
            heldEdit.nested += 1
            return heldEdit
        }
        let edit = beginEdit(by: .app)
        if let name { self.name(edit, name) }
        heldEdit = edit
        return edit
    }

    func endHeldEdit() {
        guard let heldEdit else { return }
        if heldEdit.nested > 0 {
            heldEdit.nested -= 1
            return
        }
        self.heldEdit = nil
        endEdit(heldEdit)
    }

    func actingForCommand<T>(_ body: () throws -> T) rethrows -> T {
        try act(for: heldEdit, body)
    }

    func apply(_ body: (inout TreeContent) -> Void) {
        change(body)
    }

    func asOneStep(_ body: () -> Void) {
        guard acting == nil, implicitOwner == nil else {
            body()
            return
        }
        asOwnStep(body)
    }

    @discardableResult
    func asOwnStep<T>(_ body: () throws -> T) rethrows -> T {
        if acting != nil { return try body() }
        let edit = beginEdit(by: .app)
        defer { endEdit(edit) }
        return try act(for: edit, body)
    }

    func withLaidOutAhead<T>(_ roots: [TreeScreen.ID: LayerNode], _ body: () throws -> T) rethrows -> T {
        laidOutAhead = roots
        defer { laidOutAhead = [:] }
        return try body()
    }

    private func change(_ body: (inout TreeContent) -> Void) {
        internLive()
        let before = content
        let count = changeCount
        let ahead = laidOutAhead
        laidOutAhead = [:]
        isChanging = true
        let isUndoingOrRedoing = undoManager.map { $0.isUndoing || $0.isRedoing } ?? false
        let structures = keptIndex.flatMap { $0.version == count ? $0.index.hostsWithStructures : nil }
        Self.applying(body, to: &content, previous: before, followingTheRules: followsTheRules, laidOutAhead: ahead,
                      followingPlacements: !keepsPlacementIntents, decliningWhatLeftAStructure: !isUndoingOrRedoing,
                      structures: structures)
        internLive()
        isChanging = false
        guard changeCount != count else { return }
        let owner = acting ?? implicitOwner
        let step: HistoryStep
        if let existing = owner?.step {
            step = existing
        } else {
            step = HistoryStep()
            step.isCommand = owner != nil && owner === heldEdit
            step.name = owner?.name
            owner?.step = step
            register(step)
        }
        step.record(from: before, to: content, change: changeCount)
        onChange?(content)
    }

    @discardableResult
    func markDeclinedOutsideTheHistory(_ ids: [UUID]) -> Bool {
        var marked = Self.declining(Set(ids), in: content)
        guard marked != content else { return false }
        ink.share(&marked)
        content = marked
        pruneInk()
        return true
    }

    private static func applying(_ body: (inout TreeContent) -> Void, to content: inout TreeContent, previous: TreeContent,
                                 followingTheRules: Bool, laidOutAhead: [TreeScreen.ID: LayerNode] = [:],
                                 followingPlacements: Bool, decliningWhatLeftAStructure: Bool,
                                 structures: Set<TreeIndex.Host>?) {
        body(&content)
        let written = followingPlacements ? content : nil
        TreeRules.apply(to: &content, after: holding(laidOutAhead, in: previous, as: content),
                        kept: followingTheRules ? previous : nil)
        if let written { content.followPlacements(since: previous, written: written) }
        if decliningWhatLeftAStructure {
            let leaving = takenOutOfStructures(from: previous, to: content, structures: structures)
            if !leaving.isEmpty { content = declining(Set(leaving), in: content) }
        }
    }

    func keepingPlacementIntents<T>(_ body: () throws -> T) rethrows -> T {
        let outer = keepsPlacementIntents
        keepsPlacementIntents = true
        defer { keepsPlacementIntents = outer }
        return try body()
    }

    private static func holding(_ laidOut: [TreeScreen.ID: LayerNode], in previous: TreeContent,
                                as content: TreeContent) -> TreeContent {
        guard !laidOut.isEmpty else { return previous }
        var previous = previous
        for screen in content.screens {
            guard let root = laidOut[screen.id], screen.root == root else { continue }
            if let index = previous.screens.firstIndex(where: { $0.id == screen.id }) {
                previous.screens[index].root = root
            } else {
                previous.screens.append(screen)
            }
        }
        return previous
    }

    @MainActor fileprivate final class HistoryStep {
        struct Run {
            var before: TreeContent
            var after: TreeContent
        }

        private(set) var runs: [Run] = []
        private(set) var inkIDs: Set<UInt> = []
        var isCommand = false
        var name: String?
        private var lastChange = -1

        init(runs: [Run] = []) {
            self.runs = runs
            refreshInk()
        }

        func record(from before: TreeContent, to after: TreeContent, change: Int) {
            defer {
                lastChange = change
                refreshInk()
            }
            guard let last = runs.last else {
                runs.append(Run(before: before, after: after))
                return
            }
            if lastChange == change - 1 {
                runs[runs.count - 1].after = after
            } else if !TreeChange(from: last.after, to: before).meets(TreeChange(from: last.before, to: last.after)) {
                runs[runs.count - 1] = Run(before: last.before.reverting(last.after, to: before), after: after)
            } else {
                runs.append(Run(before: before, after: after))
            }
        }

        private func refreshInk() {
            var ids: Set<UInt> = []
            for run in runs {
                run.before.eachInk { ids.insert(SharedInk.identity(of: $0)) }
                run.after.eachInk { ids.insert(SharedInk.identity(of: $0)) }
            }
            inkIDs = ids
        }

        func renamed(_ name: String) -> HistoryStep {
            let copy = HistoryStep(runs: runs)
            copy.isCommand = isCommand
            copy.name = name
            copy.lastChange = lastChange
            copy.inkIDs = inkIDs
            return copy
        }

        func undone(from content: TreeContent) -> TreeContent {
            runs.reversed().reduce(content) { $0.reverting($1.after, to: $1.before) }
        }

        var lastNamed: String? {
            runs.last { $0.before.title != $0.after.title }?.after.title
        }

        var changesNothing: Bool {
            guard let last = runs.last?.after else { return true }
            return undone(from: last) == last
        }

        var touched: TreeChange {
            runs.reduce(into: TreeChange()) { $0.formUnion(TreeChange(from: $1.before, to: $1.after)) }
        }

        var onlyScreen: TreeScreen.ID? {
            var screens: Set<TreeScreen.ID> = []
            for run in runs {
                let touched = TreeChange(from: run.before, to: run.after)
                guard !touched.board else { return nil }
                screens.formUnion(touched.screens)
                let was = TreeChange.hosts(in: run.before), now = TreeChange.hosts(in: run.after)
                for id in touched.nodes {
                    for host in [was[id], now[id]] {
                        guard let host else { continue }
                        guard case .screen(let screen) = host else { return nil }
                        screens.insert(screen)
                    }
                }
            }
            guard screens.count == 1, let screen = screens.first,
                  runs.first?.before.screens.contains(where: { $0.id == screen }) == true,
                  runs.last?.after.screens.contains(where: { $0.id == screen }) == true
            else { return nil }
            return screen
        }
    }

    @ObservationIgnored private var undoable: [Weak] = []

    private func isInHistory(_ step: HistoryStep) -> Bool {
        undoable.contains { $0.step === step }
    }

    private var lastStep: HistoryStep? { undoable.last { $0.step != nil }?.step }

    @ObservationIgnored private var redoable: [Weak] = []

    private func forget(_ step: HistoryStep) {
        undoable.removeAll { $0.step == nil || $0.step === step }
        redoable.removeAll { $0.step == nil || $0.step === step }
        pruneInk()
    }

    var nextRedoIsCommand: Bool { redoable.last { $0.step != nil }?.step?.isCommand == true }

    var lastStepIsCommand: Bool { lastStep?.isCommand == true }

    @ObservationIgnored private var stepsToWithdraw: [HistoryStep] = []
    @ObservationIgnored nonisolated(unsafe) private var groupCloseObserver: (any NSObjectProtocol)?

    private func withdraw(_ step: HistoryStep) {
        guard let undoManager else { return }
        historyMark += 1
        forget(step)
        guard undoManager.groupingLevel > 0 else {
            undoManager.removeAllActions(withTarget: step)
            Self.tellHistoryChanged(undoManager)
            return
        }
        stepsToWithdraw.append(step)
        guard groupCloseObserver == nil else { return }
        groupCloseObserver = NotificationCenter.default.addObserver(
            forName: .NSUndoManagerDidCloseUndoGroup, object: undoManager, queue: nil
        ) { [weak self, weak undoManager] _ in
            MainActor.assumeIsolated {
                guard let self, let undoManager, undoManager.groupingLevel == 0 else { return }
                for step in self.stepsToWithdraw { undoManager.removeAllActions(withTarget: step) }
                self.stepsToWithdraw = []
                if let observer = self.groupCloseObserver { NotificationCenter.default.removeObserver(observer) }
                self.groupCloseObserver = nil
                Self.tellHistoryChanged(undoManager)
            }
        }
    }

    nonisolated static let historyDidChange = Notification.Name("LayerDesignHistoryDidChange")

    private static func tellHistoryChanged(_ undoManager: UndoManager) {
        NotificationCenter.default.post(name: historyDidChange, object: undoManager)
    }

    deinit {
        if let groupCloseObserver { NotificationCenter.default.removeObserver(groupCloseObserver) }
    }

    static let commandStepName = String(localized: "Voice Command")

    static let screenEditStepName = String(localized: "Change Screen")

    private func register(_ step: HistoryStep) {
        guard let undoManager else { return }
        historyMark += 1
        if undoManager.isUndoing {
            redoable.append(Weak(step: step))
        } else {
            undoable.append(Weak(step: step))
            let beforeTrim = undoable.count
            undoable.removeAll { $0.step == nil }
            var dropped = undoable.count != beforeTrim
            if undoManager.levelsOfUndo > 0, undoable.count > undoManager.levelsOfUndo {
                undoable.removeFirst(undoable.count - undoManager.levelsOfUndo)
                dropped = true
            }
            if !undoManager.isRedoing, !redoable.isEmpty {
                redoable = []
                dropped = true
            }
            if dropped { pruneInk() }
        }
        if !undoManager.isUndoing {
            for edit in edits where edit.step != nil && edit.step !== step { edit.later.append(Weak(step: step)) }
        }
        let groupsByEvent = undoManager.groupsByEvent
        if groupsByEvent, undoManager.groupingLevel == 0 { undoManager.groupsByEvent = false }
        defer { undoManager.groupsByEvent = groupsByEvent }
        undoManager.beginUndoGrouping()
        undoManager.registerUndo(withTarget: step) { [weak self, step] _ in
            withExtendedLifetime(step) {}
            self?.takeBack(step)
        }
        if let name = step.name {
            undoManager.setActionName(name)
        } else if step.isCommand {
            undoManager.setActionName(Self.commandStepName)
        }
        undoManager.endUndoGrouping()
    }

    private func takeBack(_ step: HistoryStep) {
        forget(step)
        let current = content
        var result = step.undone(from: current)
        TreeRules.apply(to: &result, after: current, kept: followsTheRules ? current : nil)
        ink.share(&result)
        content = result
        var held = current
        ink.share(&held)
        let reverse = HistoryStep(runs: [.init(before: held, after: result)])
        reverse.isCommand = step.isCommand
        reverse.name = step.name
        register(reverse)
        pruneInk()
        for edit in edits where edit.step === step { edit.step = nil }
    }

    private func internLive() {
        ink.share(&content)
    }

    private func pruneInk() {
        var live: Set<UInt> = []
        content.eachInk { live.insert(SharedInk.identity(of: $0)) }
        keptIndex?.content.eachInk { live.insert(SharedInk.identity(of: $0)) }
        for steps in [undoable, redoable] {
            for weak in steps {
                guard let step = weak.step else { continue }
                live.formUnion(step.inkIDs)
            }
        }
        ink.dropUnused(keeping: live)
    }
}

@MainActor
private final class SharedInk {
    private var blobs: [Data: Data] = [:]

    func share(_ content: inout TreeContent) {
        content.shareInk { kept($0) }
    }

    func dropUnused(keeping live: Set<UInt>) {
        blobs = blobs.filter { live.contains(Self.identity(of: $0.key)) }
    }

    static func identity(of ink: Data) -> UInt {
        ink.withUnsafeBytes { UInt(bitPattern: $0.baseAddress) }
    }

    private func kept(_ ink: Data) -> Data {
        if let existing = blobs[ink] { return existing }
        blobs[ink] = ink
        return ink
    }
}

private extension TreeContent {
    mutating func shareInk(_ keep: (Data) -> Data) {
        for index in canvas.indices { canvas[index].shareInk(keep) }
        for index in screens.indices { screens[index].root.shareInk(keep) }
    }

    func eachInk(_ body: (Data) -> Void) {
        for node in canvas { node.eachInk(body) }
        for screen in screens { screen.root.eachInk(body) }
    }
}

private extension LayerNode {
    mutating func shareInk(_ keep: (Data) -> Data) {
        if let ink = content.ink { content.ink = keep(ink) }
        for index in children.indices { children[index].shareInk(keep) }
    }

    func eachInk(_ body: (Data) -> Void) {
        if let ink = content.ink { body(ink) }
        for child in children { child.eachInk(body) }
    }
}
