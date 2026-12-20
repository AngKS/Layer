import CoreGraphics
import Observation
import os
import PencilKit
import SwiftUI

@MainActor @Observable
final class PenTracker {
    var location: CGPoint?
}

struct RetraceEffect: Identifiable, Equatable {
    let id = UUID()
    var strokes: [[CGPoint]]
    var band: CGRect?
}

struct InkGhost: Identifiable, Equatable {
    let id = UUID()
    var strokes: [[CGPoint]]
}

struct KindSuggestion: Identifiable, Equatable {
    let id = UUID()
    var ref: NodeRef
    var kind: ElementKind
    var sketch: CGRect
    var observation: SketchObservation
}

enum Sweep: Equatable, Sendable {
    case lasso([CGPoint])
    case box(from: CGPoint, to: CGPoint)

    var loop: [CGPoint] {
        switch self {
        case .lasso(let points):
            points
        case .box(let start, let end):
            [start, CGPoint(x: end.x, y: start.y), end, CGPoint(x: start.x, y: end.y)]
        }
    }
}

@MainActor @Observable
final class AppModel {
    enum Tool: Sendable {
        case draw
        case select
    }

    enum PanelTab: Sendable {
        case layers, code
    }

    let document: LayerDocument
    let store: DesignStore
    let engine: SketchEngine
    let pen = PenTracker()
    let images: ImageLibrary
    var fileURL: URL? {
        didSet {
            guard fileURL != oldValue else { return }
            let previousID = designID
            designID = fileURL.map(DesignLibrary.id(for:))
            if let previousID, previousID != designID {
                DesignIndexer.forget(design: previousID)
                if let designID { OpenDesigns.shared.designMoved(from: previousID, to: designID) }
            }
            guard !isClosed else {
                if previousID != designID, let snapshot = DesignActions.snapshot(of: self) {
                    Task { await DesignIndexer.index(snapshot) }
                }
                return
            }
            OpenDesigns.shared.opened(self)
            DesignIndexer.designChanged(self)
            matchNameAndFile()
            checkFile()
        }
    }
    private(set) var designID: String?
    private(set) var syncState = SyncState.local(canUseICloud: false)
    var keptVersionsNotice: String?

    @ObservationIgnored weak var drags: CanvasDrags?

    var tool: Tool = .draw {
        didSet {
            guard tool != oldValue else { return }
            if tool == .draw { drawingWaitsForAWiderWindow = false }
            drags?.endAny(model: self)
            endTurn()
            if tool == .draw {
                selection = nil
                scheduleConversion()
                pencilVoiceIfMade?.drawTurnedOn()
                squeezeRouterIfMade?.drawTurnedOn()
            } else {
                settle?.cancel()
            }
        }
    }

    var selection: CanvasSelection? {
        didSet {
            if selection != oldValue {
                scrubber.end(.panel)
                scrubber.forgetHovered(.panel)
                isEditingText = false
                pencilVoiceIfMade?.selectionChanged()
                if !isHoveringList, hovered != nil { hovered = nil }
                endAdjustmentNow()
                turnSession = nil
                if !isRehosting, !isTwisting { endTurn() }
            }
            if selection == nil, isInspectorOpen {
                withAnimation(.smooth(duration: 0.3)) { isInspectorOpen = false }
            }
        }
    }

    var scrollOffset = CGPoint.zero
    var zoomScale: CGFloat = 1
    var viewport: Viewport {
        get { Viewport(offset: scrollOffset, scale: zoomScale) }
        set {
            if scrollOffset != newValue.offset { scrollOffset = newValue.offset }
            if zoomScale != newValue.scale { zoomScale = newValue.scale }
        }
    }
    var settledScale: CGFloat = 1
    var isCanvasLocked = false

    var isLayersOpen = false {
        didSet { if isLayersOpen, fitsOnePanel { isInspectorOpen = false } }
    }
    var panelTab: PanelTab = .layers
    var isInspectorOpen = false {
        didSet { if isInspectorOpen, fitsOnePanel { isLayersOpen = false } }
    }
    var isBoardMenuOpen = false

    func openBoardMenu() {
        guard isCompactSizeClass, isInspectorOpen || isLayersOpen else {
            isBoardMenuOpen = true
            return
        }
        isInspectorOpen = false
        isLayersOpen = false
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            self?.isBoardMenuOpen = true
        }
    }

    var isEditingText = false
    var imagePlaygroundRequest: ImagePlaygroundRequest?
    var convertsAutomatically: Bool {
        didSet {
            settings.set(convertsAutomatically, forKey: AppModel.convertsAutomaticallyKey)
            scheduleConversion()
        }
    }
    var canvasSize: CGSize = .zero {
        didSet { if fitsOnePanel, isLayersOpen, isInspectorOpen { isLayersOpen = false } }
    }
    var topBarBottom: CGFloat = 0
    var isCompactWidth = false
    var isCompactSizeClass = false {
        didSet {
            if fitsOnePanel, isLayersOpen, isInspectorOpen { isLayersOpen = false }
            windowWidthChanged()
        }
    }
    private var hasSeenWindowWidth = false
    private var drawingWaitsForAWiderWindow = false

    private func windowWidthChanged() {
        if !hasSeenWindowWidth {
            hasSeenWindowWidth = true
            guard isCompactSizeClass, tool == .draw else { return }
            tool = .select
            drawingWaitsForAWiderWindow = true
        } else if !isCompactSizeClass, drawingWaitsForAWiderWindow {
            drawingWaitsForAWiderWindow = false
            if tool == .select { tool = .draw }
        }
    }
    private var fitsOnePanel: Bool { isCompactSizeClass || (canvasSize.width > 0 && canvasSize.width < 680) }
    var isAdjusting = false

    var screensBeingDraggedFrom: Set<TreeScreen.ID> {
        guard isAdjusting else { return [] }
        var ids: [UUID] = []
        for case .element(let ref) in selection?.things ?? [] { ids.append(ref.node) }
        if let lifted = drags?.lifted { ids.append(lifted.node) }
        return Set(ids.compactMap { id in
            if case .screen(let screen)? = store.ref(of: id)?.host { screen } else { nil }
        })
    }

    private(set) var effects: [RetraceEffect] = []
    private(set) var ghosts: [InkGhost] = []
    private(set) var hasSketch = false

    @ObservationIgnored weak var ink: InkCanvas.Coordinator?
    @ObservationIgnored private var strokes: [SketchStroke] = []
    @ObservationIgnored private var inFlight: Set<Double> = []
    @ObservationIgnored private var rejected: Set<Set<Double>> = []
    @ObservationIgnored private var settle: Task<Void, Never>?
    @ObservationIgnored private var conversions: [Task<Void, Never>] = []
    @ObservationIgnored private(set) var isPenDown = false
    @ObservationIgnored private(set) var titleSuggestion: Task<Void, Never>?
    var boardName: String { chosenName ?? String(localized: "Untitled") }

    var chosenName: String? {
        if let title = store.title { return title }
        guard let file = fileURL?.deletingPathExtension().lastPathComponent, !DesignFileName.isUntitled(file) else { return nil }
        return file
    }

    @ObservationIgnored var suggestsTitle = true
    @ObservationIgnored private var hasHadName = false
    private var hasBeenNamed: Bool {
        hasHadName || store.title != nil || document.current.fileName.map { !DesignFileName.isUntitled($0) } == true
    }
    @ObservationIgnored private var adjustmentEnd: Task<Void, Never>?

    var fingerDraws: Bool {
        didSet { settings.set(fingerDraws, forKey: AppModel.fingerDrawsKey) }
    }

    @ObservationIgnored let settings: UserDefaults

    func setFingerDraws(_ draws: Bool) {
        fingerDraws = draws
        settings.set(true, forKey: AppModel.fingerDrawsChosenKey)
    }

    func pencilTouched(at viewPoint: CGPoint, elsewhere: Bool = false) {
        if fingerDraws, !settings.bool(forKey: AppModel.fingerDrawsChosenKey) {
            fingerDraws = false
        }
        if elsewhere || chromeFrames.values.contains(where: { $0.contains(viewPoint) }) { return }
        if tool == .draw, !isLassoInHand, let rect = selectionViewRect, rect.insetBy(dx: -8, dy: -8).contains(viewPoint) {
            selection = nil
        }
    }

    @ObservationIgnored var isLassoInHand = false

    @ObservationIgnored var chromeFrames: [String: CGRect] = [:]

    func isOverChrome(_ viewPoint: CGPoint) -> Bool {
        viewPoint.y < topBarBottom
            || chromeFrames.contains { $0.key != PencilVoiceBubble.chromeName && $0.value.contains(viewPoint) }
    }

    nonisolated static let formatChrome = "format"
    nonisolated static let panelSheetChrome = "panel sheet"

    func isOverFormatPanel(_ viewPoint: CGPoint) -> Bool {
        [Self.formatChrome, Self.panelSheetChrome].contains { chromeFrames[$0]?.contains(viewPoint) == true }
    }

    var panelIsASheet: Bool { isCompactSizeClass && (isInspectorOpen || isLayersOpen) }

    let scrubber = Scrubber()

    var needsPencilDetector: Bool {
        (fingerDraws && !settings.bool(forKey: AppModel.fingerDrawsChosenKey)) || (tool == .draw && selection != nil)
    }

    private static let fingerDrawsKey = "fingerDraws"
    private static let fingerDrawsChosenKey = "fingerDrawsChosen"
    private static let convertsAutomaticallyKey = "convertsAutomatically"

    init(document: LayerDocument, settings: UserDefaults = AppSettings.defaults) {
        self.document = document
        self.settings = settings
        fingerDraws = settings.object(forKey: AppModel.fingerDrawsKey) == nil || settings.bool(forKey: AppModel.fingerDrawsKey)
        convertsAutomatically = settings.object(forKey: AppModel.convertsAutomaticallyKey) == nil || settings.bool(forKey: AppModel.convertsAutomaticallyKey)
        squeezesToTalk = settings.object(forKey: AppModel.squeezesToTalkKey) == nil || settings.bool(forKey: AppModel.squeezesToTalkKey)
        let file = document.current
        store = DesignStore(content: file.content)
        images = ImageLibrary(file.images)
        engine = SketchEngine(provider: file.content.settings.resolvedModel.sketchProvider)
        appliedModel = .some(file.content.settings.model)
        hasHadName = file.content.title != nil
        store.onChange = { [weak self, document] content in
            guard self?.isClosed != true else { return }
            document.update { $0.content = content }
            if content.title != nil { self?.hasHadName = true }
            self?.ink?.showDrawings()
            self?.checkDragAfterChange()
            self?.followModelChoice()
            self?.dropSelectionOfMissingThings()
            self?.stopGeneratingForAScreenThatIsGone()
            self?.matchNameAndFile()
            self?.schedulePreview()
            if let self { DesignIndexer.designChanged(self) }
        }
        scrubber.onBegin = { [weak self] in self?.beginScrubbing() }
        scrubber.onEnd = { [weak self] in self?.endScrubbing() }
    }

    @ObservationIgnored private var dragCheck: Task<Void, Never>?

    private func checkDragAfterChange() {
        guard dragCheck == nil, let drags, drags.isDragging, !drags.isMakingChange(in: store) else { return }
        #if DEBUG
        CanvasWork.dragChecks += 1
        #endif
        dragCheck = Task { @MainActor [weak self] in
            guard let self else { return }
            dragCheck = nil
            drags.endIfDraggedIsGone(model: self)
        }
    }

    var modelChoice: ModelChoice { store.content.settings.resolvedModel }

    func setModelChoice(_ choice: ModelChoice) {
        guard store.canvas.model != choice else { return }
        store.updateCanvas { $0.model = choice }
    }

    func applyModelChoice() {
        appliedModel = .some(store.canvas.model)
        engine.use(modelChoice.sketchProvider)
    }

    @ObservationIgnored private var appliedModel: ModelChoice??

    private func followModelChoice() {
        if appliedModel != .some(store.canvas.model) { applyModelChoice() }
    }

    struct ScreenGeneration: Equatable {
        enum Phase: Equatable {
            case writing
            case finished
            case failed(String)
        }

        var screenID: TreeScreen.ID
        var description: String
        var elementCount = 0
        var phase = Phase.writing
        var isThinking = true
        var leftOut = 0
        var unfixedIssues: [UnfixedIssue: [UUID]] = [:]
        var unfixed: Int { UnfixedIssue.nodes(in: unfixedIssues) }
        var report: String? { UnfixedIssue.report(leftOut: leftOut, unfixedIssues) }
    }

    private(set) var generation: ScreenGeneration?
    @ObservationIgnored private var generationTask: Task<Void, Never>?
    @ObservationIgnored private var generationDismissal: Task<Void, Never>?
    @ObservationIgnored var generationOutcomePause: Duration = .seconds(4)

    var isGenerating: Bool { generation?.phase == .writing }

    @discardableResult
    func generateScreen(from description: String, named name: String? = nil, near anchor: CGPoint? = nil,
                        device: DeviceFrame? = nil) -> TreeScreen.ID? {
        let prompt = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isGenerating, !isClosed else { return nil }

        let device = device ?? store.canvas.sketchDevice
        let board = store.tree.screens.isEmpty ? nil : SketchPrompt.describe(board: store.content)
        let joined = store.actingEdit.flatMap { $0 === store.heldEdit ? $0 : nil }
        let ownsEdit = joined == nil
        let edit = joined ?? store.beginEditOfItsOwn(by: .app)
        store.name(edit, String(localized: "Generate Screen"))
        let tokens = store.canvas.tokens
        let placement = DesignActions.placementForNewScreen(device, in: self, near: anchor)
        let added = store.act(for: edit) {
            store.addScreen(TreeScreen(name: name ?? ScreenGenerator.name(for: prompt), origin: placement.origin,
                                       scale: placement.scale, deviceID: device == .iPhone ? nil : device.id,
                                       root: Outline.parse("", isComplete: true, tokens: tokens)))
        }
        guard let screenID = added else {
            if ownsEdit {
                store.endEdit(edit)
                screenNotice = Self.whyNoScreen(on: device)
            }
            return nil
        }
        generationTask?.cancel()
        generationDismissal?.cancel()
        DesignActions.reveal(.screen(screenID), in: self, selecting: false)
        generation = ScreenGeneration(screenID: screenID, description: prompt)

        let request = ScreenGenerator.Request(description: prompt, board: board, choice: modelChoice, tokens: tokens)
        let stream = screenStream(request)
        let writer = GenerationWriter(screenID: screenID)
        #if DEBUG
        writer.beforeCommit = { [weak self] in self?.beforeGenerationCommit?() }
        #endif
        generationWasStopped = false
        generationTask = Task { [weak self] in
            var isRefused = false
            do {
                for try await update in stream {
                    guard let self else { return }
                    guard store.root(of: screenID) != nil else { break }
                    switch update {
                    case .startedWriting:
                        generation?.isThinking = false
                    case .screen(let root):
                        let prepared = await writer.prepare(root, from: store)
                        var isCommitted = false
                        if let prepared, !isClosed {
                            withAnimation(.snappy(duration: 0.25)) {
                                isCommitted = store.act(for: edit) { writer.commit(prepared, to: store) }
                            }
                        }
                        generation?.isThinking = false
                        if let prepared, isCommitted {
                            generation?.elementCount = root.leafCount
                            generation?.unfixedIssues = prepared.unfixed
                        } else if prepared != nil, !isClosed, store.root(of: screenID) != nil {
                            isRefused = true
                        }
                    case .leftOut(let diagnostics):
                        generation?.leftOut = diagnostics.count { $0.reason != .actionNotRun }
                    }
                    if isRefused { break }
                }
                self?.finishGeneration(error: isRefused ? NoRoomForTheScreen() : nil, edit: edit, ownsEdit: ownsEdit)
            } catch {
                self?.finishGeneration(error: error is CancellationError ? nil : error, edit: edit, ownsEdit: ownsEdit)
            }
        }
        return screenID
    }

    private struct NoRoomForTheScreen: LocalizedError {
        var errorDescription: String? { AppModel.designIsFull }
    }

    func stopGenerating() {
        generationWasStopped = isGenerating
        generationTask?.cancel()
    }

    @ObservationIgnored private var generationWasStopped = false

    private func stopGeneratingForAScreenThatIsGone() {
        guard isGenerating, let generation, store.treeScreen(generation.screenID) == nil else { return }
        generationTask?.cancel()
    }

    func waitForGeneration() async {
        await generationTask?.value
    }

    @ObservationIgnored var screenStream: (ScreenGenerator.Request) -> AsyncThrowingStream<ScreenGenerator.Update, any Error> = {
        ScreenGenerator.stream($0)
    }

    #if DEBUG
    @ObservationIgnored var beforeGenerationCommit: (@MainActor () -> Void)?
    #endif

    private func finishGeneration(error: (any Error)?, edit: DesignStore.Edit, ownsEdit: Bool) {
        generationTask = nil
        let wasStopped = generationWasStopped
        generationWasStopped = false
        defer { if ownsEdit { store.endEdit(edit) } }
        guard var finished = generation else { return }
        guard !isClosed else {
            generation = nil
            return
        }
        guard let screen = store.treeScreen(finished.screenID) else {
            generation = nil
            return
        }
        if finished.elementCount == 0, screen.root.leafCount == 0 {
            store.act(for: edit) { store.deleteScreen(finished.screenID) }
        }
        if wasStopped, finished.elementCount == 0 {
            generation = nil
            return
        }
        if let error {
            finished.phase = .failed(error.localizedDescription)
        } else {
            finished.phase = finished.elementCount > 0 ? .finished : .failed(ScreenGenerator.GenerationError.nothingWritten.localizedDescription)
        }
        finished.isThinking = false
        generation = finished
        if finished.phase == .finished {
            generationDismissal = Task { [weak self] in
                try? await Task.sleep(for: self?.generationOutcomePause ?? .zero)
                guard !Task.isCancelled else { return }
                withAnimation(.smooth(duration: 0.3)) { self?.dismissGeneration() }
            }
        }
    }

    func dismissGeneration() {
        guard !isGenerating else { return }
        generationDismissal?.cancel()
        generation = nil
    }

    func pencilBarFlickedAway() {
        guard isCompactSizeClass, tool == .draw else { return }
        withAnimation(.smooth(duration: 0.3)) { tool = .select }
    }

    private(set) var voice: VoiceCall?
    var voiceNotice: String?

    var isInVoiceCall: Bool { voice != nil }

    var offersVoiceMode: Bool {
        isCompactSizeClass && tool != .draw && !isInVoiceCall && !isLayersOpen && !isInspectorOpen
    }

    func startVoiceCall() {
        guard voice == nil else { return }
        if case .unavailable(let reason) = modelChoice.sketchProvider.readiness() {
            voiceNotice = reason
            return
        }
        Task { await startVoiceCall(route: DictationRoute(), runner: VoiceAgent(model: self)) }
    }

    let voiceCommands = VoiceCommandGate()

    @ObservationIgnored var phoneLine = PhoneLine.shared

    static let closedProblem = "The design has closed."

    func stopPencilListening() {
        pencilVoiceIfMade?.stopListening()
    }

    func startVoiceCall(route: any VoiceRoute, runner: any VoiceCommandRunner) async {
        guard voice == nil else { return }
        tool = .select
        drawingWaitsForAWiderWindow = false
        for design in OpenDesigns.shared.all where design !== self { design.stopPencilListening() }
        stopPencilListening()
        let call = VoiceCall(route: route, runner: runner, vocabulary: { [weak self] in self?.voiceVocabulary ?? [] }, line: phoneLine)
        call.gate = voiceCommands
        (runner as? VoiceAgent)?.onStep = { [weak call] step in call?.showStep(step) }
        call.onEnd = { [weak self, weak call] in
            guard let self, let call, self.voice === call else { return }
            self.voiceNotice = call.endReason
            withAnimation(.smooth(duration: 0.3)) { self.voice = nil }
        }
        withAnimation(.smooth(duration: 0.3)) { voice = call }
        await call.start()
    }

    func endVoiceCall() {
        voice?.end()
    }

    func windowLeftTheScreen() {
        endVoiceCall()
        pencilVoiceIfMade?.stopListening()
    }

    var pencilVoice: PencilVoice {
        get {
            if let pencilVoiceIfMade { return pencilVoiceIfMade }
            let made = PencilVoice(model: self)
            pencilVoiceIfMade = made
            return made
        }
        set { pencilVoiceIfMade = newValue }
    }

    @ObservationIgnored private var pencilVoiceIfMade: PencilVoice?

    var screenEditor: ScreenEditor {
        if let screenEditorIfMade { return screenEditorIfMade }
        let made = ScreenEditor(model: self)
        screenEditorIfMade = made
        return made
    }

    @ObservationIgnored private var screenEditorIfMade: ScreenEditor?

    var squeezeRouter: SqueezeRouter {
        if let squeezeRouterIfMade { return squeezeRouterIfMade }
        let made = SqueezeRouter(model: self)
        squeezeRouterIfMade = made
        return made
    }

    @ObservationIgnored private var squeezeRouterIfMade: SqueezeRouter?

    var squeezesToTalk: Bool {
        didSet {
            guard squeezesToTalk != oldValue else { return }
            if !squeezesToTalk { pencilVoiceIfMade?.squeezeToTalkTurnedOff() }
        }
    }

    static let squeezesToTalkKey = "squeezesToTalk"

    func readSqueezesToTalk() {
        squeezesToTalk = settings.object(forKey: AppModel.squeezesToTalkKey) == nil || settings.bool(forKey: AppModel.squeezesToTalkKey)
    }

    func setSqueezesToTalk(_ on: Bool) {
        AppModel.setSqueezesToTalk(on, in: settings, designs: [self] + openDesigns().filter { $0 !== self })
    }

    static func setSqueezesToTalk(_ on: Bool, in settings: UserDefaults = AppSettings.defaults, designs: [AppModel] = OpenDesigns.shared.all) {
        settings.set(on, forKey: squeezesToTalkKey)
        for design in designs where design.settings === settings { design.readSqueezesToTalk() }
    }

    @ObservationIgnored var openDesigns: @MainActor () -> [AppModel] = { OpenDesigns.shared.all }

    var voiceVocabulary: [String] {
        var seen: Set<String> = []
        let tree = store.tree
        let words = tree.screens.flatMap { [$0.name] + $0.root.leaves.map(\.content.text) } + tree.canvasLeaves.map(\.content.text)
        return words
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.count <= 60 && seen.insert($0).inserted }
            .prefix(100)
            .map(\.self)
    }

    @ObservationIgnored private var renaming: Task<Void, Never>?
    @ObservationIgnored private var refusedName: String?
    @ObservationIgnored private var previewRefresh: Task<Void, Never>?
    @ObservationIgnored private let fileLog = Logger(subsystem: "kahshin.Layer", category: "file")

    @ObservationIgnored private(set) var isClosed = false

    func isShown(in view: UIView) -> Bool {
        ink?.canvases.contains { $0.isDescendant(of: view) } == true
    }

    @discardableResult
    func prepareToClose() async -> Bool {
        if let closing {
            await closing.value
            return false
        }
        guard !isClosed else { return false }
        let getting = Task {
            await refreshPreview()
            if titleSuggestion != nil, store.title == nil, !hasBeenNamed {
                store.setTitle(engine.fallbackTitle(for: store.content), undoable: false)
            }
            await settleFileName()
            close()
        }
        closing = getting
        await getting.value
        return true
    }

    @ObservationIgnored private var closing: Task<Void, Never>?

    @ObservationIgnored var takenActions: [TakenAction] = []
    var undoNotice: String?

    var screenNotice: String?

    var addNotice: String?

    static func whyNoScreen(on device: DeviceFrame) -> String {
        let problems = device.problems
        guard problems.isEmpty else { return "The device “\(device.name)” can't be used. \(problems.joined(separator: " "))" }
        return designIsFull
    }

    nonisolated static var designIsFull: String {
        "The design already holds as much as Layer keeps: \(TreeRules.maximumNodes.formatted()) things, nested at most \(TreeRules.maximumDepth) deep."
    }

    func withdrawTakenActionsWithNothingLeft() {
        let content = store.content
        takenActions.removeAll { action in
            guard !action.canTakeBack(from: content) else { return false }
            action.withdraw()
            return true
        }
    }

    func prepareHistoryMove() {
        ink?.flushPendingInk()
    }

    func close() {
        guard !isClosed else { return }
        ink?.flushPendingInk()
        drags?.endAny(model: self)
        endTurn()
        adjustmentEnd?.cancel()
        adjustmentEnd = nil
        adjustment = nil
        store.endAllEdits()
        if document.hasChangesSinceSnapshot { store.markNeedsSaving() }
        isClosed = true
        for action in takenActions { action.withdraw() }
        takenActions.removeAll()
        voice?.end()
        pencilVoiceIfMade?.designClosed()
        OpenDesigns.shared.closed(self)
        titleSuggestion?.cancel()
        previewRefresh?.cancel()
        fileCheck?.cancel()
        generationTask?.cancel()
        generationDismissal?.cancel()
        settle?.cancel()
        suggestionExpiry?.cancel()
        structureOfferExpiry?.cancel()
        for conversion in conversions { conversion.cancel() }
        conversions.removeAll()
    }

    @ObservationIgnored private var matched: (url: URL, title: String?)?

    private func matchNameAndFile() {
        guard let url = fileURL, renaming == nil, !isClosed else { return }
        if let matched, matched.url == url, matched.title == store.title { return }
        matched = (url, store.title)
        let onDisk = url.deletingPathExtension().lastPathComponent
        let known = document.current.fileName
        if known != onDisk {
            document.update { $0.fileName = onDisk }
            if known == nil, document.isNew {
                DesignFileName.untitled = DesignFileName.withoutNumber(onDisk)
            } else if known != nil || (store.title == nil && !DesignFileName.isUntitled(onDisk)) {
                if store.title != onDisk { store.setTitle(onDisk, undoable: false) }
            }
        }

        guard let title = store.title else { return }
        let wanted = DesignFileName.fileName(for: title)
        guard !wanted.isEmpty, wanted != onDisk, wanted != refusedName else { return }
        renaming = Task { [weak self] in
            let moved = try? await DesignFileName.rename(url, to: wanted)
            guard let self else { return }
            renaming = nil
            guard let moved else {
                fileLog.error("Couldn't rename the design's file to match its board")
                refusedName = wanted
                return
            }
            let name = moved.deletingPathExtension().lastPathComponent
            document.update { $0.fileName = name }
            if name != wanted { store.numberTitle(name, for: title) }
            fileURL = moved
            matchNameAndFile()
        }
    }

    @ObservationIgnored private var fileCheck: Task<Void, Never>?
    @ObservationIgnored var keepConflictingVersions: @Sendable (URL) async -> [String] = { await CloudFile.keepConflictingVersions(of: $0) }

    @ObservationIgnored var isActive = true {
        didSet { if isActive, !oldValue { OpenDesigns.shared.activated(self) } }
    }
    @ObservationIgnored private var fileCheckDelay: Duration = .seconds(3)

    func checkFile() {
        fileCheckDelay = .seconds(3)
        scheduleFileCheck()
    }

    private func scheduleFileCheck() {
        guard let url = fileURL, !isClosed else { return }
        fileCheck?.cancel()
        fileCheck = Task { [weak self] in
            guard let keep = self?.keepConflictingVersions else { return }
            let copies = await keep(url)
            if !copies.isEmpty, let self, !isClosed, fileURL == url {
                let names = copies.map { "“\($0)”" }.formatted(.list(type: .and))
                keptVersionsNotice = copies.count == 1
                    ? "This design was changed on another device at the same time. That version is kept as \(names), beside this one."
                    : "This design was changed on other devices at the same time. Those versions are kept as \(names), beside this one."
            }
            guard !Task.isCancelled else { return }
            let state = await Task.detached { CloudFile.syncState(of: url) }.value
            guard let self, !Task.isCancelled, fileURL == url else { return }
            if syncState != state { syncState = state }
            guard state.isInFlux, isActive else { return }
            try? await Task.sleep(for: fileCheckDelay)
            guard !Task.isCancelled, isActive else { return }
            fileCheckDelay = min(fileCheckDelay * 2, .seconds(60))
            fileCheck = nil
            scheduleFileCheck()
        }
    }

    func settleFileName() async {
        let deadline = ContinuousClock.now + .seconds(2)
        while renaming != nil, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    @ObservationIgnored private var lastBoardChange = ContinuousClock.now
    @ObservationIgnored private var isPreviewStale = false

    private func schedulePreview() {
        isPreviewStale = true
        lastBoardChange = .now
        guard previewRefresh == nil, !isClosed else { return }
        previewRefresh = Task { [weak self] in
            while true {
                guard let due = self.map({ $0.lastBoardChange + .seconds(5) }) else { return }
                if ContinuousClock.now >= due { break }
                try? await Task.sleep(until: due)
                if Task.isCancelled { return }
            }
            await self?.refreshPreviewInBackground()
            guard let self, !Task.isCancelled else { return }
            previewRefresh = nil
            images.keepDecoded(store.content.imageIDs)
            if needsPreview { schedulePreview() }
        }
    }

    @ObservationIgnored private var previewedBoard: TreeContent?

    private var board: TreeContent { document.current.content }

    private var needsPreview: Bool {
        guard document.current.preview != nil else { return true }
        guard let previewedBoard else { return isPreviewStale }
        return previewedBoard != board
    }

    func fileToShare(in temporary: URL = FileManager.default.temporaryDirectory) async throws -> URL {
        ink?.flushPendingInk()
        await refreshPreview()
        let file = document.current
        let name = [fileURL?.deletingPathExtension().lastPathComponent, store.title.map(DesignFileName.fileName(for:))]
            .compactMap(\.self).first { !$0.isEmpty } ?? DesignFileName.untitled
        return try await Task.detached(priority: .userInitiated) {
            ShareItem.clearOldCopies(in: temporary)
            let folder = temporary.appendingPathComponent(ShareItem.copyPrefix + UUID().uuidString)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let url = folder.appendingPathComponent(name).appendingPathExtension("layer")
                try file.wrapper().write(to: url, options: .atomic, originalContentsURL: nil)
                return url
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw error
            }
        }.value
    }

    func refreshPreview() async {
        previewRefresh?.cancel()
        previewRefresh = nil
        await refreshPreviewInBackground()
    }

    func leavingTheScreen() {
        ink?.flushPendingInk()
        Task { await refreshPreview() }
        withdrawTakenActionsWithNothingLeft()
        if document.hasChangesSinceSnapshot { store.markNeedsSaving() }
    }

    private func refreshPreviewInBackground() async {
        guard needsPreview, !isClosed else { return }
        let shown = board
        isPreviewStale = false
        guard let parts = await BoardSnapshot.thumbnailParts(of: self) else {
            previewedBoard = shown
            document.update { $0.preview = nil }
            return
        }
        let picture = await Task.detached(priority: .utility) { parts.thumbnail() }.value
        guard !isClosed, !Task.isCancelled, board == shown else { return }
        previewedBoard = shown
        document.update { $0.preview = picture }
    }

    var isBusy: Bool {
        !effects.isEmpty || !inFlight.isEmpty || !unreadGroups(zoom: viewport.scale).isEmpty
    }

    var selectedNode: PlacedNode? {
        guard case .element(let ref) = selection else { return nil }
        return store.placed(ref)
    }

    var selectedScreenID: TreeScreen.ID? {
        guard case .screen(let id) = selection, store.treeScreen(id) != nil else { return nil }
        return id
    }

    var selectedThings: [CanvasSelection] {
        let version = store.contentVersion
        if let kept = thingsKept, kept.version == version, kept.selection == selection { return kept.things }
        let things = store.things(in: selection)
        thingsKept = (selection, version, things)
        return things
    }

    @ObservationIgnored private var thingsKept: (selection: CanvasSelection?, version: Int, things: [CanvasSelection])?

    var selectedLeafNodes: [PlacedNode] {
        var seen: Set<UUID> = []
        return selectedThings.flatMap { thing -> [PlacedNode] in
            guard case .element(let ref) = thing, let selected = store.placed(ref) else { return [] }
            guard selected.node.isContainer else { return [selected] }
            var leaves: [UUID] = []
            func collect(_ node: LayerNode) {
                for child in node.children {
                    if child.isContainer { collect(child) } else { leaves.append(child.id) }
                }
            }
            collect(selected.node)
            return leaves.compactMap(store.placed)
        }.filter { seen.insert($0.node.id).inserted }
    }

    func canvasTapped(at viewPoint: CGPoint) {
        pointTapped(at: viewPoint, picksAnyElement: false)
    }

    func selectionAreaTapped(at viewPoint: CGPoint) {
        if tool == .draw {
            guard !fingerDraws else { return }
            canvasTapped(at: viewPoint)
        } else {
            pointTapped(at: viewPoint, picksAnyElement: true)
        }
    }

    private func pointTapped(at viewPoint: CGPoint, picksAnyElement: Bool) {
        let point = viewport.canvasPoint(for: viewPoint)
        let target = hoverTarget(at: viewPoint)
        if case .element(let ref)? = target, picksAnyElement || tool == .draw || store.node(ref.node)?.kind == .drawing {
            pick(target)
        } else if case .screen(let id)? = target, let frame = screenFrame(id), !frame.contains(point) {
            pick(.screen(id))
        } else if selection == nil, let screen = screenID(at: point) {
            pick(.screen(screen))
        } else if let screen = screenID(at: point), restingOnCanvas.isEmpty, isLiftOfRestedFinger(on: .screen(screen)) {
            rested = nil
        } else if let screen = screenID(at: point), isSecondTap(on: .screen(screen)) {
            pick(.screen(screen))
        } else if !isNearMiss(viewPoint) {
            pick(nil)
        }
    }

    private func screenFrame(_ id: TreeScreen.ID) -> CGRect? {
        let tree = store.tree
        return tree.screens.first { $0.id == id }.map { $0.canvasFrame(on: tree.device(of: $0)) }
    }

    private func screenID(at point: CGPoint) -> TreeScreen.ID? {
        let tree = store.tree
        return tree.screens.last { $0.canvasFrame(on: tree.device(of: $0)).contains(point) }?.id
    }

    private static let nearMiss: CGFloat = 8

    private func isNearMiss(_ viewPoint: CGPoint) -> Bool {
        selectedThings.contains { thing in
            if case .element(let ref) = thing, store.node(ref.node)?.kind == .drawing { return false }
            guard let shape = store.canvasShape(of: thing).map(viewport.viewShape(for:)) else { return false }
            return Self.distance(from: viewPoint, toEdgeOf: shape) <= Self.nearMiss
        }
    }

    private static func distance(from point: CGPoint, toEdgeOf shape: TurnedRect) -> CGFloat {
        let back = Rotation.rotate(point, about: shape.centre, by: -shape.degrees)
        let rect = shape.rect
        let outsideX = max(rect.minX - back.x, 0, back.x - rect.maxX)
        let outsideY = max(rect.minY - back.y, 0, back.y - rect.maxY)
        if outsideX > 0 || outsideY > 0 { return hypot(outsideX, outsideY) }
        return min(back.x - rect.minX, rect.maxX - back.x, back.y - rect.minY, rect.maxY - back.y)
    }

    func targetTapped(_ thing: CanvasSelection, at viewPoint: CGPoint) {
        if let drawing = inkTarget(at: viewPoint) {
            pick(.element(drawing))
        } else if case .element(let ref) = thing, store.node(ref.node)?.isContainer == true {
            let point = viewport.canvasPoint(for: viewPoint)
            let leaf = TreeTargets.leaf(at: point, in: ref.node, content: store.tree, index: store.index)
            pick(.element(leaf.map { NodeRef(host: ref.host, node: $0) } ?? ref))
        } else {
            pick(thing)
        }
    }

    func inkTarget(at viewPoint: CGPoint) -> NodeRef? {
        drawing(at: viewport.canvasPoint(for: viewPoint))
    }

    @ObservationIgnored var restingFingers: () -> [CGPoint] = { [] }
    @ObservationIgnored private var rested: (on: CanvasSelection?, lifted: ContinuousClock.Instant?)?

    @ObservationIgnored var now: () -> ContinuousClock.Instant = { .now }
    static let doubleTapInterval: Duration = .milliseconds(350)
    @ObservationIgnored var lastFingerTouch: () -> (landed: ContinuousClock.Instant, lifted: ContinuousClock.Instant)? = { nil }
    static let liftToHandling: Duration = .milliseconds(100)
    static let longestTap: Duration = .milliseconds(750)
    static let retraceFloor: Duration = .milliseconds(750)
    @ObservationIgnored private var lastTap: (thing: CanvasSelection, at: ContinuousClock.Instant, before: CanvasSelection?, after: CanvasSelection?)?

    var enteredGroups: Set<UUID> {
        enteredGroups(in: selection)
    }

    private func enteredGroups(in selection: CanvasSelection?) -> Set<UUID> {
        var entered: Set<UUID> = []
        for case .element(let ref) in selection?.things ?? [] {
            entered.formUnion(store.groups(holding: ref).map(\.node))
        }
        return entered
    }

    func pickTarget(_ thing: CanvasSelection) -> CanvasSelection {
        guard case .element(let ref) = thing else { return thing }
        return .element(store.pickTarget(for: ref, entered: enteredGroups))
    }

    func pick(_ thing: CanvasSelection?) {
        let finger = restingOnCanvas.first
        var held: CanvasSelection?
        if let finger {
            held = hoverTarget(at: finger).map(pickTarget(_:))
            if case .screen(let id) = held, case .element(let ref) = thing, ref.host == .screen(id) { held = nil }
            rested = (held, nil)
        } else {
            let isLift = isLiftOfRestedFinger(on: thing.map(pickTarget(_:)))
            rested = nil
            if isLift { return }
        }
        guard let thing else {
            lastTap = nil
            selectByTap(nil)
            return
        }
        let time = now()
        if isSecondTap(on: thing), let last = lastTap {
            let made = selection(afterDoubleTapOn: thing, from: last.before)
            lastTap = (thing, time, made, made)
            selectByTap(made)
            return
        }
        let target = pickTarget(thing)
        var seeded = selection
        if finger != nil {
            guard target != held else { return }
            if let held, seeded?.things.contains(held) != true { seeded = held }
        }
        let made = selection(afterTapOn: target, from: seeded)
        lastTap = (thing, time, seeded, made)
        selectByTap(made)
    }

    private func isSecondTap(on thing: CanvasSelection) -> Bool {
        guard let lastTap, lastTap.thing == thing, lastTap.after == selection else { return false }
        let time = now()
        guard let finger = lastFingerTouch(), time - finger.lifted < Self.liftToHandling, finger.landed > lastTap.at else {
            return time - lastTap.at < Self.doubleTapInterval
        }
        return finger.landed - lastTap.at < Self.doubleTapInterval && finger.lifted - finger.landed <= Self.longestTap
    }

    private func selection(afterTapOn thing: CanvasSelection, from current: CanvasSelection?) -> CanvasSelection? {
        guard let current else { return thing }
        if current.contains(thing) { return current.removing(thing) }
        var things = current.things
        if case .element(let ref) = thing {
            var holders: [CanvasSelection] = store.groups(holding: ref).map { .element($0) }
            if case .screen(let id) = ref.host { holders.append(.screen(id)) }
            things.subtract(holders.filter(current.contains))
            if let node = store.node(ref.node), node.isContainer {
                let inside = Set(TreeEdit.ids(in: node).dropFirst())
                things = things.filter { thing in
                    if case .element(let selected) = thing { !inside.contains(selected.node) } else { true }
                }
            }
        }
        return CanvasSelection(things.union([thing]))
    }

    func pickInList(_ thing: CanvasSelection) {
        tool = .select
        selection = selection(afterTapOn: thing, from: selection)
    }

    private func selection(afterDoubleTapOn thing: CanvasSelection, from before: CanvasSelection?) -> CanvasSelection? {
        var target = thing
        if case .element(let leaf) = thing {
            let first = store.pickTarget(for: leaf, entered: enteredGroups(in: before))
            let isOnSelectedScreen = if case .screen(let id) = leaf.host { before?.contains(.screen(id)) == true } else { false }
            target = .element(isOnSelectedScreen ? first : store.nextLevel(in: first, towards: leaf))
        }
        if before?.contains(target) == true { return before }
        return selection(afterTapOn: target, from: before)
    }

    private(set) var tapSelectionChanges = 0

    private func selectByTap(_ new: CanvasSelection?) {
        guard new != selection else { return }
        selection = new
        tapSelectionChanges += 1
    }

    private var restingOnCanvas: [CGPoint] {
        restingFingers().filter { finger in !chromeFrames.values.contains { $0.contains(finger) } }
    }

    private func isLiftOfRestedFinger(on thing: CanvasSelection?) -> Bool {
        guard let rested, rested.on == thing else { return false }
        return rested.lifted.map { ContinuousClock.now - $0 < .milliseconds(400) } ?? true
    }

    func fingersLifted() {
        rested?.lifted = .now
    }

    func select(enclosedBy loop: [CGPoint]) {
        selection = CanvasSelection(store.things(enclosedBy: loop))
    }

    private(set) var sweep: Sweep?

    func lassoDrawn(_ points: [CGPoint]) {
        sweep = .lasso(points)
    }

    func boxDragged(from start: CGPoint, to end: CGPoint) {
        let box = Sweep.box(from: start, to: end)
        sweep = box
        let picked = CanvasSelection(store.things(enclosedBy: box.loop.map(viewport.canvasPoint(for:))))
        if selection != picked { selection = picked }
    }

    func sweepEnded() {
        if case .lasso(let points) = sweep {
            select(enclosedBy: points.map(viewport.canvasPoint(for:)))
        }
        sweep = nil
    }

    func sweepCancelled() {
        sweep = nil
    }

    func deselect(_ thing: CanvasSelection) {
        guard let selection, selection.contains(thing) else { return }
        self.selection = selection.removing(thing)
    }

    func rehostSelection() {
        guard let selection else { return }
        let session = turnSession.flatMap { $0.selection == selection && $0.matches(store) ? $0 : nil }
        isRehosting = true
        defer { isRehosting = false }
        let rehosted = store.rehost(selection)
        self.selection = rehosted
        if let session, let rehosted { turnSession = session.rehosted(as: rehosted, in: store) }
    }

    func rehost(_ things: [CanvasSelection], landing land: ((NodeRef) -> Void)? = nil) {
        let selected = selection
        let session = turnSession.flatMap { $0.selection == selected && $0.matches(store) ? $0 : nil }
        isRehosting = true
        defer { isRehosting = false }
        var renamed: [CanvasSelection: CanvasSelection] = [:]
        let inOrder = CanvasSelection(things).map { store.things(in: $0) } ?? []
        store.asOneStep {
            for case .element(let ref) in inOrder {
                if let land { land(ref) } else { store.rehost(ref) }
                if let now = store.ref(of: ref.node), now != ref { renamed[.element(ref)] = .element(now) }
            }
        }
        guard let selected, selected.things.contains(where: { renamed[$0] != nil }) else { return }
        let rehosted = CanvasSelection(selected.things.map { renamed[$0] ?? $0 })
        selection = rehosted
        if let session, let rehosted { turnSession = session.rehosted(as: rehosted, in: store) }
        if case .element(let ref, let degrees, let own)? = turnStart, case .element(let now)? = renamed[.element(ref)] {
            turnStart = .element(now, degrees: degrees, own: own)
        }
    }

    @ObservationIgnored private var isRehosting = false

    private func drawing(at point: CGPoint) -> NodeRef? {
        ink?.drawing(at: point, tolerance: 14 / viewport.scale).map { .init(host: .canvas, node: $0) }
    }

    var hovered: CanvasSelection?
    var isHoveringList = false

    func hoverTarget(at viewPoint: CGPoint, skippingDrawings: Bool = false) -> CanvasSelection? {
        let point = viewport.canvasPoint(for: viewPoint)
        if !skippingDrawings, let drawing = drawing(at: point) { return .element(drawing) }
        let targets = store.treeTargets(entered: enteredGroups)
        if let hit = topmost(at: point, among: targets.hosts[.canvas] ?? [], on: .canvas, skippingDrawings: skippingDrawings) {
            return .element(hit)
        }
        let tree = store.tree
        let showsNames = store.canvas.showsFrameNames
        for screen in tree.screens.reversed() {
            if let hit = topmost(at: point, among: targets.hosts[.screen(screen.id)] ?? [], on: .screen(screen.id), skippingDrawings: skippingDrawings) {
                return .element(hit)
            }
            let device = tree.device(of: screen)
            if screen.canvasFrame(on: device).contains(point) || (showsNames && screen.labelFrame(on: device).contains(point)) {
                return .screen(screen.id)
            }
        }
        return nil
    }

    private func topmost(
        at point: CGPoint, among targets: [TreeTargets.Target], on host: NodeRef.Host, skippingDrawings: Bool
    ) -> NodeRef? {
        for target in targets.reversed() where target.shape.contains(point) {
            if target.isContainer {
                if let leaf = TreeTargets.leaf(at: point, in: target.id, content: store.tree, index: store.index) {
                    return .init(host: host, node: leaf)
                }
            } else if skippingDrawings, store.node(target.id)?.kind == .drawing {
                continue
            }
            return .init(host: host, node: target.id)
        }
        return nil
    }

    func viewRect(of target: CanvasSelection) -> CGRect? {
        store.canvasFrame(of: target).map(viewport.viewRect(for:))
    }

    var isSelectionLocked: Bool {
        selection.map(store.isLocked) ?? false
    }

    func setSelectionLocked(_ locked: Bool) {
        guard let selection else { return }
        if locked {
            store.setLocked(true, selection)
        } else {
            store.unlock(selection)
        }
    }

    var canDuplicateSelection: Bool { selection != nil }

    var canLockSelection: Bool { selection != nil }

    func duplicateSelection() {
        guard var selection else { return }
        let things = selectedThings
        func barScreen(_ thing: CanvasSelection) -> TreeScreen? {
            if case .element(let ref) = thing { store.screenWhoseTabBar(is: ref) } else { nil }
        }
        if let screen = things.lazy.compactMap(barScreen).first {
            addNotice = TabBars.refusal(screen: screen.name, bar: nil)
            guard let others = CanvasSelection(things.filter { barScreen($0) == nil }) else { return }
            selection = others
        }
        guard let copies = store.duplicate(selection) else { return }
        self.selection = copies
    }

    func arrangeSelection(_ arrangement: DesignStore.Arrangement) {
        guard let selection else { return }
        store.arrange(selection, arrangement)
    }

    func canArrangeSelection(_ arrangement: DesignStore.Arrangement) -> Bool {
        selection.map { store.canArrange($0, arrangement) } ?? false
    }

    func groupSelection() {
        groupSelection(as: .group)
    }

    var canGroupSelection: Bool {
        canGroupSelection(as: .group)
    }

    var groupSelectionSpansHosts: Bool {
        Set(selectedThings.compactMap { thing -> NodeRef.Host? in
            if case .element(let ref) = thing { ref.host } else { nil }
        }).count > 1
    }

    func ungroupSelection() {
        guard canUngroupSelection, case .element(let ref) = selection, let members = store.ungroup(ref) else { return }
        selection = members
    }

    var canUngroupSelection: Bool {
        guard let selected = selectedNode else { return false }
        return selected.node.isContainer && !selected.isLocked
    }

    var canDistributeSelection: Bool {
        (selection?.things.count ?? 0) >= 3 && !isSelectionLocked
    }

    func toggleLockOfSelection() {
        setSelectionLocked(!isSelectionLocked)
    }

    func toggleHidden(_ ref: NodeRef) {
        guard store.placed(ref) != nil else { return }
        store.update(ref.node) { $0.isHidden.toggle() }
        guard store.node(ref.node)?.isHidden == true, let selection else { return }
        let index = store.index
        let kept = selection.things.filter { thing in
            guard case .element(let selected) = thing else { return true }
            return selected.node != ref.node && !index.ancestors(of: selected.node).contains(ref.node)
        }
        if kept.count != selection.things.count { self.selection = CanvasSelection(kept) }
    }

    func toggleLock(_ ref: NodeRef) {
        guard let placed = store.placed(ref) else { return }
        if placed.isLocked {
            store.unlock(.element(ref))
        } else {
            store.update(ref.node) { $0.isLocked = true }
        }
    }

    var selectionViewRect: CGRect? {
        let area: CGRect?
        switch selection {
        case .element, .several:
            area = selectionShape.map { viewport.viewShape(for: $0).bounds }
        case .screen:
            area = selectedScreenID.flatMap(store.treeScreen).map { screen in
                let device = store.tree.device(of: screen)
                return viewport.viewRect(for: screen.canvasFrame(on: device).union(screen.labelFrame(on: device)))
            }
        case nil:
            return nil
        }
        guard let area, let knob = knobViewPoint else { return area }
        let reach = Self.knobTarget / 2
        return area.union(CGRect(x: knob.x - reach, y: knob.y - reach, width: Self.knobTarget, height: Self.knobTarget))
    }

    var canTurnSelection: Bool {
        var hasUnlocked = false
        for thing in selectedThings {
            guard case .element(let ref) = thing else { return false }
            if let placed = store.placed(ref), !placed.isLocked { hasUnlocked = true }
        }
        return hasUnlocked
    }

    private(set) var isTurning = false
    private(set) var snappedTurn: Double?
    @ObservationIgnored private var startMark: Double?

    private enum TurnStart {
        case element(NodeRef, degrees: Double, own: DesignStore.OwnAngle?)
        case several(turned: Double)
    }
    @ObservationIgnored private var turnStart: TurnStart?
    @ObservationIgnored private var turnBegan: (tree: TreeContent, version: Int)?
    @ObservationIgnored private var turnSession: TurnSession?
    @ObservationIgnored private var moveStart: TurnSession?

    private var turnableNode: PlacedNode? {
        guard let selected = selectedNode, !selected.isLocked else { return nil }
        return selected
    }

    private func setCanvasAngle(of placed: PlacedNode, to degrees: Double, puttingBack start: DesignStore.OwnAngle? = nil) {
        store.setCanvasAngles([placed.ref.node: degrees], puttingBack: start.map { [placed.ref.node: $0] } ?? [:])
    }

    private var severalTurn: TurnSession? {
        guard let selection, selection.isSeveral else { return nil }
        if let turnSession, turnSession.selection == selection, turnSession.matches(store) { return turnSession }
        let version = store.contentVersion
        if let kept = formedTurn, kept.version == version, kept.selection == selection { return kept.session }
        let session = TurnSession.form(for: selection, in: store)
        formedTurn = (selection, version, session)
        return session
    }

    @ObservationIgnored private var formedTurn: (selection: CanvasSelection, version: Int, session: TurnSession?)?

    @discardableResult
    func beginTurn(cuttingDragShort: Bool = false) -> Bool {
        guard !isTurning, canTurnSelection else { return false }
        let start: Double
        if let turnable = turnableNode {
            turnStart = .element(turnable.ref, degrees: turnable.degrees, own: store.ownAngle(of: turnable.ref.node))
            turnBegan = (store.tree, store.contentVersion)
            start = turnable.degrees
        } else if let session = severalTurn {
            turnSession = session
            turnStart = .several(turned: session.turned)
            start = session.outline.degrees + session.turned
        } else {
            return false
        }
        let (mark, isOnMark) = Rotation.snapped(start)
        startMark = isOnMark ? mark : nil
        let drag = cuttingDragShort ? drags?.handOverEdit() : nil
        turnEdit = store.beginEdit(by: .turn, takingOver: drag)
        if let drag, drag === turnEdit {
            store.rename(turnEdit, String(localized: "Move and Rotate"))
        } else {
            store.name(turnEdit, String(localized: "Rotate"))
        }
        isAdjusting = true
        isTurning = true
        return true
    }

    @discardableResult
    func turnSelection(by degrees: Double, snaps: Bool) -> Bool {
        let snapped: Double?
        switch turnStart {
        case .element(let ref, let start, let own):
            guard selection == .element(ref), let placed = store.placed(ref) else { return false }
            let (angle, isSnapped) = snaps ? Rotation.snapped(start + degrees) : (Rotation.normalized(start + degrees), false)
            let began = turnBegan.flatMap { $0.version == store.contentVersion ? $0.tree : nil }
            store.act(for: turnEdit) {
                if angle == start, let began {
                    store.putBack(began)
                } else {
                    setCanvasAngle(of: placed, to: angle, puttingBack: angle == start ? own : nil)
                }
            }
            turnBegan = began.map { ($0, store.contentVersion) }
            snapped = isSnapped ? angle : nil
        case .several(let start):
            guard var session = turnSession, session.selection == selection, session.matches(store) else { return false }
            var turned = Rotation.normalized(start + degrees)
            let (angle, isSnapped) = snaps ? Rotation.snapped(session.outline.degrees + turned) : (0, false)
            if isSnapped { turned = Rotation.normalized(angle - session.outline.degrees) }
            store.act(for: turnEdit) { turn(&session, to: turned) }
            snapped = isSnapped ? angle : nil
        case nil:
            return false
        }
        var shown = snapped
        if let mark = startMark {
            if snapped == mark { shown = nil } else { startMark = nil }
        }
        if snappedTurn != shown { snappedTurn = shown }
        return snapped != nil
    }

    func endTurn() {
        guard isTurning else { return }
        turnStart = nil
        turnBegan = nil
        isTurning = false
        isTwisting = false
        isAdjusting = drags?.isDragging ?? false
        snappedTurn = nil
        startMark = nil
        if let turnEdit { store.endEdit(turnEdit) }
        turnEdit = nil
    }

    @ObservationIgnored private var turnEdit: DesignStore.Edit?

    @ObservationIgnored private(set) var isTwisting = false

    @discardableResult
    func beginTwist() -> Bool {
        guard beginTurn(cuttingDragShort: true) else { return false }
        isTwisting = true
        drags?.endAny(model: self)
        return true
    }

    func twist(by degrees: Double) {
        guard isTwisting else { return }
        turnSelection(by: degrees, snaps: true)
    }

    func endTwist() {
        guard isTwisting else { return }
        endTurn()
    }

    func isOnSelection(_ viewPoint: CGPoint) -> Bool {
        guard let canvas = selectionShape, !chromeFrames.values.contains(where: { $0.contains(viewPoint) }) else { return false }
        let shape = viewport.viewShape(for: canvas)
        return TurnedRect(rect: shape.rect.insetBy(dx: -8, dy: -8), degrees: shape.degrees).contains(viewPoint)
    }

    func rotateSelection(by degrees: Double) {
        if let turnable = turnableNode {
            setCanvasAngle(of: turnable, to: turnable.degrees + degrees)
        } else if canTurnSelection, var session = severalTurn {
            turn(&session, to: Rotation.normalized(session.turned + degrees))
        }
    }

    func resetSelectionTurn() {
        if let turnable = turnableNode {
            setCanvasAngle(of: turnable, to: 0)
        } else if canTurnSelection, var session = severalTurn {
            turn(&session, to: 0)
        }
    }

    func resetSelectionRotation() {
        if case .several = selection, canTurnSelection, let session = severalTurn, Rotation.kept(session.turned) == nil {
            turnEach(selectedThings.compactMap { thing in
                guard case .element(let ref) = thing, store.placed(ref)?.isLocked == false else { return nil }
                return ref
            }, to: 0)
        } else {
            resetSelectionTurn()
        }
    }

    func setAngle(of refs: [NodeRef], to degrees: Double) {
        adjusting { turnEach(refs.filter { !store.isLocked(.element($0)) }, to: degrees) }
    }

    func setGroupRotation(_ ref: NodeRef, to degrees: Double) {
        guard selection == .element(ref), let container = store.placed(ref), container.node.isContainer else { return }
        adjusting { rotateSelection(by: degrees - container.degrees) }
    }

    func setGroupBox(_ ref: NodeRef, x: CGFloat? = nil, y: CGFloat? = nil, width: CGFloat? = nil, height: CGFloat? = nil) {
        adjusting { store.setBox(of: ref, x: x, y: y, width: width, height: height) }
    }

    private func turnEach(_ refs: [NodeRef], to degrees: Double) {
        var angles: [UUID: Double] = [:]
        for ref in refs where store.placed(ref) != nil { angles[ref.node] = degrees }
        store.setCanvasAngles(angles)
    }

    private func turn(_ session: inout TurnSession, to degrees: Double) {
        session.turned = degrees
        store.setCanvasPoses(session.placed(turnedBy: degrees), puttingBack: session.startsPutBack(turnedBy: degrees))
        session.expect(store)
        turnSession = session
    }

    var selectionTurn: Double? {
        if case .several = selection { return severalTurn.map { Rotation.normalized($0.turned) } }
        return selectedNode?.degrees
    }

    var selectionShape: TurnedRect? {
        guard let selection else { return nil }
        guard selection.isSeveral else { return store.canvasShape(of: selection) }
        if let session = severalTurn { return session.shape }
        return store.canvasFrame(of: selection).map { TurnedRect(rect: $0, degrees: 0) }
    }

    static let knobStem: CGFloat = 28
    static let knobTarget: CGFloat = 44

    var knobViewPoint: CGPoint? {
        guard canTurnSelection, let canvas = selectionShape else { return nil }
        let shape = viewport.viewShape(for: canvas)
        let reach = shape.rect.height / 2 + Self.knobStem
        return CGPoint(x: shape.centre.x + shape.down.dx * reach, y: shape.centre.y + shape.down.dy * reach)
    }

    func selectionWillMove() {
        moveStart = nil
        guard let turnSession, turnSession.selection == selection, turnSession.matches(store) else { return }
        moveStart = turnSession
    }

    func selectionMoved(by canvasDelta: CGSize) {
        guard var session = moveStart, session.selection == selection else { return }
        session.translate(by: canvasDelta)
        session.expect(store)
        turnSession = session
    }

    func deleteSelection() {
        guard let selection, !isSelectionLocked else { return }
        store.delete(selection)
        self.selection = nil
    }

    private func dropSelectionOfMissingThings() {
        if let selection {
            let present = selection.things.filter { thing in
                switch thing {
                case .element(let ref): store.ref(of: ref.node) == ref
                case .screen(let id): store.treeScreen(id) != nil
                case .several: false
                }
            }
            if present.count != selection.things.count { self.selection = CanvasSelection(present) }
        }
        if suggestion != nil, !isKeepingTheSuggestion, suggestedPlace != suggestion.flatMap(place(of:)) { dismissSuggestion() }
        if structureOfferIsStale { dismissStructureOffer() }
    }

    func keepingTheSuggestion(_ body: () -> Void) {
        let outer = isKeepingTheSuggestion
        isKeepingTheSuggestion = true
        body()
        isKeepingTheSuggestion = outer
        guard !outer, let suggestion else { return }
        if let place = place(of: suggestion) { suggestedPlace = place } else { dismissSuggestion() }
    }

    private struct SuggestedPlace: Equatable {
        var frame: CGRect
        var rotation: Double
        var placement: Placement
    }

    private func place(of suggestion: KindSuggestion) -> SuggestedPlace? {
        store.placed(suggestion.ref).map { SuggestedPlace(frame: $0.frame, rotation: $0.degrees, placement: $0.placement) }
    }

    private(set) var suggestion: KindSuggestion?
    @ObservationIgnored private var suggestionExpiry: Task<Void, Never>?
    @ObservationIgnored private var suggestedPlace: SuggestedPlace?
    static let suggestionLifetime: Duration = .seconds(8)

    var structureOffer: StructureOffer?
    @ObservationIgnored var structureOfferExpiry: Task<Void, Never>?
    @ObservationIgnored var structureOfferTimeLeft: Duration = StructureConventions.offerLifetime
    @ObservationIgnored var structureOfferShownSince: ContinuousClock.Instant?
    @ObservationIgnored var structureOfferPlaces: [UUID: OfferedPlace] = [:]
    @ObservationIgnored var sketchBatch: [UUID] = []
    @ObservationIgnored var builtStructures: [UUID: LayerNode] = [:]
    @ObservationIgnored private var isKeepingTheSuggestion = false
    @ObservationIgnored private var conversionsUnderWay = 0

    func offer(_ suggestion: KindSuggestion) {
        suggestionExpiry?.cancel()
        suggestedPlace = place(of: suggestion)
        self.suggestion = suggestion
        pauseStructureOfferClock()
        suggestionExpiry = Task { [weak self] in
            try? await Task.sleep(for: Self.suggestionLifetime)
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.25)) { self?.dismissSuggestion() }
        }
    }

    func acceptSuggestion() {
        guard let suggestion else { return }
        dismissSuggestion()
        guard case .screen(let screenID) = suggestion.ref.host, let screen = store.treeScreen(screenID) else { return }
        let changed = store.changeKind(of: suggestion.ref.node, to: suggestion.kind,
                                       fallback: screen.placement.localRect(for: suggestion.sketch)) {
            $0.adoptMarks(of: suggestion.observation)
        }
        guard changed != nil else { return }
        Task { await SketchReadingLog.shared.noteCorrected(suggestion.ref.node, to: suggestion.kind.rawValue) }
    }

    func dismissSuggestion() {
        suggestionExpiry?.cancel()
        suggestionExpiry = nil
        suggestion = nil
        suggestedPlace = nil
        startStructureOfferClock()
    }

    @ObservationIgnored private(set) var isScrubbing = false

    func beginScrubbing() {
        adjustmentEnd?.cancel()
        isScrubbing = true
        beginAdjustment()
    }

    func endScrubbing() {
        isScrubbing = false
        if let adjustment { store.endEdit(adjustment) }
        adjustment = nil
    }

    @ObservationIgnored var adjustmentPause: Duration = .milliseconds(600)

    @ObservationIgnored private var adjustment: DesignStore.Edit?

    func adjusting(_ body: () -> Void) {
        beginAdjustment()
        store.act(for: adjustment, body)
        guard !isScrubbing else { return }
        adjustmentEnd?.cancel()
        adjustmentEnd = Task { [weak self] in
            try? await Task.sleep(for: self?.adjustmentPause ?? .zero)
            guard !Task.isCancelled, let self else { return }
            if let adjustment { store.endEdit(adjustment) }
            adjustment = nil
        }
    }

    func waitForAdjustmentPause() async {
        await adjustmentEnd?.value
    }

    private func beginAdjustment() {
        guard adjustment?.isOpen != true else { return }
        adjustment = store.beginEdit(takingOnlyItsOwn: true)
        store.name(adjustment, String(localized: "Format"))
    }

    private func endAdjustmentNow() {
        guard !isScrubbing, let adjustment else { return }
        adjustmentEnd?.cancel()
        adjustmentEnd = nil
        store.endEdit(adjustment)
        self.adjustment = nil
    }

    private var middleOfView: CGPoint {
        viewport.canvasPoint(for: CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2))
    }

    @discardableResult
    private func add(_ node: LayerNode, at point: CGPoint? = nil, sayingWhyNot: Bool = true, sizedAsNew: Bool = true) -> NodeRef? {
        guard let ref = store.place(node, centredAt: point ?? middleOfView, sizedAsNew: sizedAsNew) else {
            if sayingWhyNot { addNotice = Self.designIsFull }
            return nil
        }
        tool = .select
        selection = .element(ref)
        return ref
    }

    func addAsset(_ asset: Asset, at viewPoint: CGPoint? = nil) {
        let point = viewPoint.map { viewport.canvasPoint(for: $0) }
        AssetLibrary.noteUsed(asset, in: settings)
        switch asset.content {
        case .symbol(let name):
            add(LayerNode.standard(.symbol, symbol: name), at: point)
        case .shape(let kind, let filled):
            var node = LayerNode.standard(.shape)
            node.content.shape = kind
            node.frame.size = kind.size
            node.content.isOn = filled
            add(node, at: point, sizedAsNew: false)
        case .component(let id):
            guard let node = AssetLibrary.element(forComponent: id) else { return }
            if refusesASecondTabBar(node, at: point ?? middleOfView) { return }
            guard add(node, at: point) != nil else { return }
            if node.kind == .stickyNote { isEditingText = true }
        case .frame(let id):
            let device = store.tree.settings.device(named: id)
            guard device.id == id else { return }
            addFrame(device, centeredAt: point)
        case .template(let name):
            addTemplate(name, centeredAt: point)
        case .block(let id):
            addBlock(id, at: point)
        }
    }

    private func refusesASecondTabBar(_ node: LayerNode, at point: CGPoint) -> Bool {
        guard node.kind == .tabBar, let screen = store.treeScreen(at: point), let bar = store.tabBar(on: screen.id) else {
            return false
        }
        tool = .select
        selection = .element(NodeRef(host: .screen(screen.id), node: bar.id))
        addNotice = TabBars.refusal(screen: screen.name, bar: nil)
        return true
    }

    func addBlock(_ id: String, at point: CGPoint? = nil) {
        guard let block = Catalogue.block(id: id) else { return }
        guard let ref = store.placeBlock(LayerNode.block(block, tokens: store.canvas.tokens), centredAt: point ?? middleOfView)
        else {
            addNotice = Self.designIsFull
            return
        }
        tool = .select
        selection = .element(ref)
    }

    func setBlockProperty(_ key: PropertyKey, to value: PropertyValue, of id: UUID) {
        adjusting { store.setBlockProperty(key, to: value, of: id) }
    }

    func addTemplate(_ name: String, centeredAt point: CGPoint? = nil) {
        guard let root = AssetLibrary.template(named: name, tokens: store.canvas.tokens) else { return }
        let device = store.canvas.sketchDevice
        let placement = framePlacement(device, centeredAt: point)
        let added = store.asOwnStep {
            store.addScreen(TreeScreen(name: name, origin: placement.origin, scale: placement.scale,
                                       deviceID: device == .iPhone ? nil : device.id, root: root))
        }
        guard added != nil else {
            screenNotice = Self.whyNoScreen(on: device)
            return
        }
        tool = .select
        selection = nil
        suggestTitleIfNeeded()
    }

    func addSymbol(_ name: String) {
        add(LayerNode.standard(.symbol, symbol: name))
    }

    func addText() {
        guard add(LayerNode.standard(.text)) != nil else { return }
        isEditingText = true
        suggestTitleIfNeeded()
    }

    func addStickyNote() {
        guard add(LayerNode.standard(.stickyNote)) != nil else { return }
        isEditingText = true
    }

    @discardableResult
    func addImage(_ prepared: ImageImport.Prepared, sayingWhyNot: Bool = true) -> NodeRef? {
        let id = images.add(prepared)
        document.update { $0.images[id.uuidString] = prepared.data }
        var node = LayerNode.standard(.image)
        let width = min(prepared.image.size.width, 280)
        node.frame.size = CGSize(width: width.rounded(), height: (width * prepared.image.size.height / max(prepared.image.size.width, 1)).rounded())
        node.content.imageID = id
        return add(node, sayingWhyNot: sayingWhyNot, sizedAsNew: false)
    }

    @discardableResult
    func addFrame(_ device: DeviceFrame, centeredAt point: CGPoint? = nil) -> TreeScreen? {
        guard let screen = store.addScreen(device, at: framePlacement(device, centeredAt: point)) else {
            screenNotice = Self.whyNoScreen(on: device)
            return nil
        }
        tool = .select
        selection = nil
        suggestTitleIfNeeded()
        return screen
    }

    private func framePlacement(_ device: DeviceFrame, centeredAt point: CGPoint?) -> Placement {
        let room = (canvasSize.height - 220) / viewport.scale
        let scale = min(max((room / device.size.height * 100).rounded() / 100, 0.15), 1)
        let size = CGSize(width: device.size.width * scale, height: device.size.height * scale)
        let middle = point ?? middleOfView
        let origin = CGPoint(x: (middle.x - size.width / 2).rounded(), y: (middle.y - size.height / 2).rounded())
        return Placement(origin: origin, scale: scale)
    }

    private func suggestTitleIfNeeded() {
        guard suggestsTitle, store.title == nil, !hasBeenNamed, titleSuggestion == nil else { return }
        titleSuggestion = Task { [weak self] in
            guard let self else { return }
            let title = await engine.suggestTitle(for: store.content)
            if store.title == nil, !hasBeenNamed, !isClosed { store.setTitle(title, undoable: false) }
            titleSuggestion = nil
        }
    }

    func inkChanged(_ changes: DrawingSync.Changes) {
        guard !changes.isEmpty else { return }
        store.apply { changes.apply(to: &$0) }
    }

    func sketchChanged(_ strokes: [SketchStroke]) {
        self.strokes = strokes
        hasSketch = !strokes.isEmpty
        let present = Set(strokes.map(\.key))
        rejected = rejected.filter { $0.isSubset(of: present) }
        scheduleConversion()
    }

    func penDown() {
        isPenDown = true
        settle?.cancel()
    }

    func penUp() {
        isPenDown = false
        scheduleConversion()
    }

    func convertNow() {
        settle?.cancel()
        let zoom = viewport.scale
        for group in unreadGroups(zoom: zoom) {
            inFlight.formUnion(group.map(\.key))
            conversionsUnderWay += 1
            let conversion = Task { [weak self] () -> Void in await self?.convert(group, zoom: zoom) }
            conversions.append(conversion)
            Task { [weak self] in
                await conversion.value
                self?.conversions.removeAll { $0 == conversion }
            }
        }
    }

    func convertSelection(prompt: String) {
        guard let selected = selectedNode, selected.node.kind == .drawing else { return }
        let strokes = selected.node.sketchStrokes
        guard !strokes.isEmpty else { return }
        selection = nil
        let zoom = viewport.scale
        conversionsUnderWay += 1
        let conversion = Task { [weak self] () -> Void in
            guard let self else { return }
            await convert(onScreen(strokes, zoom: zoom), zoom: zoom, drawing: selected.ref, prompt: prompt)
        }
        conversions.append(conversion)
        Task { [weak self] in
            await conversion.value
            self?.conversions.removeAll { $0 == conversion }
        }
    }

    func waitForConversions(limit: Duration = .seconds(30)) async {
        let deadline = ContinuousClock.now + limit
        try? await Task.sleep(for: .milliseconds(300))
        while isBusy || !conversions.isEmpty, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    func discardSketch() {
        settle?.cancel()
        ink?.clearSketch()
    }

    private func scheduleConversion() {
        settle?.cancel()
        guard convertsAutomatically, tool == .draw, !isPenDown, !unreadGroups(zoom: viewport.scale).isEmpty else { return }
        settle = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            self?.convertNow()
        }
    }

    private func onScreen(_ strokes: [SketchStroke], zoom: CGFloat) -> [SketchStroke] {
        strokes.map { stroke in
            SketchStroke(key: stroke.key, points: stroke.points.map { CGPoint(x: $0.x * zoom, y: $0.y * zoom) })
        }
    }

    private func unreadGroups(zoom: CGFloat) -> [[SketchStroke]] {
        SketchAnalyzer.cluster(onScreen(strokes.filter { !inFlight.contains($0.key) }, zoom: zoom))
            .filter { !rejected.contains(Set($0.map(\.key))) }
    }

    private func convert(_ group: [SketchStroke], zoom: CGFloat, drawing: NodeRef? = nil, prompt: String? = nil) async {
        let keys = Set(group.map(\.key))
        let isDrawing = drawing != nil
        defer { if !isDrawing { inFlight.subtract(keys) } }
        defer { conversionsUnderWay -= 1 }
        guard let observation = SketchAnalyzer.observe(group) else {
            if !isDrawing { reject(keys) }
            if conversionsUnderWay == 1 { endSketchBatch() }
            return
        }

        let bounds = observation.bounds.applying(CGAffineTransform(scaleX: 1 / zoom, y: 1 / zoom))
        let canvasStrokes = group.map { $0.points.map { CGPoint(x: $0.x / zoom, y: $0.y / zoom) } }

        let host = store.screenID(under: bounds).flatMap { id in
            store.treeScreen(id).flatMap { screen in store.device(of: id).map { (screen: screen, device: $0) } }
        }
        let placement: SketchPlacement = if let host {
            .onScreen(
                local: host.screen.placement.localRect(for: bounds),
                existing: store.sketchNeighbours(on: host.screen.id),
                size: host.device.size
            )
        } else {
            .openCanvas
        }
        let request = SketchRequest(observation: observation, placement: placement, strokes: group.map(\.points), prompt: prompt)

        var band: CGRect?
        if let host, !observation.form.isEnclosure, request.candidates != [.scratchOut] {
            let frame = host.screen.canvasFrame(on: host.device)
            band = CGRect(x: frame.minX, y: bounds.midY, width: frame.width, height: 0)
        }
        let effect = RetraceEffect(strokes: canvasStrokes, band: band)
        withAnimation(.easeOut(duration: 0.2)) { effects.append(effect) }

        let started = ContinuousClock.now
        let outcome = await engine.outcome(for: request)
        let reading = outcome.reading
        let readingLogID = outcome.logID
        let recognizedText = outcome.recognizedText
        if outcome.decidedBy != .rules {
            let elapsed = ContinuousClock.now - started
            if elapsed < Self.retraceFloor {
                try? await Task.sleep(for: Self.retraceFloor - elapsed)
            }
        }
        guard !isClosed, !Task.isCancelled else {
            effects.removeAll { $0.id == effect.id }
            return
        }

        withAnimation(.smooth(duration: 0.45)) {
            effects.removeAll { $0.id == effect.id }
            let conversion = store.beginEdit(by: .app)
            defer { store.endEdit(conversion) }
            store.act(for: conversion) {
                var converted = false
                var added: NodeRef?
                switch reading {
                case .screen:
                    converted = store.addScreen(from: bounds) != nil
                case .element(let kind):
                    if host != nil {
                        if let id = store.addSketched(kind, from: bounds, confidence: outcome.confidence, decidedBy: outcome.decidedBy,
                                                      adjust: { $0.adoptMarks(of: observation) }) {
                            converted = true
                            added = store.ref(of: id)
                        }
                    } else if !kind.belongsOnScreens || kind == .text,
                              let floating = store.placeLoose(kind, sketchedAs: bounds) {
                        store.update(floating.node) {
                            $0.sketch = LayerNode.SketchIntent(sketched: bounds, on: nil, margin: 0,
                                                               confidence: outcome.confidence, decidedBy: outcome.decidedBy)
                        }
                        added = floating
                        converted = true
                    }
                    if let added, let readingLogID {
                        Task { await SketchReadingLog.shared.link(element: added.node, toEntry: readingLogID) }
                    }
                    if let added, let recognizedText, store.node(added.node)?.kind.hasText == true {
                        store.update(added.node) { $0.content.text = recognizedText }
                    }
                    if let added, host != nil, case .element(let other)? = outcome.alternative, other != kind {
                        offer(KindSuggestion(ref: added, kind: other, sketch: bounds, observation: observation))
                    }
                case .scratchOut, .unknown:
                    break
                }
                if let added, isDrawing {
                    if let label = prompt.flatMap(SketchPrompt.label(in:)), store.node(added.node)?.kind.hasText == true {
                        store.update(added.node) { $0.content.text = label }
                    }
                    selection = .element(added)
                }
                if converted {
                    if let drawing { store.delete(drawing) } else { ink?.removeSketch(keys) }
                    suggestTitleIfNeeded()
                } else if !isDrawing {
                    reject(keys)
                }
                if let added, case .screen = added.host { sketchBatch.append(added.node) }
                if conversionsUnderWay == 1 { endSketchBatch() }
            }
        }
    }

    private func reject(_ keys: Set<Double>) {
        rejected.insert(keys)
        Task { [weak self] in
            var waited = 0
            repeat {
                try? await Task.sleep(for: .seconds(4))
                waited += 4
            } while self?.isPenDown == true && waited < 30
            self?.dissolve(keys)
        }
    }

    private func dissolve(_ keys: Set<Double>) {
        let groups = SketchAnalyzer.cluster(onScreen(strokes, zoom: viewport.scale))
        guard rejected.contains(keys), groups.contains(where: { Set($0.map(\.key)) == keys }) else { return }
        let ghost = InkGhost(strokes: strokes.filter { keys.contains($0.key) }.map(\.points))
        ghosts.append(ghost)
        ink?.removeSketch(keys)
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            self?.ghosts.removeAll { $0.id == ghost.id }
        }
    }
}
