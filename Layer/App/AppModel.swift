import CoreGraphics
import Observation
import os
import PencilKit
import SwiftUI

/// Where the pen is, kept apart from `AppModel` so that tracking it redraws only the cursor.
@MainActor @Observable
final class PenTracker {
    /// In the view's own points, not the canvas's.
    var location: CGPoint?
}

/// A sketch that is being read: its strokes are re-traced in the accent colour meanwhile.
struct RetraceEffect: Identifiable, Equatable {
    let id = UUID()
    var strokes: [[CGPoint]]
    /// For sketches of text: a line across the screen at the sketch's height.
    var band: CGRect?
}

/// A sketch that meant nothing, fading away.
struct InkGhost: Identifiable, Equatable {
    let id = UUID()
    var strokes: [[CGPoint]]
}

/// A close call the Magic Pen settled, offered again as what it nearly was: "Did you mean
/// Text Field?"
struct KindSuggestion: Identifiable, Equatable {
    let id = UUID()
    /// The element the sketch became.
    var ref: NodeRef
    /// What it nearly was instead.
    var kind: ElementKind
    /// Where it was sketched, in canvas points, so that the other kind is laid out from
    /// the same drawing.
    var sketch: CGRect
    /// What the sketch looked like, for what the marks inside it say.
    var observation: SketchObservation
}

/// A line being drawn round things to select them, in the view's points: the loop of the
/// palette's lasso, or the box a finger drags out after resting on the canvas.
enum Sweep: Equatable, Sendable {
    case lasso([CGPoint])
    case box(from: CGPoint, to: CGPoint)

    /// The line as a loop, corner by corner for a box.
    var loop: [CGPoint] {
        switch self {
        case .lasso(let points):
            points
        case .box(let start, let end):
            [start, CGPoint(x: end.x, y: start.y), end, CGPoint(x: start.x, y: end.y)]
        }
    }
}

/// One open design's working state, and the path from Magic Pen sketches to elements.
@MainActor @Observable
final class AppModel {
    enum Tool: Sendable {
        /// The PencilKit palette is up; its selected tool decides what a stroke does.
        case draw
        /// The palette is away; touches select and move things, and pan the canvas.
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
    /// Where the design is saved, when the system has said.
    var fileURL: URL? {
        didSet {
            guard fileURL != oldValue else { return }
            let previousID = designID
            designID = fileURL.map(DesignLibrary.id(for:))
            if let previousID, previousID != designID {
                DesignIndexer.forget(design: previousID)
                // What Siri and Shortcuts hold from before the move still finds the design.
                if let designID { OpenDesigns.shared.designMoved(from: previousID, to: designID) }
            }
            // A rename that finishes after the design closed doesn't list it again, but the
            // design is indexed under its new identifier now: nothing here will change it again.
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
    /// How Siri, Shortcuts and Spotlight know this design: see `DesignLibrary`. Nil until
    /// the system has said where the design is saved.
    private(set) var designID: String?
    /// Where the design's file stands with iCloud.
    private(set) var syncState = SyncState.local(canUseICloud: false)
    /// Set when versions of the design from other devices were kept aside as copies, to
    /// tell the person once.
    var keptVersionsNotice: String?

    /// The canvas's drags, so that one left live by a cancel nobody heard can be ended.
    @ObservationIgnored weak var drags: CanvasDrags?

    var tool: Tool = .draw {
        didSet {
            guard tool != oldValue else { return }
            // Drawing chosen in a narrow window is kept, whatever the width does next.
            if tool == .draw { drawingWaitsForAWiderWindow = false }
            // A drag or a turn whose end was never heard ends here: left live, a drag stops
            // every other, and a turn keeps its part of the step open.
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
                // A Format field's ruler, and the field the pen was over, were for what was
                // selected: a squeeze with the pen still over the panel mustn't scrub it.
                scrubber.end(.panel)
                scrubber.forgetHovered(.panel)
                isEditingText = false
                pencilVoiceIfMade?.selectionChanged()
                // What the pointer hovered was picked as the selection stood: after a double-tap
                // into a group, the outline of the outer group is stale. A row of the Layers list
                // ends its own hover (it is also gone when its group closes).
                if !isHoveringList, hovered != nil { hovered = nil }
                // The format panel's changes so far are a step, apart from the next selection's.
                endAdjustmentNow()
                // Several things turn about a pivot fixed as they are selected, and forgotten
                // when the selection changes: selected again, they form a new one.
                turnSession = nil
                // A turn of what was selected ends with it: the knob that was turning it goes,
                // and may never hear its drag end. Not two fingers' twist, which ends as they
                // lift, nor a turn of what a drag has given to other hosts, still the same things.
                if !isRehosting, !isTwisting { endTurn() }
            }
            // The format panel is for the selection: with nothing selected it goes.
            if selection == nil, isInspectorOpen {
                withAnimation(.smooth(duration: 0.3)) { isInspectorOpen = false }
            }
        }
    }

    /// Where the canvas has scrolled to and how far it is zoomed, tracked apart: panning
    /// changes only the offset, so what depends on the zoom alone isn't redrawn by a pan.
    /// Kept current by the ink canvases, which own the scrolling and zooming.
    var scrollOffset = CGPoint.zero
    var zoomScale: CGFloat = 1
    /// Which part of the canvas is showing. Reading it depends on both the offset and the
    /// zoom; read `zoomScale` alone where only the zoom matters.
    var viewport: Viewport {
        get { Viewport(offset: scrollOffset, scale: zoomScale) }
        set {
            if scrollOffset != newValue.offset { scrollOffset = newValue.offset }
            if zoomScale != newValue.scale { zoomScale = newValue.scale }
        }
    }
    /// The zoom the canvas last came to rest at. Text is redrawn sharp for this zoom,
    /// rather than on every frame of a pinch.
    var settledScale: CGFloat = 1
    /// While locked, the canvas can't be panned or zoomed by touch.
    var isCanvasLocked = false

    var isLayersOpen = false {
        didSet { if isLayersOpen, fitsOnePanel { isInspectorOpen = false } }
    }
    var panelTab: PanelTab = .layers
    /// Whether the paintbrush's panel of settings for the selection or the canvas is open.
    var isInspectorOpen = false {
        didSet { if isInspectorOpen, fitsOnePanel { isLayersOpen = false } }
    }
    /// Whether the menu under the board's name is open: its name, and the canvas's settings.
    var isBoardMenuOpen = false

    /// Opens the board's menu. In a compact window a panel's sheet makes way for it first,
    /// since only one sheet can show at a time.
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

    /// Whether the selected element's text is being typed into.
    var isEditingText = false
    /// An image being made in Image Playground, while its sheet is up. See `ImagePlaygroundSupport`.
    var imagePlaygroundRequest: ImagePlaygroundRequest?
    /// Whether sketches convert on their own once the pen has rested for a moment.
    /// Remembered between launches.
    var convertsAutomatically: Bool {
        didSet {
            settings.set(convertsAutomatically, forKey: AppModel.convertsAutomaticallyKey)
            scheduleConversion()
        }
    }
    /// The size of the view the canvas is shown in, which is the size of the window.
    var canvasSize: CGSize = .zero {
        didSet { if fitsOnePanel, isLayersOpen, isInspectorOpen { isLayersOpen = false } }
    }
    /// How far down the view the bar across the top reaches.
    var topBarBottom: CGFloat = 0
    /// Whether the window is too narrow for the controls to be spread along its edges.
    /// The top bar decides, from whether its tools fit beside the board's name: when they
    /// don't they fold into a menu, and undo, redo and zoom share one control.
    var isCompactWidth = false
    /// Whether the window is narrow enough that iPadOS lays it out like an iPhone. Sheets
    /// then rise from the bottom edge, which is how the panels open, and the pencil
    /// palette is a bar fixed across the bottom rather than one that floats.
    var isCompactSizeClass = false {
        didSet {
            if fitsOnePanel, isLayersOpen, isInspectorOpen { isLayersOpen = false }
            windowWidthChanged()
        }
    }
    /// Whether the window has said how wide it is yet: the first time is the design opening.
    private var hasSeenWindowWidth = false
    /// Drawing was left off because the design opened in a narrow window. It comes on when
    /// the window widens, unless something else was chosen meanwhile.
    private var drawingWaitsForAWiderWindow = false

    /// A design opened in a narrow window, or on a phone, starts with Draw off: the pencil
    /// bar would take the bottom of a small screen before anything was drawn. The palette
    /// comes when the window widens, or when Draw is turned on.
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
    /// Whether there is only room for one panel at a time.
    private var fitsOnePanel: Bool { isCompactSizeClass || (canvasSize.width > 0 && canvasSize.width < 680) }
    /// True while an element is being dragged or resized, which shows the spacing guides.
    var isAdjusting = false

    /// The screens that hold what is being dragged, one thing or several, a thing lifted out of
    /// a row among them: each is drawn above the others until what it holds is dropped. Each
    /// thing is found by its node id in the index, wherever it is now.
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
    /// True while there is Magic Pen ink on the canvas that hasn't become anything.
    private(set) var hasSketch = false

    @ObservationIgnored weak var ink: InkCanvas.Coordinator?
    /// Magic Pen strokes, in canvas points.
    @ObservationIgnored private var strokes: [SketchStroke] = []
    @ObservationIgnored private var inFlight: Set<Double> = []
    /// Stroke groups that were read and meant nothing. They linger briefly, in case more
    /// strokes are coming to complete them, and are not re-read as they are.
    @ObservationIgnored private var rejected: Set<Set<Double>> = []
    @ObservationIgnored private var settle: Task<Void, Never>?
    /// Sketches being read, so that a design that closes can stop them.
    @ObservationIgnored private var conversions: [Task<Void, Never>] = []
    @ObservationIgnored private(set) var isPenDown = false
    /// The name being thought up for the board, while it is: a test can wait for it.
    @ObservationIgnored private(set) var titleSuggestion: Task<Void, Never>?
    /// The board's name as it is shown: its own, or else its file's, unless the file still
    /// has the name new designs get. A name undone or cleared showed "Untitled" in the top
    /// bar, while the file, Files and Siri kept the name (review m2).
    var boardName: String { chosenName ?? String(localized: "Untitled") }

    /// The board's own name, or else its file's, if somebody chose that.
    var chosenName: String? {
        if let title = store.title { return title }
        guard let file = fileURL?.deletingPathExtension().lastPathComponent, !DesignFileName.isUntitled(file) else { return nil }
        return file
    }

    /// Whether the board is given a name of the app's once it has something on it. A test
    /// about something else turns it off, so that no name lands in the middle of it.
    @ObservationIgnored var suggestsTitle = true
    /// Whether the board has had a name here, given by hand or by the app.
    @ObservationIgnored private var hasHadName = false
    /// Whether the board has been named: it has had a name here, or its file has one
    /// somebody chose. A name is suggested only for a board that hasn't, so one cleared or
    /// undone stays so, rather than a suggestion renaming the file again (M4).
    private var hasBeenNamed: Bool {
        hasHadName || store.title != nil || document.current.fileName.map { !DesignFileName.isUntitled($0) } == true
    }
    @ObservationIgnored private var adjustmentEnd: Task<Void, Never>?

    /// Whether a finger draws while the palette is up. Once Apple Pencil has been seen,
    /// it doesn't: the Pencil draws, and a finger selects, moves, pans and taps buttons.
    /// Until then a finger draws, so that Layer works without a Pencil. Either way it can
    /// be set in the format panel, after which it is left as set. Remembered between launches.
    var fingerDraws: Bool {
        didSet { settings.set(fingerDraws, forKey: AppModel.fingerDrawsKey) }
    }

    /// Where the app's own settings are kept: see `AppSettings`. A test can give a design
    /// settings of its own.
    @ObservationIgnored let settings: UserDefaults

    /// Set by hand in the format panel.
    func setFingerDraws(_ draws: Bool) {
        fingerDraws = draws
        settings.set(true, forKey: AppModel.fingerDrawsChosenKey)
    }

    /// Apple Pencil touched the canvas. The first time, a finger stops drawing, unless
    /// that has been set by hand. `elsewhere` is a touch in a presentation of its own over
    /// the canvas: a panel's sheet, a popover or an alert.
    func pencilTouched(at viewPoint: CGPoint, elsewhere: Bool = false) {
        if fingerDraws, !settings.bool(forKey: AppModel.fingerDrawsChosenKey) {
            fingerDraws = false
        }
        // On a panel, a popover or the bars, the Pencil is pressing a control, scrubbing a
        // field for instance, not landing on the canvas.
        if elsewhere || chromeFrames.values.contains(where: { $0.contains(viewPoint) }) { return }
        // With the palette up, the Pencil is for drawing: landing on what a finger
        // selected lets go of it, rather than dragging it about. Not with the lasso in
        // hand, though: what the lasso has picked, the Pencil can drag.
        if tool == .draw, !isLassoInHand, let rect = selectionViewRect, rect.insetBy(dx: -8, dy: -8).contains(viewPoint) {
            selection = nil
        }
    }

    /// Whether the palette's lasso is the tool in hand. Then a loop drawn on the canvas
    /// selects what it goes round, rather than leaving ink. Kept current by the ink canvas.
    @ObservationIgnored var isLassoInHand = false

    /// Where the controls that float over the canvas are, in the view's points, by name.
    /// Read when the Pencil touches down, not drawn from, so not observed.
    @ObservationIgnored var chromeFrames: [String: CGRect] = [:]

    /// Whether a point in the view is over the bar across the top or a control floating over
    /// the canvas, for a squeeze. The pencil's bubble still on screen from the last squeeze
    /// isn't counted: a squeeze over it is a new one, which replaces it.
    func isOverChrome(_ viewPoint: CGPoint) -> Bool {
        viewPoint.y < topBarBottom
            || chromeFrames.contains { $0.key != PencilVoiceBubble.chromeName && $0.value.contains(viewPoint) }
    }

    /// The name the Format panel's frame is reported under while it floats beside the canvas.
    nonisolated static let formatChrome = "format"
    /// The name a panel's sheet's frame is reported under, in window points.
    nonisolated static let panelSheetChrome = "panel sheet"

    /// Whether a point in the view is over the Format panel, beside the canvas or in its
    /// sheet: where a field's hover is a field's.
    func isOverFormatPanel(_ viewPoint: CGPoint) -> Bool {
        [Self.formatChrome, Self.panelSheetChrome].contains { chromeFrames[$0]?.contains(viewPoint) == true }
    }

    /// Whether a panel is showing as a sheet, which it does only in a compact window. The
    /// sheet then has the squeeze, rather than the canvas under it.
    var panelIsASheet: Bool { isCompactSizeClass && (isInspectorOpen || isLayersOpen) }

    /// The ruler that scrubs a Format field or the zoom, one for the window: one ruler is up
    /// at a time, and a squeeze has only the one to keep or bring up.
    let scrubber = Scrubber()

    /// Whether the Pencil detector has anything to do: notice a first Pencil, or let go of
    /// what a finger selected when the Pencil lands on it.
    var needsPencilDetector: Bool {
        (fingerDraws && !settings.bool(forKey: AppModel.fingerDrawsChosenKey)) || (tool == .draw && selection != nil)
    }

    private static let fingerDrawsKey = "fingerDraws"
    private static let fingerDrawsChosenKey = "fingerDrawsChosen"
    private static let convertsAutomaticallyKey = "convertsAutomatically"

    init(document: LayerDocument, settings: UserDefaults = AppSettings.defaults) {
        self.document = document
        self.settings = settings
        // All on until set otherwise.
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
            // A command or generation still unwinding after the design closed doesn't
            // write to a document the browser has already let go of.
            guard self?.isClosed != true else { return }
            document.update { $0.content = content }
            if content.title != nil { self?.hasHadName = true }
            // A drawing moved, locked, hidden, deleted or put back by undo shows on the ink canvas.
            self?.ink?.showDrawings()
            // Something else may have locked or taken away what a finger is dragging.
            self?.checkDragAfterChange()
            self?.followModelChoice()
            self?.dropSelectionOfMissingThings()
            self?.stopGeneratingForAScreenThatIsGone()
            self?.matchNameAndFile()
            self?.schedulePreview()
            if let self { DesignIndexer.designChanged(self) }
        }
        // A Format field's scrub undoes as one step, however long it takes. The zoom's
        // isn't an edit, and the scrubber calls neither for it.
        scrubber.onBegin = { [weak self] in self?.beginScrubbing() }
        scrubber.onEnd = { [weak self] in self?.endScrubbing() }
    }

    /// The check put off until after a change, of whether what a drag moves is still there.
    @ObservationIgnored private var dragCheck: Task<Void, Never>?

    /// Sees, once the change being told of is done with, whether a drag under way still has
    /// what it moves: ending the drag ends the edit the change may be part of. Not for the
    /// drag's own frames, which neither lock nor take away what it moves, and once for all
    /// the changes made before it runs. A task was made for every change, each frame of a
    /// drag among them (audit C6).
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

    // MARK: The model

    /// The model this design uses, as saved in its file or the app's default.
    var modelChoice: ModelChoice { store.content.settings.resolvedModel }

    /// Changes the model this design uses, saved in its file. Undoable like any setting.
    func setModelChoice(_ choice: ModelChoice) {
        guard store.canvas.model != choice else { return }
        store.updateCanvas { $0.model = choice }
    }

    /// Points the sketch engine at this design's model. Cheap when nothing changed, so it
    /// runs on every change to the design and whenever the app's model settings change.
    func applyModelChoice() {
        appliedModel = .some(store.canvas.model)
        engine.use(modelChoice.sketchProvider)
    }

    /// The design's own choice of model as it was last applied. Every change to the design,
    /// each frame of a drag among them, used to apply the choice again, which reads the
    /// app's default and its lists of models from the user's defaults and decodes them.
    @ObservationIgnored private var appliedModel: ModelChoice??

    /// Applies the model choice if the design's own has changed. A change to the app's
    /// default applies it through `applyModelChoice()`, on `ModelPreferences.changed`.
    private func followModelChoice() {
        if appliedModel != .some(store.canvas.model) { applyModelChoice() }
    }

    // MARK: Generating screens

    /// A screen being written by the design's model, line by line.
    struct ScreenGeneration: Equatable {
        enum Phase: Equatable {
            case writing
            case finished
            case failed(String)
        }

        var screenID: TreeScreen.ID
        var description: String
        /// The leaves of the screen as the model last wrote it.
        var elementCount = 0
        var phase = Phase.writing
        /// True until the model starts writing its answer.
        var isThinking = true
        /// How many parts of what the model wrote couldn't be brought in: every diagnostic but a button's action,
        /// which Layer never runs. Said once the answer is complete.
        var leftOut = 0
        /// What is still wrong with what the model wrote after the fix and the layout, by kind, with the nodes it is
        /// said of. The person's own nodes on the screen are never in it.
        var unfixedIssues: [UnfixedIssue: [UUID]] = [:]
        /// How many nodes have an issue, as of the last update: said once the answer is complete.
        var unfixed: Int { UnfixedIssue.nodes(in: unfixedIssues) }
        /// What was left out and what is still wrong, in sentences (`UnfixedIssue.report`). Nil when there is neither.
        var report: String? { UnfixedIssue.report(leftOut: leftOut, unfixedIssues) }
    }

    /// The screen being generated, or the last one while its outcome is shown.
    private(set) var generation: ScreenGeneration?
    @ObservationIgnored private var generationTask: Task<Void, Never>?
    @ObservationIgnored private var generationDismissal: Task<Void, Never>?
    /// How long a finished generation's outcome is shown before it goes.
    @ObservationIgnored var generationOutcomePause: Duration = .seconds(4)

    var isGenerating: Bool { generation?.phase == .writing }

    /// Adds a new screen and has the design's model write it from `description`. Its
    /// elements appear as the model writes them; the whole screen is one undo step.
    ///
    /// The screen is a column, as the outline lays one out. Each update the model writes is
    /// merged by the generation's reconciler over the screen as it is now, laid out off the
    /// main actor, and committed as one change (`GenerationWriter`): a node keeps its id
    /// through every update, and what the person changes or adds meanwhile stays theirs.
    ///
    /// `name` is what to call the screen; without one it is named from the description.
    /// `device` is what it is a screen of; without one, the canvas's own device.
    ///
    /// `anchor` is a canvas point to put the screen at, where the pencil pointed for a
    /// spoken command; without one it goes where new screens always go.
    ///
    /// The screen is an undo step of its own (`DesignStore.Edit`), or, asked for by a spoken
    /// command, part of the command's: either way, what the person does while it is
    /// written is a step of its own, which the screen's never takes in or closes (G4).
    ///
    /// Returns the new screen's id. Nil, and nothing changes, when there is nothing to write
    /// or the store refuses the screen: on a device that can't be used, or with no room for
    /// it. A refusal asked for by hand says why (`screenNotice`); a spoken command says it
    /// itself. The last generation's outcome stays up until its own time. An update the
    /// store refuses later, at the 5,000 cap, is never counted: the model is stopped, what
    /// was written before stays, and the generation fails saying the design is full.
    @discardableResult
    func generateScreen(from description: String, named name: String? = nil, near anchor: CGPoint? = nil,
                        device: DeviceFrame? = nil) -> TreeScreen.ID? {
        let prompt = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isGenerating, !isClosed else { return nil }

        let device = device ?? store.canvas.sketchDevice
        // What the design says already, before the new screen joins it, so the new one's
        // words match. Nothing for an empty design.
        let board = store.tree.screens.isEmpty ? nil : SketchPrompt.describe(board: store.content)
        // Part of a spoken command's step, which waits for the screen; otherwise a step of its
        // own, even when asked for inside a one-off step that ends at once (review M-5).
        let joined = store.actingEdit.flatMap { $0 === store.heldEdit ? $0 : nil }
        let ownsEdit = joined == nil
        let edit = joined ?? store.beginEditOfItsOwn(by: .app)
        store.name(edit, String(localized: "Generate Screen"))
        let tokens = store.canvas.tokens
        // A command the pencil pointed at empty canvas for puts the screen where it pointed.
        let placement = DesignActions.placementForNewScreen(device, in: self, near: anchor)
        // An empty column, as the outline of nothing is: the model's lines fill it.
        let added = store.act(for: edit) {
            store.addScreen(TreeScreen(name: name ?? ScreenGenerator.name(for: prompt), origin: placement.origin,
                                       scale: placement.scale, deviceID: device == .iPhone ? nil : device.id,
                                       root: Outline.parse("", isComplete: true, tokens: tokens)))
        }
        // A design with no room for another screen, or a device that can't be used, refuses it:
        // there is nothing to write on, so the model isn't asked, and the step ends with nothing
        // in it.
        guard let screenID = added else {
            if ownsEdit {
                store.endEdit(edit)
                screenNotice = Self.whyNoScreen(on: device)
            }
            return nil
        }
        generationTask?.cancel()
        generationDismissal?.cancel()
        // Shown, not selected: a new screen comes in without selection handles round it.
        DesignActions.reveal(.screen(screenID), in: self, selecting: false)
        generation = ScreenGeneration(screenID: screenID, description: prompt)

        let request = ScreenGenerator.Request(description: prompt, board: board, choice: modelChoice, tokens: tokens)
        let stream = screenStream(request)
        // One writer for the whole generation, so that each key keeps its id through every update.
        let writer = GenerationWriter(screenID: screenID)
        #if DEBUG
        writer.beforeCommit = { [weak self] in self?.beforeGenerationCommit?() }
        #endif
        generationWasStopped = false
        generationTask = Task { [weak self] in
            // Whether the store refused an update, at the 5,000 cap or 32 deep: the generation ends saying so.
            var isRefused = false
            do {
                for try await update in stream {
                    guard let self else { return }
                    // The screen was taken away, by undo or by hand: there is nothing left to
                    // write on, but the generation still finishes, or it is stuck writing.
                    guard store.root(of: screenID) != nil else { break }
                    switch update {
                    case .startedWriting:
                        generation?.isThinking = false
                    case .screen(let root):
                        // Merged and laid out off the main actor; then one change, part of the
                        // generation's step. The commit alone is animated: `withAnimation` takes
                        // no asynchronous work, so this is `writer.write(_:to:in:)` with the
                        // animation round its commit. Nothing is written once the design closes.
                        let prepared = await writer.prepare(root, from: store)
                        var isCommitted = false
                        if let prepared, !isClosed {
                            withAnimation(.snappy(duration: 0.25)) {
                                isCommitted = store.act(for: edit) { writer.commit(prepared, to: store) }
                            }
                        }
                        generation?.isThinking = false
                        // What is said is what was written: an update the store refused counts nothing.
                        if let prepared, isCommitted {
                            generation?.elementCount = root.leafCount
                            generation?.unfixedIssues = prepared.unfixed
                        } else if prepared != nil, !isClosed, store.root(of: screenID) != nil {
                            isRefused = true
                        }
                    case .leftOut(let diagnostics):
                        generation?.leftOut = diagnostics.count { $0.reason != .actionNotRun }
                    }
                    // Every later update holds at least as much as the one refused: the model is stopped.
                    if isRefused { break }
                }
                self?.finishGeneration(error: isRefused ? NoRoomForTheScreen() : nil, edit: edit, ownsEdit: ownsEdit)
            } catch {
                self?.finishGeneration(error: error is CancellationError ? nil : error, edit: edit, ownsEdit: ownsEdit)
            }
        }
        return screenID
    }

    /// Why a generation ended early: the design had no room for what the model wrote (`designIsFull`).
    private struct NoRoomForTheScreen: LocalizedError {
        var errorDescription: String? { AppModel.designIsFull }
    }

    /// Stops the model; what it has written so far stays.
    func stopGenerating() {
        generationWasStopped = isGenerating
        generationTask?.cancel()
    }

    /// Whether the generation under way was stopped, rather than finished or failed.
    @ObservationIgnored private var generationWasStopped = false

    /// A screen taken away while it is being written, by undo or by hand, stops the model:
    /// a reasoning model can think for tens of seconds, a paid request, before it writes
    /// the line that would find the screen gone (G11).
    private func stopGeneratingForAScreenThatIsGone() {
        guard isGenerating, let generation, store.treeScreen(generation.screenID) == nil else { return }
        generationTask?.cancel()
    }

    /// Returns once the screen being generated has finished, failed or been stopped.
    func waitForGeneration() async {
        await generationTask?.value
    }

    /// Where a generated screen's updates come from. A test puts its own in.
    @ObservationIgnored var screenStream: (ScreenGenerator.Request) -> AsyncThrowingStream<ScreenGenerator.Update, any Error> = {
        ScreenGenerator.stream($0)
    }

    #if DEBUG
    /// Runs while a generated update, or a screen Build Screen rebuilds, waits for its commit, laid out but not yet
    /// written: a test edits the screen here, as the person might meanwhile.
    @ObservationIgnored var beforeGenerationCommit: (@MainActor () -> Void)?
    #endif

    /// Ends a generation, and the screen's undo step if it has one of its own (`ownsEdit`):
    /// that and nothing else, so a drag still under way goes on as its own step (G4).
    private func finishGeneration(error: (any Error)?, edit: DesignStore.Edit, ownsEdit: Bool) {
        generationTask = nil
        let wasStopped = generationWasStopped
        generationWasStopped = false
        defer { if ownsEdit { store.endEdit(edit) } }
        guard var finished = generation else { return }
        // Nothing is written to a design that has closed, and nothing is left to show.
        guard !isClosed else {
            generation = nil
            return
        }
        // A screen taken away while it was written has nothing to show either.
        guard let screen = store.treeScreen(finished.screenID) else {
            generation = nil
            return
        }
        // A screen nothing was written on isn't left behind, unless something was put on it
        // by hand meanwhile: it stays, with that on it (M1). An empty row, column or card isn't
        // something: what counts is what it holds.
        if finished.elementCount == 0, screen.root.leafCount == 0 {
            store.act(for: edit) { store.deleteScreen(finished.screenID) }
        }
        // Stopped before it wrote anything: there is nothing to say (G10).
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
        // Success says so briefly; a failure stays until it is dismissed.
        if finished.phase == .finished {
            generationDismissal = Task { [weak self] in
                try? await Task.sleep(for: self?.generationOutcomePause ?? .zero)
                guard !Task.isCancelled else { return }
                withAnimation(.smooth(duration: 0.3)) { self?.dismissGeneration() }
            }
        }
    }

    /// Clears a finished generation's outcome.
    func dismissGeneration() {
        guard !isGenerating else { return }
        generationDismissal?.cancel()
        generation = nil
    }

    /// The pencil bar of a narrow window was flicked aside or down. That puts it away and
    /// ends drawing, so nothing is left in the corner but what belongs there, and a
    /// finger goes back to selecting and panning. Draw in the tools menu brings it back.
    func pencilBarFlickedAway() {
        guard isCompactSizeClass, tool == .draw else { return }
        withAnimation(.smooth(duration: 0.3)) { tool = .select }
    }

    // MARK: Voice mode

    /// The call that is up in this design, if one is.
    private(set) var voice: VoiceCall?
    /// Why a call couldn't start or couldn't go on, to tell the person once.
    var voiceNotice: String?

    var isInVoiceCall: Bool { voice != nil }

    /// Whether the phone button is there to start a call with: in the free corner of a
    /// narrow window, with no call up already and no panel over that corner. Drawing and
    /// voice mode are one or the other: while Draw is on the pencil bar has the bottom of
    /// the window and the button is gone, as Draw is unavailable while a call is up.
    var offersVoiceMode: Bool {
        isCompactSizeClass && tool != .draw && !isInVoiceCall && !isLayersOpen && !isInspectorOpen
    }

    /// Starts a call: the phone button's action. A call with no model to act on what it
    /// hears would be no use, so one that can't be used is said so instead.
    func startVoiceCall() {
        guard voice == nil else { return }
        if case .unavailable(let reason) = modelChoice.sketchProvider.readiness() {
            voiceNotice = reason
            return
        }
        Task { await startVoiceCall(route: DictationRoute(), runner: VoiceAgent(model: self)) }
    }

    /// Lets one spoken command at a time act on the design, whichever call it came from.
    let voiceCommands = VoiceCommandGate()

    /// The line the design's phone calls are made on: the app's, so that one started in
    /// any window ends one up in another. A test gives its design a line of its own.
    @ObservationIgnored var phoneLine = PhoneLine.shared

    /// Said when a command reaches a design that has closed.
    static let closedProblem = "The design has closed."

    /// Stops the pencil listening, if it is: another call is taking the microphone.
    func stopPencilListening() {
        pencilVoiceIfMade?.stopListening()
    }

    /// Starts a call that hears through `route` and acts through `runner`. Returns once
    /// the call is listening, or has ended because it couldn't.
    func startVoiceCall(route: any VoiceRoute, runner: any VoiceCommandRunner) async {
        guard voice == nil else { return }
        // The pencil bar goes, and a finger pans and selects, for as long as the call is up.
        // That is a choice made: drawing put off by a narrow window no longer waits for a
        // wider one, or widening the window mid-call would bring the bar over the pill.
        tool = .select
        drawingWaitsForAWiderWindow = false
        // One microphone at a time, in every window: the phone call hears from now on. A
        // pencil command already sent still runs, in its turn.
        for design in OpenDesigns.shared.all where design !== self { design.stopPencilListening() }
        stopPencilListening()
        let call = VoiceCall(route: route, runner: runner, vocabulary: { [weak self] in self?.voiceVocabulary ?? [] }, line: phoneLine)
        call.gate = voiceCommands
        // What the agent is doing, tool by tool, is what the pill says while it works.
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

    /// Layer only listens while it is in front: a call ends when its window leaves the
    /// screen. The window's own scene says when that is. SwiftUI's scene phase can't be
    /// used for it: it reads as in the background while a window is being resized, and
    /// stays that way, though the window never left.
    func windowLeftTheScreen() {
        endVoiceCall()
        pencilVoiceIfMade?.stopListening()
    }

    /// Apple Pencil Pro's push-to-talk, made when first asked for. A test puts its own in.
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

    /// What a selected screen's field sends, and how each screen's change is getting on.
    /// Made when first asked for.
    var screenEditor: ScreenEditor {
        if let screenEditorIfMade { return screenEditorIfMade }
        let made = ScreenEditor(model: self)
        screenEditorIfMade = made
        return made
    }

    @ObservationIgnored private var screenEditorIfMade: ScreenEditor?

    /// Decides who has each of Apple Pencil Pro's squeezes in this window: a ruler,
    /// push-to-talk, or nobody. Made when first asked for.
    var squeezeRouter: SqueezeRouter {
        if let squeezeRouterIfMade { return squeezeRouterIfMade }
        let made = SqueezeRouter(model: self)
        squeezeRouterIfMade = made
        return made
    }

    @ObservationIgnored private var squeezeRouterIfMade: SqueezeRouter?

    /// Whether squeezing Apple Pencil Pro talks to the design: Squeeze to Talk, in
    /// Settings and the board's Magic Pen tab, on until turned off there. Off, the squeeze
    /// is the system's, as in any other app, except over a Format field or the zoom control,
    /// where it still scrubs unless the system's own setting turns squeezing off or gives it
    /// a shortcut (see `SqueezeRouter`), and whatever the pencil is listening to is let go
    /// of, unsent. Either place sets it for every open design at once.
    var squeezesToTalk: Bool {
        didSet {
            guard squeezesToTalk != oldValue else { return }
            if !squeezesToTalk { pencilVoiceIfMade?.squeezeToTalkTurnedOff() }
        }
    }

    /// Where the app keeps Squeeze to Talk. Without dots: it is watched by key, and a dot
    /// would make the key a path.
    static let squeezesToTalkKey = "squeezesToTalk"

    /// Reads Squeeze to Talk again, once it has been changed.
    func readSqueezesToTalk() {
        squeezesToTalk = settings.object(forKey: AppModel.squeezesToTalkKey) == nil || settings.bool(forKey: AppModel.squeezesToTalkKey)
    }

    /// Turns Squeeze to Talk on or off from the board's Magic Pen tab. It is the app's
    /// setting, the one in Settings too, so every open design follows it.
    func setSqueezesToTalk(_ on: Bool) {
        AppModel.setSqueezesToTalk(on, in: settings, designs: [self] + openDesigns().filter { $0 !== self })
    }

    /// Turns Squeeze to Talk on or off, in Settings or a board's Magic Pen tab, and has
    /// each of `designs` that keeps its settings in `settings` follow it at once. In the
    /// app that is every open design.
    static func setSqueezesToTalk(_ on: Bool, in settings: UserDefaults = AppSettings.defaults, designs: [AppModel] = OpenDesigns.shared.all) {
        settings.set(on, forKey: squeezesToTalkKey)
        for design in designs where design.settings === settings { design.readSqueezesToTalk() }
    }

    /// The designs open in the app's windows, which a setting of the app's reaches. A test says.
    @ObservationIgnored var openDesigns: @MainActor () -> [AppModel] = { OpenDesigns.shared.all }

    /// The words on the canvas, which are the ones most likely to be spoken and misheard:
    /// the names of the screens and what their leaves say, read from the tree.
    var voiceVocabulary: [String] {
        var seen: Set<String> = []
        let tree = store.tree
        let words = tree.screens.flatMap { [$0.name] + $0.root.leaves.map(\.content.text) } + tree.canvasLeaves.map(\.content.text)
        return words
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.count <= 60 && seen.insert($0).inserted }
            .prefix(100)
            .map { $0 }
    }

    // MARK: The file

    @ObservationIgnored private var renaming: Task<Void, Never>?
    /// A name the file couldn't be given, so that it isn't tried again and again.
    @ObservationIgnored private var refusedName: String?
    @ObservationIgnored private var previewRefresh: Task<Void, Never>?
    @ObservationIgnored private let fileLog = Logger(subsystem: "kahshin.Layer", category: "file")

    /// Set once the design has closed. Whatever was still under way then, a name being
    /// thought up or a picture due, is dropped rather than done to a file the document
    /// browser has already listed.
    @ObservationIgnored private(set) var isClosed = false

    /// Whether the design's canvas is inside `view`: the view of the controller that shows it.
    func isShown(in view: UIView) -> Bool {
        ink?.canvases.contains { $0.isDescendant(of: view) } == true
    }

    /// Gets a design ready to go back to the document browser: its picture as the board
    /// was left, its name decided, and its file given that name. Asked again while it is
    /// getting ready, by a second tap of the back button or by an action opening another
    /// design, it waits for that to finish rather than going on early, and says false, so
    /// that only the first asker dismisses the design.
    @discardableResult
    func prepareToClose() async -> Bool {
        if let closing {
            await closing.value
            return false
        }
        guard !isClosed else { return false }
        let getting = Task {
            refreshPreview()
            // A name still being thought up is settled now, from the design's own words.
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

    /// The design getting ready to close, once something has asked it to.
    @ObservationIgnored private var closing: Task<Void, Never>?

    /// Actions Siri and Shortcuts took on this design that their own undo can still take
    /// back. Each is taken out of their history once it can't be: see `TakenAction`.
    @ObservationIgnored var takenActions: [TakenAction] = []
    /// Said when Siri's undo of an action found nothing left to take back.
    var undoNotice: String?

    /// Said when a screen asked for by hand, generated or dropped from the library, can't be added: see
    /// `whyNoScreen(on:)`.
    var screenNotice: String?

    /// Said when a text, a sticky note, a picture or a thing from the library, asked for by hand, can't be added: the
    /// design holds as much as Layer keeps (`designIsFull`).
    var addNotice: String?

    /// Why the store refused a new screen of `device`: the device can't be used (`DeviceFrame.problems`), as a file can
    /// hold one of the design's own, or else the design holds as much as Layer keeps.
    static func whyNoScreen(on device: DeviceFrame) -> String {
        let problems = device.problems
        guard problems.isEmpty else { return "The device “\(device.name)” can't be used. \(problems.joined(separator: " "))" }
        return designIsFull
    }

    /// Why the store refused something new that it could otherwise take: the design is at Layer's limits.
    nonisolated static var designIsFull: String {
        "The design already holds as much as Layer keeps: \(TreeRules.maximumNodes.formatted()) things, nested at most \(TreeRules.maximumDepth) deep."
    }

    /// Takes out of Siri's history the actions everything of which has been changed since,
    /// so that Siri isn't left to undo one, do nothing, and say it did. Done as the app
    /// stops being active, which is when Siri can next be asked.
    func withdrawTakenActionsWithNothingLeft() {
        let content = store.content
        takenActions.removeAll { action in
            guard !action.canTakeBack(from: content) else { return false }
            action.withdraw()
            return true
        }
    }

    func close() {
        // Closed by the back button, then again as the canvas goes from the screen.
        guard !isClosed else { return }
        // Ink a pen or the eraser has changed and that is waiting for the tool to be put
        // down goes into the design now, while it can still be saved.
        ink?.flushPendingInk()
        drags?.endAny(model: self)
        // So is a turn the knob left live: its part of the step is its own, which the end
        // by hand below leaves open.
        endTurn()
        // A change made in the format panel moments ago is still an edit waiting for the
        // panel's pause to end it: it ends now, while the design can still be saved, with
        // whatever else is still under way.
        adjustmentEnd?.cancel()
        adjustmentEnd = nil
        adjustment = nil
        store.endAllEdits()
        // What was written without an undo step, or after the last save within an edit,
        // reaches the disk only if the system is told there is something to save.
        if document.hasChangesSinceSnapshot { store.markNeedsSaving() }
        isClosed = true
        // Siri's undo can't reach a closed design: it is given nothing to undo.
        for action in takenActions { action.withdraw() }
        takenActions.removeAll()
        voice?.end()
        // Listening stops. A pencil command already running isn't cancelled, but it ends at
        // its next tool call, since nothing more is done to a closed design.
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
        // A rename under way finishes: stopping it halfway would leave the file misnamed.
    }

    /// Keeps the board's name and its file's name the same, so that the document browser
    /// shows designs by name. A file renamed elsewhere, in Files for instance, names the
    /// board. A board that is named, by hand or by suggestion, names its file.
    @ObservationIgnored private var matched: (url: URL, title: String?)?

    private func matchNameAndFile() {
        guard let url = fileURL, renaming == nil, !isClosed else { return }
        // Most changes, a drag for instance, touch neither the name nor the file.
        if let matched, matched.url == url, matched.title == store.title { return }
        matched = (url, store.title)
        let onDisk = url.deletingPathExtension().lastPathComponent
        let known = document.current.fileName
        if known != onDisk {
            document.update { $0.fileName = onDisk }
            if known == nil, document.isNew {
                // A design made just now has the name the system gives new ones.
                DesignFileName.untitled = DesignFileName.withoutNumber(onDisk)
            } else if known != nil || (store.title == nil && !DesignFileName.isUntitled(onDisk)) {
                // Not the name it had when the app last looked, or a name somebody gave
                // the file before its board had one: it was renamed elsewhere, and the
                // board takes the name.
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
                // A folder that can't be written to, or a file some other service holds.
                // The board keeps its name; the file keeps its own.
                fileLog.error("Couldn't rename the design's file to match its board")
                refusedName = wanted
                return
            }
            let name = moved.deletingPathExtension().lastPathComponent
            document.update { $0.fileName = name }
            // The name was taken, so the file has a number on the end: the board takes it too.
            if name != wanted { store.numberTitle(name, for: title) }
            fileURL = moved
            matchNameAndFile()
        }
    }

    @ObservationIgnored private var fileCheck: Task<Void, Never>?
    /// Keeps aside the versions of the file other devices saved at the same time.
    @ObservationIgnored var keepConflictingVersions: @Sendable (URL) async -> [String] = { await CloudFile.keepConflictingVersions(of: $0) }

    /// Looks at where the design's file stands with iCloud, and settles any versions of
    /// it that other devices saved at the same time. Done when the design opens, when
    /// the app comes back to the screen, and whenever the system says the file changed.
    /// Whether the app is on the screen. Nothing is checked on a schedule while it isn't.
    @ObservationIgnored var isActive = true {
        didSet { if isActive, !oldValue { OpenDesigns.shared.activated(self) } }
    }
    /// How long to wait before looking again at a file that is still uploading. It doubles
    /// each time, up to a minute, and starts again from three seconds on any other check.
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
            // Said even by a check the next one cut short: settling can't be stopped part
            // way, and the next check finds the versions settled and has nothing to say.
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
            // While something has still to go up, keep looking, less often each time, and
            // not at all while the app is away: coming back checks again.
            guard state.isInFlux, isActive else { return }
            try? await Task.sleep(for: fileCheckDelay)
            guard !Task.isCancelled, isActive else { return }
            fileCheckDelay = min(fileCheckDelay * 2, .seconds(60))
            fileCheck = nil
            scheduleFileCheck()
        }
    }

    /// Waits, briefly, for the file to have been given the board's name. Done before a
    /// design closes: a file renamed after the document browser has listed it stays
    /// listed under its old name for a while.
    func settleFileName() async {
        let deadline = ContinuousClock.now + .seconds(2)
        while renaming != nil, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    @ObservationIgnored private var lastBoardChange = ContinuousClock.now
    @ObservationIgnored private var isPreviewStale = false

    /// The board changed: its picture for the document browser is redrawn once the board
    /// has been left alone for a while. Drawing it takes the main thread for a moment,
    /// which is not to happen while someone is drawing or dragging.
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
            // Changed while it was being drawn: wait for the next pause.
            if needsPreview { schedulePreview() }
        }
    }

    /// What the board's picture shows, its ink included, so that a board changed and
    /// changed back, or touched without changing, isn't drawn again.
    @ObservationIgnored private var previewedBoard: TreeContent?

    private var board: TreeContent { document.current.content }

    private var needsPreview: Bool {
        guard document.current.preview != nil else { return true }
        // Until a picture has been drawn here, the one the file came with stands until a change.
        guard let previewedBoard else { return isPreviewStale }
        return previewedBoard != board
    }

    /// A copy of the design as it is now, to share. The file on disk can be some seconds
    /// behind, since the system saves a while after each change. The ink still waiting
    /// for the pen to be put down is taken in and the board's picture drawn first; the
    /// copy is written on another thread, under the file's name, in a folder of its own in
    /// `temporary`, which the share menu takes away when its sheet closes (see `ShareItem`).
    /// Old copies whose sheet closed unheard are cleared first, and a copy that can't be
    /// written leaves nothing behind.
    func fileToShare(in temporary: URL = FileManager.default.temporaryDirectory) async throws -> URL {
        ink?.flushPendingInk()
        refreshPreview()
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

    /// Redraws the board's picture now. Done before a design closes or the app leaves the
    /// screen, so that the picture saved is of the board as it was left.
    func refreshPreview() {
        previewRefresh?.cancel()
        previewRefresh = nil
        guard needsPreview else { return }
        isPreviewStale = false
        previewedBoard = board
        let picture = BoardSnapshot.thumbnail(of: self)
        document.update { $0.preview = picture }
    }

    /// The app has gone to the background, and the system saves the design as it goes.
    /// The board's picture is drawn for it, and, written without an undo step, has to be
    /// announced to be saved. (Only drawn, not announced, when the app is merely inactive:
    /// Control Center or an alert over it.)
    func leavingTheScreen() {
        ink?.flushPendingInk()
        refreshPreview()
        withdrawTakenActionsWithNothingLeft()
        if document.hasChangesSinceSnapshot { store.markNeedsSaving() }
    }

    /// Redraws the board's picture while the board is left alone. Only its views are drawn
    /// on the main thread; the ink and the JPEG are done on another.
    private func refreshPreviewInBackground() async {
        guard needsPreview, !isClosed else { return }
        let shown = board
        isPreviewStale = false
        guard let parts = BoardSnapshot.thumbnailParts(of: self) else {
            previewedBoard = shown
            document.update { $0.preview = nil }
            return
        }
        let picture = await Task.detached(priority: .utility) { parts.thumbnail() }.value
        // Changed meanwhile: the next pause draws it again.
        guard !isClosed, !Task.isCancelled, board == shown else { return }
        previewedBoard = shown
        document.update { $0.preview = picture }
    }

    /// True while any sketch is waiting to be read or being read.
    var isBusy: Bool {
        !effects.isEmpty || !inFlight.isEmpty || !unreadGroups(zoom: viewport.scale).isEmpty
    }

    // MARK: Selection

    /// The one thing on a screen or the open canvas that is selected, where it is. Nil when several
    /// things are, or it is gone.
    var selectedNode: PlacedNode? {
        guard case .element(let ref) = selection else { return nil }
        return store.placed(ref)
    }

    /// The one screen that is selected. Nil when several things are, or it is gone.
    var selectedScreenID: TreeScreen.ID? {
        guard case .screen(let id) = selection, store.treeScreen(id) != nil else { return nil }
        return id
    }

    /// Everything selected, one thing at a time, in the design's own order.
    var selectedThings: [CanvasSelection] {
        let version = store.contentVersion
        if let kept = thingsKept, kept.version == version, kept.selection == selection { return kept.things }
        let things = store.things(in: selection)
        thingsKept = (selection, version, things)
        return things
    }

    /// `selectedThings` for the selection and design it was last worked out for: it is asked
    /// for by several views on every frame of a drag or a pan.
    @ObservationIgnored private var thingsKept: (selection: CanvasSelection?, version: Int, things: [CanvasSelection])?

    /// What is selected, each container standing for its leaves at any depth; back to front, once each.
    /// Hidden and locked ones included: what the Format panel styles, and what voice is told is selected.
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

    /// A tap that landed on the canvas itself rather than on an element's target: it picks
    /// the drawing, element or screen's name there, or, on a screen's empty area or empty
    /// canvas, clears the selection; see `pointTapped(at:picksAnyElement:)`.
    func canvasTapped(at viewPoint: CGPoint) {
        pointTapped(at: viewPoint, picksAnyElement: false)
    }

    /// A tap in the area that drags the selected element, at a point in the view: a selected
    /// drawing's box, or the selected element's with the palette up. It reaches what it would
    /// have reached with no area there: in Draw the canvas, as a finger's tap does when a
    /// finger doesn't draw; in Select whatever is drawn on top there, as the targets under
    /// the area would pick it. The area used to take the tap and do nothing (audit C12).
    func selectionAreaTapped(at viewPoint: CGPoint) {
        if tool == .draw {
            guard !fingerDraws else { return }
            canvasTapped(at: viewPoint)
        } else {
            pointTapped(at: viewPoint, picksAnyElement: true)
        }
    }

    /// The one rule for a tap at a point in the view that no element's target took.
    /// - Ink, or an element there, is picked: any element when `picksAnyElement`, and
    ///   otherwise a drawing, or any element with the palette up.
    /// - A screen's name strip, while names are shown, picks the screen, which adds it.
    /// - A screen's empty area clears the selection, or selects the screen when nothing is.
    ///   Tapped again quickly, after a tap selected the screen, it keeps the screen: that is
    ///   a double-tap, which never takes a thing out.
    /// - Empty canvas clears the selection.
    ///
    /// A tap that would clear but only just missed something selected does nothing.
    private func pointTapped(at viewPoint: CGPoint, picksAnyElement: Bool) {
        let point = viewport.canvasPoint(for: viewPoint)
        let target = hoverTarget(at: viewPoint)
        // With the palette up, a finger tap reaches the canvas for elements too: their own
        // handles stay out of the Pencil's way while it draws. A drawing has no handle
        // of its own until it is selected, so a tap on its ink always reaches here.
        if case .element(let ref)? = target, picksAnyElement || tool == .draw || store.node(ref.node)?.kind == .drawing {
            pick(target)
        } else if case .screen(let id)? = target, let frame = screenFrame(id), !frame.contains(point) {
            // `hoverTarget` gives the screen for its name strip as well as for itself.
            pick(.screen(id))
        } else if selection == nil, let screen = screenID(at: point) {
            pick(.screen(screen))
        } else if let screen = screenID(at: point), restingOnCanvas.isEmpty, isLiftOfRestedFinger(on: .screen(screen)) {
            // The finger that rested on the screen's empty area, lifting. What it rested
            // on was the screen, but the tap would reach `pick` as a clearing, which its
            // guard wouldn't know for the lift.
            rested = nil
        } else if let screen = screenID(at: point), isSecondTap(on: .screen(screen)) {
            // A double-tap on the screen's empty area, whose first tap selected the screen:
            // a double-tap never takes a thing out.
            pick(.screen(screen))
        } else if !isNearMiss(viewPoint) {
            pick(nil)
        }
    }

    /// A screen's frame on the canvas, as the tree has it. Nil when it is gone.
    private func screenFrame(_ id: TreeScreen.ID) -> CGRect? {
        let tree = store.tree
        return tree.screens.first { $0.id == id }.map { $0.canvasFrame(on: tree.device(of: $0)) }
    }

    /// The topmost screen covering a point on the canvas, as the tree has it.
    private func screenID(at point: CGPoint) -> TreeScreen.ID? {
        let tree = store.tree
        return tree.screens.last { $0.canvasFrame(on: tree.device(of: $0)).contains(point) }?.id
    }

    /// How far from a selected thing's outline, on either side, a tap that hits nothing
    /// only just missed it, in the view's points: on the glass, whatever the zoom.
    private static let nearMiss: CGFloat = 8

    /// Whether a point in the view is within `nearMiss` of the outline of something
    /// selected: a band along the edge, not the shape grown, so a tap well inside a selected
    /// screen's empty area isn't one. Selected drawings don't count: a tap inside a drawing's
    /// box reaches what lies under it (audit C12), and its ink is already picked with room
    /// to spare.
    private func isNearMiss(_ viewPoint: CGPoint) -> Bool {
        selectedThings.contains { thing in
            if case .element(let ref) = thing, store.node(ref.node)?.kind == .drawing { return false }
            guard let shape = store.canvasShape(of: thing).map(viewport.viewShape(for:)) else { return false }
            return Self.distance(from: viewPoint, toEdgeOf: shape) <= Self.nearMiss
        }
    }

    /// How far a point is from the edge of a turned box, from inside or out.
    private static func distance(from point: CGPoint, toEdgeOf shape: TurnedRect) -> CGFloat {
        // In the box's own unturned axes.
        let back = Rotation.rotate(point, about: shape.centre, by: -shape.degrees)
        let rect = shape.rect
        let outsideX = max(rect.minX - back.x, 0, back.x - rect.maxX)
        let outsideY = max(rect.minY - back.y, 0, back.y - rect.maxY)
        if outsideX > 0 || outsideY > 0 { return hypot(outsideX, outsideY) }
        return min(back.x - rect.minX, rect.maxX - back.x, back.y - rect.minY, rect.maxY - back.y)
    }

    /// A tap on the target of an element, a container or a screen's name, or on something among
    /// several selected, at a point in the view. Ink is drawn over every element and screen,
    /// so where a drawing's ink lies over the target the tap picks the drawing, as hover and
    /// a tap with the palette up do. On a container's target it is on the thing in it under
    /// the tap, at any depth, or on the container itself in a gap between them: both taps of a
    /// double-tap find the same one, and `pick` works out what it picks.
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

    /// The drawing whose ink is at a point in the view. It lies over everything else and
    /// takes a touch there, even where an element's target is under it.
    func inkTarget(at viewPoint: CGPoint) -> NodeRef? {
        drawing(at: viewport.canvasPoint(for: viewPoint))
    }

    // MARK: Selecting several things

    /// Where fingers are resting on the canvas, in the view's points, not counting one
    /// that has just lifted. Supplied by the ink canvas, which sees every touch.
    @ObservationIgnored var restingFingers: () -> [CGPoint] = { [] }
    /// What the finger that rested during the last tap was on, so that its own lifting
    /// isn't taken for a tap; and when it lifted, once that is known.
    @ObservationIgnored private var rested: (on: CanvasSelection?, lifted: ContinuousClock.Instant?)?

    /// The time now, which tells a double-tap's second tap from a tap of its own. A test
    /// sets a clock of its own.
    @ObservationIgnored var now: () -> ContinuousClock.Instant = { .now }
    /// How soon after a tap lifts a second on the same thing must land to make a double-tap: the system's
    /// double-tap interval the spec names, which iPadOS gives no public value for (L4). It is UIKit's own,
    /// `UITapGestureRecognizer`'s maximum interval between successive taps, 0.35 s on iPadOS 27, and it is timed
    /// as UIKit times it, from the one lifting to the other landing (`isSecondTap(on:)`).
    static let doubleTapInterval: Duration = .milliseconds(350)
    /// The finger touch the canvas saw lift last: when it landed and when it lifted. A tap's own, while the tap is
    /// handled just after it lifts (`liftToHandling`): its landing is what a double-tap's second tap is timed to.
    /// Supplied by the ink canvas, which sees every finger. Nil where nothing is, as in a test.
    @ObservationIgnored var lastFingerTouch: () -> (landed: ContinuousClock.Instant, lifted: ContinuousClock.Instant)? = { nil }
    /// The longest after a finger lifts that its tap is handled, for the finger to be taken as the tap's own. A tap is
    /// handled within a frame or two of its lifting (6–17 ms measured); a finger that lifted longer before is another
    /// touch's, such as a control's tapped while the Pencil taps a thing, which a Pencil or pointer tap, whose touch the
    /// canvas doesn't see, mustn't be timed to.
    static let liftToHandling: Duration = .milliseconds(100)
    /// The longest a press can be held and still be a tap of a double-tap: UIKit's own, `UITapGestureRecognizer`'s
    /// maximum single tap duration, 0.75 s on iPadOS 27.
    static let longestTap: Duration = .milliseconds(750)
    /// The last tap that picked a thing: what it was on (a thing in a group, or a group's
    /// gap, before `pickTarget`), when, and the selection before and after it. A second tap
    /// on the same thing soon after, with nothing else changed meanwhile, is a double-tap.
    @ObservationIgnored private var lastTap: (thing: CanvasSelection, at: ContinuousClock.Instant, before: CanvasSelection?, after: CanvasSelection?)?

    /// Every container that holds something selected, at any depth: those that have been gone
    /// into. A tap picks what is inside them, one level at a time, and what they hold has
    /// targets of its own in place of theirs. Read from the index (`groups(holding:)`).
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

    /// What a tap on a thing picks as things are selected now: for something in a group,
    /// its outermost group that hasn't been gone into, or itself once all of them have; for
    /// anything else, itself. A tap, a drag and hover all go by it.
    func pickTarget(_ thing: CanvasSelection) -> CanvasSelection {
        guard case .element(let ref) = thing else { return thing }
        return .element(store.pickTarget(for: ref, entered: enteredGroups))
    }

    /// A tap picked something, or nothing when it landed on empty space, which clears the
    /// selection. What it picks is worked out by `pickTarget(_:)`: a thing in a group picks
    /// its outermost group first. That is added to what is selected, or taken out if it was:
    /// see `selection(afterTapOn:from:)`. With another finger resting on the canvas, as in
    /// Freeform, what a tap where the resting finger is would pick is selected with it.
    ///
    /// The first tap acts at once. A second on the same thing, soon after, is a double-tap,
    /// which goes one level in: see `selection(afterDoubleTapOn:from:)`. Each quick tap after
    /// that goes one level further in again.
    func pick(_ thing: CanvasSelection?) {
        let finger = restingOnCanvas.first
        var held: CanvasSelection?
        if let finger {
            held = hoverTarget(at: finger).map(pickTarget(_:))
            // A finger resting on a screen while its elements are tapped is only holding the
            // selection open: the screen isn't picked along with what is on it.
            if case .screen(let id) = held, case .element(let ref) = thing, ref.host == .screen(id) { held = nil }
            rested = (held, nil)
        } else {
            // Told by what a tap there picks, as what the finger held was.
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
            // Read against what it made, a quick tap after it goes one level further in.
            lastTap = (thing, time, made, made)
            selectByTap(made)
            return
        }
        let target = pickTarget(thing)
        var seeded = selection
        if finger != nil {
            guard target != held else { return }
            // Resting on something that isn't selected starts again from it.
            if let held, seeded?.things.contains(held) != true { seeded = held }
        }
        let made = selection(afterTapOn: target, from: seeded)
        // What the tap started from, the thing a resting finger holds included.
        lastTap = (thing, time, seeded, made)
        selectByTap(made)
    }

    /// Whether a tap on a thing is the second of a double-tap: the last tap was on the same
    /// thing, the selection is as it left it, and this one landed soon after that one lifted.
    /// A tap is handled as it lifts, so it is timed to where the canvas saw its finger land,
    /// as UIKit times its own double tap: timed to its lifting, the second press's own length
    /// counted against it, and two quick presses the system would take for a double-tap
    /// weren't one. As in UIKit, a press held past the longest tap is no second tap.
    ///
    /// The finger is the tap's own only when it lifted just now (`liftToHandling`) and
    /// landed after the last tap. A tap with no such finger, a Pencil's or a pointer's, which
    /// the canvas doesn't see, is timed to now, as it lifts, as every tap was before.
    private func isSecondTap(on thing: CanvasSelection) -> Bool {
        guard let lastTap, lastTap.thing == thing, lastTap.after == selection else { return false }
        let time = now()
        guard let finger = lastFingerTouch(), time - finger.lifted < Self.liftToHandling, finger.landed > lastTap.at else {
            return time - lastTap.at < Self.doubleTapInterval
        }
        return finger.landed - lastTap.at < Self.doubleTapInterval && finger.lifted - finger.landed <= Self.longestTap
    }

    /// What a tap on one thing makes of a selection: the one rule for a tap, wherever it
    /// lands.
    /// - With nothing selected, the thing is selected.
    /// - A selected thing is taken out.
    /// - A thing on a selected screen, or in a selected group, takes the screen's or the
    ///   group's place: the same as going one level in.
    /// - Anything else is added. A group added folds in the things selected inside it, at any
    ///   depth (F5), so that nothing selected holds a group and its own member. A screen added
    ///   folds in its selected elements too, but not here: `CanvasSelection(_:)` leaves out
    ///   an element whose screen is in the selection.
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

    /// A row in the Layers panel was tapped: the thing is added to the selection, taken out, or
    /// replaces the screen or group that holds it, by the one rule for a tap, on exactly that
    /// thing (no outermost group, no double-tap). The palette is put away.
    func pickInList(_ thing: CanvasSelection) {
        tool = .select
        selection = selection(afterTapOn: thing, from: selection)
    }

    /// What a double-tap on a thing makes of the selection as it was before its first tap:
    /// one level in from what that first tap picked from there, and never less than that
    /// selection.
    /// - A thing on a selected screen takes the screen's place with what a tap picks on it:
    ///   its outermost group, or itself.
    /// - Otherwise the double-tap picks one level in from what a tap would have: the group
    ///   just inside it on the way to the thing, or the thing itself. A selected group
    ///   holding that takes its place; otherwise it is added.
    /// - What is selected already stays selected: a double-tap never takes a thing out.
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

    /// A tap changed the selection this many times: each change plays a selection tick.
    private(set) var tapSelectionChanges = 0

    /// Selects what a tap made of the selection, with a tick if it changed.
    private func selectByTap(_ new: CanvasSelection?) {
        guard new != selection else { return }
        selection = new
        tapSelectionChanges += 1
    }

    /// Where fingers are resting on the canvas itself, in the view's points: not on a panel
    /// or popover over it.
    private var restingOnCanvas: [CGPoint] {
        restingFingers().filter { finger in !chromeFrames.values.contains { $0.contains(finger) } }
    }

    /// Whether a tap on a thing, or on nothing, made with no finger resting, is only the
    /// finger that rested lifting: lifting, it reaches whatever it was on as a tap.
    private func isLiftOfRestedFinger(on thing: CanvasSelection?) -> Bool {
        guard let rested, rested.on == thing else { return false }
        return rested.lifted.map { ContinuousClock.now - $0 < .milliseconds(400) } ?? true
    }

    /// The last finger resting on the canvas has lifted.
    func fingersLifted() {
        rested?.lifted = .now
    }

    /// Selects what a loop drawn on the canvas goes round, in canvas points, and lets go
    /// of everything else.
    func select(enclosedBy loop: [CGPoint]) {
        selection = CanvasSelection(store.things(enclosedBy: loop))
    }

    /// The loop or box being drawn round things, while it is being drawn.
    private(set) var sweep: Sweep?

    /// The lasso has drawn this much of its loop, in the view's points. Nothing is
    /// picked until it is finished.
    func lassoDrawn(_ points: [CGPoint]) {
        sweep = .lasso(points)
    }

    /// A box is being dragged out between two corners, in the view's points. What it
    /// holds is selected as it grows.
    func boxDragged(from start: CGPoint, to end: CGPoint) {
        let box = Sweep.box(from: start, to: end)
        sweep = box
        let picked = CanvasSelection(store.things(enclosedBy: box.loop.map(viewport.canvasPoint(for:))))
        if selection != picked { selection = picked }
    }

    /// The loop or box is finished. A lasso's loop selects what it went round.
    func sweepEnded() {
        if case .lasso(let points) = sweep {
            select(enclosedBy: points.map(viewport.canvasPoint(for:)))
        }
        sweep = nil
    }

    /// The loop or box was given up, as when a second finger turns it into a pinch.
    func sweepCancelled() {
        sweep = nil
    }

    /// Lets go of one thing, leaving the rest of what is selected.
    func deselect(_ thing: CanvasSelection) {
        guard let selection, selection.contains(thing) else { return }
        self.selection = selection.removing(thing)
    }

    /// Gives every element selected to whatever it now lies on, after a drag. Several
    /// things being turned go on turning about the same pivot: an element given to another
    /// host is still the same thing, though the selection now names it differently.
    func rehostSelection() {
        guard let selection else { return }
        let session = turnSession.flatMap { $0.selection == selection && $0.matches(store) ? $0 : nil }
        // Moved to its new host, an element drops out of the selection until it is named again.
        isRehosting = true
        defer { isRehosting = false }
        let rehosted = store.rehost(selection)
        self.selection = rehosted
        // The new selection let go of the session as it was set; it is the same one.
        if let session, let rehosted { turnSession = session.rehosted(as: rehosted, in: store) }
    }

    /// Gives things a drag moved to whatever they now lie on, as the drag ends some way other
    /// than its finger lifting: SwiftUI cancelled it, the tool changed, a twist cut it short
    /// (see `CanvasDrags`). The selection goes on naming those of them it named, wherever they
    /// now are, and a turn of them under way goes on: they are still the same things.
    ///
    /// `land` lands each instead, when the drag knows better where it goes: one thing let go
    /// over a row's insertion line, say. Each is named afresh from the index (`ref(of:)`),
    /// wherever it went.
    func rehost(_ things: [CanvasSelection], landing land: ((NodeRef) -> Void)? = nil) {
        let selected = selection
        let session = turnSession.flatMap { $0.selection == selected && $0.matches(store) ? $0 : nil }
        // Moved to its new host, an element drops out of the selection until it is named again.
        isRehosting = true
        defer { isRehosting = false }
        var renamed: [CanvasSelection: CanvasSelection] = [:]
        // In the design's order, back to front: each lands on top of its new host's things, so
        // landed in any other order they would be stacked differently there (review I1).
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
        // The new selection let go of the session as it was set; it is the same one.
        if let session, let rehosted { turnSession = session.rehosted(as: rehosted, in: store) }
        if case .element(let ref, let degrees, let own)? = turnStart, case .element(let now)? = renamed[.element(ref)] {
            turnStart = .element(now, degrees: degrees, own: own)
        }
    }

    /// True while `rehostSelection()` or `rehost(_:)` names what is selected afresh.
    @ObservationIgnored private var isRehosting = false

    /// The drawing with ink at a canvas point.
    private func drawing(at point: CGPoint) -> NodeRef? {
        ink?.drawing(at: point, tolerance: 14 / viewport.scale).map { .init(host: .canvas, node: $0) }
    }

    /// What Apple Pencil is hovering over: on the canvas, or in the layers list. It is
    /// outlined softly, short of being selected.
    var hovered: CanvasSelection?
    /// True while the hover comes from the layers list rather than the canvas.
    var isHoveringList = false

    /// The topmost element or screen at a point in the view, for hover, and for a tap or a
    /// resting finger that reaches the model. Only what is drawn there: a hidden thing is
    /// looked through, as is a screen's name strip while names aren't shown. Each screen's
    /// things, and the open canvas's, are looked at as their targets lie (`TreeTargets`): a
    /// container that hasn't been gone into is hit anywhere in its box, giving the thing in it
    /// there, at any depth, or the container itself in a gap between them; `pickTarget(_:)`
    /// makes either what a tap picks. Read from the tree.
    ///
    /// `skippingDrawings` looks through ink to what is beneath, for voice, which can't
    /// change a drawing. A container's gap, a card's padding among them, is still the
    /// container: voice sees containers (plan 6, call 7).
    func hoverTarget(at viewPoint: CGPoint, skippingDrawings: Bool = false) -> CanvasSelection? {
        let point = viewport.canvasPoint(for: viewPoint)
        // Ink lies over everything else, and is picked by its strokes, not the box round them.
        // A hidden drawing's ink isn't on the canvas.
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

    /// The topmost of one host's targets, given back to front, that holds a canvas point: see
    /// `hoverTarget(at:skippingDrawings:)`.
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

    /// Where something is, in the view's own points: for a turned element, the box round
    /// its turned shape.
    func viewRect(of target: CanvasSelection) -> CGRect? {
        store.canvasFrame(of: target).map(viewport.viewRect(for:))
    }

    /// Whether what is selected is locked in place: all of it, when it is several things.
    var isSelectionLocked: Bool {
        selection.map(store.isLocked) ?? false
    }

    /// Locks or unlocks what is selected. Unlocking unlocks the locked groups above it too, in
    /// the same step: a thing locked only by its group would otherwise stay locked, and the
    /// button would do nothing (conflict D). A Layers row's toggle changes only its own flag.
    func setSelectionLocked(_ locked: Bool) {
        guard let selection else { return }
        if locked {
            store.setLocked(true, selection)
        } else {
            store.unlock(selection)
        }
    }

    var canDuplicateSelection: Bool { selection != nil }

    /// Whatever can be selected can be locked: elements, drawings among them, and screens.
    var canLockSelection: Bool { selection != nil }

    /// Copies what is selected and selects the copy, or the copies. A screen's tab bar isn't copied there: its copy would
    /// join it at once and be gone (plan 4, call 18). Alone, it stays selected and why is said, as when a second one is
    /// asked for; among other things, they are copied without it, and why is said.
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

    /// Brings what is selected to the front or forward, or sends it backward or to the
    /// back: one thing, or several as one block among their siblings. See
    /// `DesignStore.arrange(_ selection:_:)`.
    func arrangeSelection(_ arrangement: DesignStore.Arrangement) {
        guard let selection else { return }
        store.arrange(selection, arrangement)
    }

    /// Whether arranging what is selected would change the order of anything.
    func canArrangeSelection(_ arrangement: DesignStore.Arrangement) -> Bool {
        selection.map { store.canArrange($0, arrangement) } ?? false
    }

    /// Puts what is selected in a new group and selects the group: Group as a group (`groupSelection(as:)`).
    func groupSelection() {
        groupSelection(as: .group)
    }

    /// Whether Group would make a group of what is selected (L7): `canGroupSelection(as: .group)`.
    var canGroupSelection: Bool {
        canGroupSelection(as: .group)
    }

    /// Whether the things selected are on more than one screen, or on a screen and the open
    /// canvas: why Group is off, when it is. Read from the index.
    var groupSelectionSpansHosts: Bool {
        Set(selectedThings.compactMap { thing -> NodeRef.Host? in
            if case .element(let ref) = thing { ref.host } else { nil }
        }).count > 1
    }

    /// Takes the selected group apart and selects its members: see `DesignStore.ungroup(_:)`.
    func ungroupSelection() {
        guard canUngroupSelection, case .element(let ref) = selection, let members = store.ungroup(ref) else { return }
        selection = members
    }

    /// Whether one container is selected, a group, card, row, column, grid or overlay, and it isn't locked, by itself or
    /// by one above it. Read from the tree.
    var canUngroupSelection: Bool {
        guard let selected = selectedNode else { return false }
        return selected.node.isContainer && !selected.isLocked
    }

    /// Whether there are things enough to space evenly: it takes three to have a gap to even out (`lineUpSelection(_:)`).
    var canDistributeSelection: Bool {
        (selection?.things.count ?? 0) >= 3 && !isSelectionLocked
    }

    func toggleLockOfSelection() {
        setSelectionLocked(!isSelectionLocked)
    }

    /// Hides or shows a thing, or a container with everything in it, by its own flag. Hiding
    /// one lets go of it, and of anything selected inside it, at any depth, since none of it
    /// can be touched: found through the index.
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

    /// Locks a thing, or unlocks it, which also unlocks the locked containers above it, so that
    /// a thing locked only by its container, which offers Unlock, is unlocked and never locked.
    func toggleLock(_ ref: NodeRef) {
        guard let placed = store.placed(ref) else { return }
        if placed.isLocked {
            store.unlock(.element(ref))
        } else {
            store.update(ref.node) { $0.isLocked = true }
        }
    }

    /// Where what is selected is, in the view's own points: for a turned element, the box
    /// round its turned shape; for several things, the box round the outline they turn
    /// within, which covers them all. When it can turn, the knob's touch target is
    /// included, so that the popover, which places itself against this, never covers the knob.
    var selectionViewRect: CGRect? {
        let area: CGRect?
        switch selection {
        case .element, .several:
            area = selectionShape.map { viewport.viewShape(for: $0).bounds }
        case .screen:
            // Read from the tree: the popover places itself against this on every frame of a screen's drag.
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

    // MARK: Turning

    /// Whether what is selected can be turned: something is, no screen is among it, and
    /// at least one thing of it isn't locked, by itself or by a container above it (F4). Read
    /// from the tree.
    var canTurnSelection: Bool {
        var hasUnlocked = false
        for thing in selectedThings {
            // Screens never turn.
            guard case .element(let ref) = thing else { return false }
            if let placed = store.placed(ref), !placed.isLocked { hasUnlocked = true }
        }
        return hasUnlocked
    }

    /// True from `beginTurn()` to `endTurn()`, while the knob or two fingers turn the selection.
    private(set) var isTurning = false
    /// The angle a turn has snapped to, while it is held there; nil between the 45s. A
    /// tick plays as it snaps. Nil, too, while it is held at the mark it started on, until
    /// it has left it: taking hold of an upright element is no snap.
    private(set) var snappedTurn: Double?
    /// The mark the turn under way started on, until it leaves it.
    @ObservationIgnored private var startMark: Double?

    /// What the turn under way turns, and how far it was turned when the turn began.
    private enum TurnStart {
        /// One thing, its angle on the canvas, and its own angle with that of what held it: put
        /// back as it was if the turn comes back round to where it began.
        case element(NodeRef, degrees: Double, own: DesignStore.OwnAngle?)
        /// Several things, and how far their session had turned them.
        case several(turned: Double)
    }
    @ObservationIgnored private var turnStart: TurnStart?
    /// The design as a turn of one thing began, and its version as the turn's own last change left it, while nothing
    /// but the turn has changed it: what the turn puts back when it comes back round to where it began. Nil once
    /// anything else has changed the design, and for several things, whose session puts back each one's start.
    @ObservationIgnored private var turnBegan: (tree: TreeContent, version: Int)?
    /// Several things selected, as their last turn or move left them: see `severalTurn`.
    @ObservationIgnored private var turnSession: TurnSession?
    /// That session as it was when the drag moving them began, if it held then.
    @ObservationIgnored private var moveStart: TurnSession?

    /// The one thing selected, unless it is locked, by itself or by a container above it: what a
    /// turn turns, about its own middle. A container turns as one rigid piece, everything in it
    /// going round with it: only its angle changes. Read from the tree.
    private var turnableNode: PlacedNode? {
        guard let selected = selectedNode, !selected.isLocked else { return nil }
        return selected
    }

    /// Turns one thing to `degrees` on the canvas, about its own middle, as one change: only its
    /// angle is written, less the angles of what holds it (`DesignStore.setCanvasAngles`). Given
    /// `start`, it takes back the own angle it had then, exactly.
    private func setCanvasAngle(of placed: PlacedNode, to degrees: Double, puttingBack start: DesignStore.OwnAngle? = nil) {
        store.setCanvasAngles([placed.ref.node: degrees], puttingBack: start.map { [placed.ref.node: $0] } ?? [:])
    }

    /// What turns several things selected: the session kept from their last turn or move,
    /// while it is for what is selected and each of them is as it left them; otherwise one
    /// formed from where they are now. Reading it keeps nothing. Nil unless several things
    /// are selected, or when a screen is among them.
    private var severalTurn: TurnSession? {
        guard let selection, selection.isSeveral else { return nil }
        if let turnSession, turnSession.selection == selection, turnSession.matches(store) { return turnSession }
        // Formed once for the selection and design as they are, not for each read.
        let version = store.contentVersion
        if let kept = formedTurn, kept.version == version, kept.selection == selection { return kept.session }
        let session = TurnSession.form(for: selection, in: store)
        formedTurn = (selection, version, session)
        return session
    }

    /// The session `severalTurn` last formed, and what it was formed for.
    @ObservationIgnored private var formedTurn: (selection: CanvasSelection, version: Int, session: TurnSession?)?

    /// Starts turning what is selected. Everything until `endTurn()` undoes as one step.
    /// Returns whether a turn began: none does while another is under way, or when what
    /// is selected can't turn.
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
        // The turn's own step: a drag, a command or a screen being generated that is under
        // way, or that begins or ends meanwhile, has its own, and neither ends the other.
        // A drag the turn cuts short goes on as the turn, one step with it.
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

    /// Turns what is selected `degrees` clockwise from the angle it had when the turn
    /// began: the whole turn so far, not the latest step of it. With `snaps`, an angle
    /// close to a multiple of 45° goes to it. Returns whether it did. Several things turn
    /// as one about their pivot, and it is their outline's angle that snaps.
    @discardableResult
    func turnSelection(by degrees: Double, snaps: Bool) -> Bool {
        let snapped: Double?
        switch turnStart {
        case .element(let ref, let start, let own)?:
            guard selection == .element(ref), let placed = store.placed(ref) else { return false }
            let (angle, isSnapped) = snaps ? Rotation.snapped(start + degrees) : (Rotation.normalized(start + degrees), false)
            // Back where it began, it takes back its own angle as it was: worked out again, it could
            // differ in its last bit, and the turn, changing nothing to the eye, would be a step. With
            // nothing but the turn having changed the design since it began, the design is put back as it
            // was: a turned group sized to fit, fitted round it on the way and back through its own turn,
            // could differ in its last bits too (final review A2-M3).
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
        case .several(let start)?:
            // Changed by something else meanwhile, they are left as that left them.
            guard var session = turnSession, session.selection == selection, session.matches(store) else { return false }
            var turned = Rotation.normalized(start + degrees)
            let (angle, isSnapped) = snaps ? Rotation.snapped(session.outline.degrees + turned) : (0, false)
            if isSnapped { turned = Rotation.normalized(angle - session.outline.degrees) }
            store.act(for: turnEdit) { turn(&session, to: turned) }
            snapped = isSnapped ? angle : nil
        case nil:
            return false
        }
        // Held at the mark it started on, it hasn't snapped to it: no tick until it has left.
        var shown = snapped
        if let mark = startMark {
            if snapped == mark { shown = nil } else { startMark = nil }
        }
        if snappedTurn != shown { snappedTurn = shown }
        return snapped != nil
    }

    /// Ends the turn and its own step, and nothing else under way. Does nothing when no
    /// turn began.
    func endTurn() {
        guard isTurning else { return }
        turnStart = nil
        turnBegan = nil
        isTurning = false
        isTwisting = false
        // A drag still under way, another finger's, is still adjusting the selection (C9).
        isAdjusting = drags?.isDragging ?? false
        snappedTurn = nil
        startMark = nil
        if let turnEdit { store.endEdit(turnEdit) }
        turnEdit = nil
    }

    /// The turn under way's own step.
    @ObservationIgnored private var turnEdit: DesignStore.Edit?

    // MARK: Twisting with two fingers

    /// True from `beginTwist()` until its turn ends: two fingers are turning what is
    /// selected. A drag either of them makes meanwhile is left alone (see `CanvasDrags`).
    @ObservationIgnored private(set) var isTwisting = false

    /// Two fingers on the selection have turned before they pinched: their turn begins. A
    /// drag the first finger was already making is ended after the turn has begun, so that
    /// its move so far is part of the turn's step, and the rest of it is left alone.
    /// Returns whether the turn began: not while another, the knob's, is under way, nor
    /// when what is selected can't turn.
    @discardableResult
    func beginTwist() -> Bool {
        guard beginTurn(cuttingDragShort: true) else { return false }
        isTwisting = true
        drags?.endAny(model: self)
        return true
    }

    /// Turns what is selected as far as the two fingers have turned since they landed,
    /// snapping to the 45s. Only a turn the twist began.
    func twist(by degrees: Double) {
        guard isTwisting else { return }
        turnSelection(by: degrees, snaps: true)
    }

    /// A finger lifted, or the twist was cancelled: its turn ends. A turn the twist didn't
    /// begin is left alone.
    func endTwist() {
        guard isTwisting else { return }
        endTurn()
    }

    /// Whether a point in the view is on what is selected, for a finger that would twist
    /// it: within 8 points of its turned shape, so that a finger landing just off its edge
    /// counts, and not on a control floating over it.
    func isOnSelection(_ viewPoint: CGPoint) -> Bool {
        guard let canvas = selectionShape, !chromeFrames.values.contains(where: { $0.contains(viewPoint) }) else { return false }
        let shape = viewport.viewShape(for: canvas)
        return TurnedRect(rect: shape.rect.insetBy(dx: -8, dy: -8), degrees: shape.degrees).contains(viewPoint)
    }

    /// Turns what is selected `degrees` clockwise in one step, without snapping.
    func rotateSelection(by degrees: Double) {
        if let turnable = turnableNode {
            setCanvasAngle(of: turnable, to: turnable.degrees + degrees)
        } else if canTurnSelection, var session = severalTurn {
            turn(&session, to: Rotation.normalized(session.turned + degrees))
        }
    }

    /// Stands what is selected upright again, in one step. Several things go back exactly
    /// to where they were, and to the angles they had, when they were selected. A container is
    /// turned about its middle until it is upright, everything in it going round with it.
    func resetSelectionTurn() {
        if let turnable = turnableNode {
            setCanvasAngle(of: turnable, to: 0)
        } else if canTurnSelection, var session = severalTurn {
            turn(&session, to: 0)
        }
    }

    /// VoiceOver's "Reset rotation": the knob's double tap, except for several things not
    /// turned together since they were selected, where that has nothing to put back. Each of
    /// them is then stood upright about its own centre, in one step, as the Rotation field
    /// set to 0 does: an action that did nothing would read as broken.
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

    /// The Format panel's Rotation for several things: each of `refs` that isn't locked, by
    /// itself or by a container above it, turned to `degrees` on its own pivot, in the panel's own
    /// edit. A container among them turns as one piece about its middle.
    func setAngle(of refs: [NodeRef], to degrees: Double) {
        adjusting { turnEach(refs.filter { !store.isLocked(.element($0)) }, to: degrees) }
    }

    /// The Format panel's Rotation for a container, a group, card, row, column, grid or overlay:
    /// turns it as one piece about its middle, everything in it going round with it, to `degrees`
    /// on the canvas, in the panel's own edit. Only while it is still the one thing selected, as a
    /// turn goes by the selection: a field set once the selection has moved on changes nothing (M5).
    func setGroupRotation(_ ref: NodeRef, to degrees: Double) {
        guard selection == .element(ref), let container = store.placed(ref), container.node.isContainer else { return }
        adjusting { rotateSelection(by: degrees - container.degrees) }
    }

    /// The Format panel's X, Y, W and H for a container, a group, card, row, column, grid or
    /// overlay: the one way its fields change it (D3), in the panel's own edit. The store's
    /// `setBox(of:x:y:width:height:)`, which voice's `moveElement` calls too, says what each does.
    func setGroupBox(_ ref: NodeRef, x: CGFloat? = nil, y: CGFloat? = nil, width: CGFloat? = nil, height: CGFloat? = nil) {
        adjusting { store.setBox(of: ref, x: x, y: y, width: width, height: height) }
    }

    /// Turns each of `refs` to `degrees` on the canvas, in one step, each about its own middle:
    /// a container as one piece, everything in it going round with it, as one selected alone
    /// turns, and a laid-out child in place. Only their angles are written.
    private func turnEach(_ refs: [NodeRef], to degrees: Double) {
        var angles: [UUID: Double] = [:]
        for ref in refs where store.placed(ref) != nil { angles[ref.node] = degrees }
        store.setCanvasAngles(angles)
    }

    /// Puts several things where their session turned `degrees` places them, as one change,
    /// and keeps the session. Each is written through its parent's inverse transform; a
    /// container goes round as one piece, and what is in it with it. Come back round to where
    /// the session formed, each is put back exactly as it was.
    private func turn(_ session: inout TurnSession, to degrees: Double) {
        session.turned = degrees
        store.setCanvasPoses(session.placed(turnedBy: degrees), puttingBack: session.startsPutBack(turnedBy: degrees))
        session.expect(store)
        turnSession = session
    }

    /// How far what is selected is turned, for the readout beside the knob: one thing's
    /// angle on the canvas, or how far several things have turned since they were selected.
    var selectionTurn: Double? {
        if case .several = selection { return severalTurn.map { Rotation.normalized($0.turned) } }
        return selectedNode?.degrees
    }

    /// The shape of what is selected, in canvas points, turned as it is. For several
    /// things, the outline they turn within (`TurnSession.shape`), which goes round rigidly
    /// with them; with a screen among several, the upright box round them all.
    var selectionShape: TurnedRect? {
        guard let selection else { return nil }
        guard selection.isSeveral else { return store.canvasShape(of: selection) }
        if let session = severalTurn { return session.shape }
        return store.canvasFrame(of: selection).map { TurnedRect(rect: $0, degrees: 0) }
    }

    /// How far the knob hangs below the selection's bottom edge, to its centre, in the
    /// view's points: the same reach at any zoom.
    static let knobStem: CGFloat = 28
    /// The size of the knob's touch target, in the view's points.
    static let knobTarget: CGFloat = 44

    /// Where the knob is in the view: below the middle of the selection's bottom edge, in
    /// its own axes, so that it goes round as the selection turns. Nil when what is
    /// selected can't turn.
    var knobViewPoint: CGPoint? {
        guard canTurnSelection, let canvas = selectionShape else { return nil }
        let shape = viewport.viewShape(for: canvas)
        let reach = shape.rect.height / 2 + Self.knobStem
        return CGPoint(x: shape.centre.x + shape.down.dx * reach, y: shape.centre.y + shape.down.dy * reach)
    }

    /// Several things selected are about to be dragged. If they are as their last turn
    /// left them, their pivot goes with them: see `selectionMoved(by:)`.
    func selectionWillMove() {
        moveStart = nil
        guard let turnSession, turnSession.selection == selection, turnSession.matches(store) else { return }
        moveStart = turnSession
    }

    /// Several things selected have been dragged `canvasDelta` across the canvas in all
    /// since `selectionWillMove()`. Their pivot, their outline and where each started go
    /// with them, so that turned back they land where they were dragged to. Called as the
    /// drag goes, so that their outline goes rigidly with them.
    func selectionMoved(by canvasDelta: CGSize) {
        guard var session = moveStart, session.selection == selection else { return }
        session.translate(by: canvasDelta)
        session.expect(store)
        turnSession = session
    }

    /// Deletes what is selected. Of several things, those that are locked are left.
    func deleteSelection() {
        guard let selection, !isSelectionLocked else { return }
        store.delete(selection)
        self.selection = nil
    }

    /// Read from the store's index on every change: what is selected is still there where the selection
    /// says, and a suggestion's element where it was offered.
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
        // Taking an offer lays the element out again from its sketch: once it, or its
        // screen, has been moved, resized or turned, that would undo the move. The structure
        // pass lining it up is the app's own doing, and leaves it (`keepingTheSuggestion`).
        if suggestion != nil, !isKeepingTheSuggestion, suggestedPlace != suggestion.flatMap(place(of:)) { dismissSuggestion() }
        // "Make a row?" goes too once one of its members, or their screen, has changed (call 12).
        if structureOfferIsStale { dismissStructureOffer() }
    }

    /// Makes the structure pass's own changes without taking a "Did you mean" away: lining its node up in a row is the
    /// app's doing, not the person's, and taking the offer still lays the node out from its sketch in what holds it.
    /// Its place is read again once they are made, and it goes only if its node has.
    func keepingTheSuggestion(_ body: () -> Void) {
        let outer = isKeepingTheSuggestion
        isKeepingTheSuggestion = true
        body()
        isKeepingTheSuggestion = outer
        guard !outer, let suggestion else { return }
        if let place = place(of: suggestion) { suggestedPlace = place } else { dismissSuggestion() }
    }

    /// Where a suggestion's element is: its frame and turn, and where its screen is.
    private struct SuggestedPlace: Equatable {
        var frame: CGRect
        var rotation: Double
        var placement: Placement
    }

    private func place(of suggestion: KindSuggestion) -> SuggestedPlace? {
        store.placed(suggestion.ref).map { SuggestedPlace(frame: $0.frame, rotation: $0.degrees, placement: $0.placement) }
    }

    // MARK: Did you mean

    /// What the last close call nearly was, while that is on offer.
    private(set) var suggestion: KindSuggestion?
    @ObservationIgnored private var suggestionExpiry: Task<Void, Never>?
    /// Where the suggestion's element was when it was offered.
    @ObservationIgnored private var suggestedPlace: SuggestedPlace?
    /// How long a suggestion stays up when it is left alone.
    static let suggestionLifetime: Duration = .seconds(8)

    // MARK: The structure pass's state (its work is in AppModel+Structure.swift)

    /// What the last structure pass offered, while that is on offer: shown once no "Did you mean" is up (call 12).
    /// Set only by the pass's own methods, which live in another file and so can't be given a private setter.
    var structureOffer: StructureOffer?
    /// Takes the offer away once it has shown for `StructureConventions.offerLifetime`, while it shows.
    @ObservationIgnored var structureOfferExpiry: Task<Void, Never>?
    /// How long the offer has still to show: all of its time once offered, less what it has shown for (call 12).
    @ObservationIgnored var structureOfferTimeLeft: Duration = StructureConventions.offerLifetime
    /// When the offer last began to show, while its time runs.
    @ObservationIgnored var structureOfferShownSince: ContinuousClock.Instant?
    /// Where each member of the offer was when it was offered: see `OfferedPlace`.
    @ObservationIgnored var structureOfferPlaces: [UUID: OfferedPlace] = [:]
    /// The nodes the readings have made since the batch began, for the pass once it settles (call 1).
    @ObservationIgnored var sketchBatch: [UUID] = []
    /// Each row, column and grid the pass built in this session, as it was once built (F10). One that is still exactly
    /// that, everything in it included, may grow; any change by the person stops it. Kept in memory only.
    @ObservationIgnored var builtStructures: [UUID: LayerNode] = [:]
    /// True while the pass makes its own changes: see `keepingTheSuggestion(_:)`.
    @ObservationIgnored private var isKeepingTheSuggestion = false
    /// Readings begun (`convertNow`, `convertSelection`) and not yet finished: the batch ends at the commit of the last.
    @ObservationIgnored private var conversionsUnderWay = 0

    /// Offers to make what a sketch became into what it nearly was. One offer shows at a
    /// time, and goes by itself after a while.
    func offer(_ suggestion: KindSuggestion) {
        suggestionExpiry?.cancel()
        suggestedPlace = place(of: suggestion)
        self.suggestion = suggestion
        // A structure offer showing waits for it, its time stopped (call 12).
        pauseStructureOfferClock()
        suggestionExpiry = Task { [weak self] in
            try? await Task.sleep(for: Self.suggestionLifetime)
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.25)) { self?.dismissSuggestion() }
        }
    }

    /// Makes the element what was suggested, as one undo step, and notes the correction
    /// against the reading it corrects.
    func acceptSuggestion() {
        guard let suggestion else { return }
        dismissSuggestion()
        // The node remembers where it was drawn; the suggestion's own sketch is only for one that doesn't.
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
        // A structure offer that waited for it shows now, and its time starts (call 12).
        startStructureOfferClock()
    }

    /// True while a number field is being scrubbed.
    @ObservationIgnored private(set) var isScrubbing = false

    /// Starts scrubbing a field. Everything until `endScrubbing()` undoes as one step,
    /// together with a run of changes in the format panel just before it.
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

    /// How long the format panel waits after its last change before ending its step.
    @ObservationIgnored var adjustmentPause: Duration = .milliseconds(600)

    /// The format panel's own edit: its run of quick changes, or a scrub. Its pause, or the
    /// scrub's end, ends it and nothing else: a drag, a stroke, a turn or a spoken command
    /// under way meanwhile has its own, which the panel's end leaves open, and theirs leave
    /// the panel's open.
    @ObservationIgnored private var adjustment: DesignStore.Edit?

    /// Makes a run of quick changes, such as dragging a slider or a colour, one undo step.
    /// Only the panel's own: what else is done meanwhile, a delete or a lock, is a step of its
    /// own, and so is a change made once the selection has changed (M14).
    func adjusting(_ body: () -> Void) {
        beginAdjustment()
        store.act(for: adjustment, body)
        // A scrub ends its own edit when it ends.
        guard !isScrubbing else { return }
        adjustmentEnd?.cancel()
        adjustmentEnd = Task { [weak self] in
            try? await Task.sleep(for: self?.adjustmentPause ?? .zero)
            guard !Task.isCancelled, let self else { return }
            if let adjustment { store.endEdit(adjustment) }
            adjustment = nil
        }
    }

    /// Returns once the format panel's pause has ended its run of changes, or at once when no run waits for it. A test
    /// waits on the pause itself here, rather than on a clock.
    func waitForAdjustmentPause() async {
        await adjustmentEnd?.value
    }

    /// Opens the panel's own edit, unless it is open already.
    private func beginAdjustment() {
        guard adjustment?.isOpen != true else { return }
        adjustment = store.beginEdit(takingOnlyItsOwn: true)
        store.name(adjustment, String(localized: "Format"))
    }

    /// Ends the panel's run of changes now rather than at its pause: the panel is for another
    /// selection. A scrub under way ends its own as it ends.
    private func endAdjustmentNow() {
        guard !isScrubbing, let adjustment else { return }
        adjustmentEnd?.cancel()
        adjustmentEnd = nil
        store.endEdit(adjustment)
        self.adjustment = nil
    }

    // MARK: Adding things

    /// The canvas point in the middle of the view.
    private var middleOfView: CGPoint {
        viewport.canvasPoint(for: CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2))
    }

    /// Puts a new leaf in the middle of the view, or centred on `point` in canvas points,
    /// selected and ready to be dragged: see `DesignStore.place(_:centredAt:)`. Over a screen
    /// it joins the screen, kept inside its edges. Nil, and nothing changes, when the design
    /// can't take it, which, `sayingWhyNot`, is said (`addNotice`).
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

    /// Puts something from the library on the canvas: in the middle of the view, or where
    /// it was dropped, `viewPoint` being in the canvas view's own points.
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
            // Drawn at the size its shape is listed at, as a photo keeps the size its picture gives it.
            add(node, at: point, sizedAsNew: false)
        case .component(let id):
            guard let node = AssetLibrary.element(forComponent: id) else { return }
            if refusesASecondTabBar(node, at: point ?? middleOfView) { return }
            guard add(node, at: point) != nil else { return }
            if node.kind == .stickyNote { isEditingText = true }
        case .frame(let id):
            // A built-in, or one of the design's own; a frame this design doesn't have adds nothing.
            let device = store.tree.settings.device(named: id)
            guard device.id == id else { return }
            addFrame(device, centeredAt: point)
        case .template(let name):
            addTemplate(name, centeredAt: point)
        case .block(let id):
            addBlock(id, at: point)
        }
    }

    /// Whether `node` is a tab bar dropped on a screen that has one (canvas points): then nothing is added, the screen's
    /// bar is selected, and why is said (plan 4, call 18). One dropped off every screen is a loose draft, never refused.
    private func refusesASecondTabBar(_ node: LayerNode, at point: CGPoint) -> Bool {
        guard node.kind == .tabBar, let screen = store.treeScreen(at: point), let bar = store.tabBar(on: screen.id) else {
            return false
        }
        tool = .select
        selection = .element(NodeRef(host: .screen(screen.id), node: bar.id))
        addNotice = TabBars.refusal(screen: screen.name, bar: nil)
        return true
    }

    /// Puts a block down with its defaults, as one step, selected (spec §11): on the screen under `point` (canvas
    /// points), where it lands in a column, or else in the middle of the view; off every screen, loose on the canvas.
    /// A bottom action bar pins itself. Nothing changes, and why is said, when the design can't take it.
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

    /// Sets a live property of the block `id` is, from the Format panel, in the panel's run of changes.
    func setBlockProperty(_ key: PropertyKey, to value: PropertyValue, of id: UUID) {
        adjusting { store.setBlockProperty(key, to: value, of: id) }
    }

    /// Adds a ready-made screen from the library, with its rows, cards and grids, spaced and
    /// padded by the design's own tokens and laid out on the design's usual device, as one undo
    /// step. It is placed and sized as `addFrame` places an empty frame, and comes in unselected
    /// as one does.
    func addTemplate(_ name: String, centeredAt point: CGPoint? = nil) {
        guard let root = AssetLibrary.template(named: name, tokens: store.canvas.tokens) else { return }
        let device = store.canvas.sketchDevice
        let placement = framePlacement(device, centeredAt: point)
        // Its own step even in the middle of a drag, which it leaves open (M3). Refused by the store, nothing changes.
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

    /// Adds a piece of text and opens it for typing. With no room for it, nothing is opened.
    func addText() {
        guard add(LayerNode.standard(.text)) != nil else { return }
        isEditingText = true
        suggestTitleIfNeeded()
    }

    func addStickyNote() {
        guard add(LayerNode.standard(.stickyNote)) != nil else { return }
        isEditingText = true
    }

    /// Adds a picture, drawn no wider than most of a phone screen. Returns where it is: nil when the design has no room
    /// for it, which leaves the selection as it was and, `sayingWhyNot`, is said (`addNotice`). A picture's data a
    /// refused image leaves in the document isn't saved: a file keeps only the pictures its images show.
    @discardableResult
    func addImage(_ prepared: ImageImport.Prepared, sayingWhyNot: Bool = true) -> NodeRef? {
        let id = images.add(prepared)
        document.update { $0.images[id.uuidString] = prepared.data }
        var node = LayerNode.standard(.image)
        let width = min(prepared.image.size.width, 280)
        node.frame.size = CGSize(width: width.rounded(), height: (width * prepared.image.size.height / max(prepared.image.size.width, 1)).rounded())
        node.content.imageID = id
        // A photo keeps the shape its picture gives it (plan 3, call 12).
        return add(node, sayingWhyNot: sayingWhyNot, sizedAsNew: false)
    }

    /// Adds a device frame in the middle of the view, or centred on `point` in canvas
    /// points, sized to fit comfortably in the view. Nil, and nothing changes, when the store
    /// refuses it: a device of the design's own that can't be used, or no room for a screen.
    @discardableResult
    func addFrame(_ device: DeviceFrame, centeredAt point: CGPoint? = nil) -> TreeScreen? {
        // The store's empty screen, as it holds it: named by how many there are, its root taking the screen's id.
        guard let screen = store.addScreen(device, at: framePlacement(device, centeredAt: point)) else {
            screenNotice = Self.whyNoScreen(on: device)
            return nil
        }
        tool = .select
        // A new frame comes in unselected.
        selection = nil
        suggestTitleIfNeeded()
        return screen
    }

    /// Where a new screen of `device` goes: centred on `point` in canvas points, or in the middle
    /// of the view, and scaled to fit comfortably in the view.
    private func framePlacement(_ device: DeviceFrame, centeredAt point: CGPoint?) -> Placement {
        let room = (canvasSize.height - 220) / viewport.scale
        let scale = min(max((room / device.size.height * 100).rounded() / 100, 0.15), 1)
        let size = CGSize(width: device.size.width * scale, height: device.size.height * scale)
        let middle = point ?? middleOfView
        let origin = CGPoint(x: (middle.x - size.width / 2).rounded(), y: (middle.y - size.height / 2).rounded())
        return Placement(origin: origin, scale: scale)
    }

    /// Names the board once, the first time it has something on it worth naming.
    private func suggestTitleIfNeeded() {
        guard suggestsTitle, store.title == nil, !hasBeenNamed, titleSuggestion == nil else { return }
        titleSuggestion = Task { [weak self] in
            guard let self else { return }
            let title = await engine.suggestTitle(for: store.content)
            if store.title == nil, !hasBeenNamed, !isClosed { store.setTitle(title, undoable: false) }
            titleSuggestion = nil
        }
    }

    // MARK: Ink events

    /// The ink drawn with PencilKit's own tools changed: the design's drawings change to
    /// match. This is the step undo takes back, for ink as for anything else.
    func inkChanged(_ changes: DrawingSync.Changes) {
        guard !changes.isEmpty else { return }
        store.apply { changes.apply(to: &$0) }
    }

    /// The Magic Pen's ink changed.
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

    // MARK: Conversion

    /// Reads every sketch on the canvas that hasn't been read yet, without waiting for a pause.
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

    /// Reads the selected drawing as a sketch, told what `prompt` says of it, and puts what
    /// it means in its place. The drawing stays if it can't be read as anything.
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

    /// Waits until every sketch that is being read has been placed, or `limit` passes. For
    /// actions that draw and then report what the drawing became.
    func waitForConversions(limit: Duration = .seconds(30)) async {
        let deadline = ContinuousClock.now + limit
        // Give a conversion just started time to register before checking it has settled.
        try? await Task.sleep(for: .milliseconds(300))
        while isBusy || !conversions.isEmpty, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Throws away all Magic Pen ink that hasn't become anything.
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

    /// The sketch strokes as they appear on screen at a zoom. Sketches are read at this
    /// size, so what a shape means doesn't depend on how far the canvas was zoomed when
    /// it was drawn.
    private func onScreen(_ strokes: [SketchStroke], zoom: CGFloat) -> [SketchStroke] {
        strokes.map { stroke in
            SketchStroke(key: stroke.key, points: stroke.points.map { CGPoint(x: $0.x * zoom, y: $0.y * zoom) })
        }
    }

    private func unreadGroups(zoom: CGFloat) -> [[SketchStroke]] {
        SketchAnalyzer.cluster(onScreen(strokes.filter { !inFlight.contains($0.key) }, zoom: zoom))
            .filter { !rejected.contains(Set($0.map(\.key))) }
    }

    /// Reads one sketch, given at its on-screen size, and puts what it means on the canvas.
    /// A Magic Pen sketch is read on its own; `drawing` is set instead for a drawing
    /// that was selected and asked to be read, with the `prompt` typed for it.
    private func convert(_ group: [SketchStroke], zoom: CGFloat, drawing: NodeRef? = nil, prompt: String? = nil) async {
        let keys = Set(group.map(\.key))
        let isDrawing = drawing != nil
        defer { if !isDrawing { inFlight.subtract(keys) } }
        defer { conversionsUnderWay -= 1 }
        guard let observation = SketchAnalyzer.observe(group) else {
            if !isDrawing { reject(keys) }
            // The last of a batch that made nothing: the pass over what the batch made is a step of its own (call 1).
            if conversionsUnderWay == 1 { endSketchBatch() }
            return
        }

        // Back to canvas points for everything that is placed or drawn.
        let bounds = observation.bounds.applying(CGAffineTransform(scaleX: 1 / zoom, y: 1 / zoom))
        let canvasStrokes = group.map { $0.points.map { CGPoint(x: $0.x / zoom, y: $0.y / zoom) } }

        // The screen and what is on it, read from the tree.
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

        // Let the re-trace play out even when the reading comes back at once.
        async let minimum: Void? = try? Task.sleep(for: .milliseconds(750))
        let outcome = await engine.outcome(for: request)
        let reading = outcome.reading
        // Stage 0 instrumentation (reports/Fast and slow sketch recognition.md): if this
        // reading became an element below, linking it here lets a deletion or a change of
        // kind soon after be recognised as a correction of this specific reading.
        let readingLogID = outcome.logID
        // Stage 2: a word PencilKit's handwriting recognizer read out of these same
        // strokes, such as "Sign in" inside a box, which becomes the element's label below.
        let recognizedText = outcome.recognizedText
        _ = await minimum
        // Closed while the sketch was being read: nothing is put on a design that has gone.
        guard !isClosed, !Task.isCancelled else {
            effects.removeAll { $0.id == effect.id }
            return
        }

        withAnimation(.smooth(duration: 0.45)) {
            effects.removeAll { $0.id == effect.id }
            // What a sketch becomes, with the words written in it, is one undo step of its own,
            // and a drawing changes places with it in that step: made in one turn of the run
            // loop but not for an edit, they were two steps, and the first undo only put the
            // placeholder back (review N-1). A drag under way meanwhile keeps its own (M3).
            let conversion = store.beginEdit(by: .app)
            defer { store.endEdit(conversion) }
            store.act(for: conversion) {
                var converted = false
                var added: NodeRef?
                switch reading {
                case .screen:
                    // A design that can't hold another screen, or whose device for new screens can't be used, leaves
                    // the sketch unread (F9).
                    converted = store.addScreen(from: bounds) != nil
                case .element(let kind):
                    if host != nil {
                        // Where it lands, laid out there, remembering its sketch and its reading. A design that can't
                        // hold another thing leaves the sketch unread (F9).
                        if let id = store.addSketched(kind, from: bounds, confidence: outcome.confidence, decidedBy: outcome.decidedBy,
                                                      adjust: { $0.adoptMarks(of: observation) }) {
                            converted = true
                            added = store.ref(of: id)
                        }
                    } else if !kind.belongsOnScreens || kind == .text,
                              let floating = store.placeLoose(kind, sketchedAs: bounds) {
                        // On the open canvas it remembers the sketch's canvas bounds, and no screen.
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
                    // A close call says what else it nearly was, in case that is what was meant.
                    if let added, host != nil, case .element(let other)? = outcome.alternative, other != kind {
                        offer(KindSuggestion(ref: added, kind: other, sketch: bounds, observation: observation))
                    }
                case .scratchOut, .unknown:
                    // A scribble deletes nothing: scratching out is no longer a way to delete.
                    break
                }
                // Words the prompt gave for the element go on it, and a drawing read on request
                // ends with what it became selected.
                if let added, isDrawing {
                    if let label = prompt.flatMap(SketchPrompt.label(in:)), store.node(added.node)?.kind.hasText == true {
                        store.update(added.node) { $0.content.text = label }
                    }
                    selection = .element(added)
                }
                if converted {
                    if let drawing { store.delete(drawing) } else { ink?.removeSketch(keys) }
                    if reading != .scratchOut { suggestTitleIfNeeded() }
                } else if !isDrawing {
                    reject(keys)
                }
                // What a reading made on a screen joins the batch, and the last reading of the batch ends it: the pass
                // over what it made is part of this step, so that a structure it is sure of undoes with this reading,
                // or is the step itself when this reading made nothing (call 1).
                if let added, case .screen = added.host { sketchBatch.append(added.node) }
                if conversionsUnderWay == 1 { endSketchBatch() }
            }
        }
    }

    // MARK: Sketches that meant nothing

    private func reject(_ keys: Set<Double>) {
        rejected.insert(keys)
        Task { [weak self] in
            // Long enough to add the strokes that would complete a half-drawn shape. Not for
            // ever, though, should the pen's end never be heard.
            var waited = 0
            repeat {
                try? await Task.sleep(for: .seconds(4))
                waited += 4
            } while self?.isPenDown == true && waited < 30
            self?.dissolve(keys)
        }
    }

    /// Fades a rejected sketch away, unless it has changed since it was rejected.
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
