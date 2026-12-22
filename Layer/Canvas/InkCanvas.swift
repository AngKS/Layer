import PencilKit
import SwiftUI

final class InkUndoManager: UndoManager {
    var flushPendingInk: (() -> Void)?
    weak var document: UndoManager? {
        didSet {
            guard document !== oldValue else { return }
            let center = NotificationCenter.default
            for name in Self.changes {
                center.removeObserver(self, name: name, object: oldValue)
                if let document { center.addObserver(self, selector: #selector(documentChanged(_:)), name: name, object: document) }
            }
        }
    }

    private static let changes: [Notification.Name] = [
        .NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange,
        DesignStore.historyDidChange,
    ]

    override init() {
        super.init()
        levelsOfUndo = 1
    }

    override var canUndo: Bool { document?.canUndo ?? false }
    override var canRedo: Bool { document?.canRedo ?? false }
    override func undo() {
        flushPendingInk?()
        document?.undo()
    }
    override func redo() {
        flushPendingInk?()
        document?.redo()
    }
    override var undoMenuItemTitle: String { document?.undoMenuItemTitle ?? super.undoMenuItemTitle }
    override var redoMenuItemTitle: String { document?.redoMenuItemTitle ?? super.redoMenuItemTitle }

    @objc private func documentChanged(_ note: Notification) {
        NotificationCenter.default.post(name: note.name, object: self)
    }
}

final class DocumentCanvasView: PKCanvasView {
    let inkUndoManager = InkUndoManager()
    var documentUndoManager: UndoManager? {
        get { inkUndoManager.document }
        set { inkUndoManager.document = newValue }
    }
    var onMoveToWindow: (() -> Void)?
    var onLayout: (() -> Void)?

    override var undoManager: UndoManager? {
        documentUndoManager == nil ? super.undoManager : inkUndoManager
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { onMoveToWindow?() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

final class SketchCanvasView: PKCanvasView {
    override var undoManager: UndoManager? { nil }
}

struct InkCanvas: UIViewRepresentable {
    let model: AppModel
    let tool: AppModel.Tool
    let isLocked: Bool
    let hidesPalette: Bool
    let fingerDraws: Bool
    let watchesPencil: Bool
    let topInset: CGFloat
    let undoManager: UndoManager?

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        for canvas in context.coordinator.canvases {
            canvas.frame = container.bounds
            canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.addSubview(canvas)
        }
        container.addGestureRecognizer(context.coordinator.tap)
        container.addGestureRecognizer(context.coordinator.lasso)
        container.addGestureRecognizer(context.coordinator.box)
        model.ink = context.coordinator
        return container
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.documentCanvas.documentUndoManager = undoManager
        context.coordinator.watchHistory(undoManager)
        context.coordinator.apply(tool)
        context.coordinator.setLocked(isLocked)
        context.coordinator.setHidesPalette(hidesPalette)
        context.coordinator.setFingerDraws(fingerDraws)
        context.coordinator.pencilDetector.isEnabled = watchesPencil
        context.coordinator.setTopInset(topInset)
    }

    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        coordinator.flushPendingInk()
        coordinator.stopWatchingHistory()
        coordinator.hidePalette()
    }

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate, PKToolPickerObserver, UIGestureRecognizerDelegate {
        let model: AppModel
        let documentCanvas = DocumentCanvasView()
        let sketchCanvas = SketchCanvasView()
        let tap = UITapGestureRecognizer()
        let lasso = LassoGestureRecognizer()
        let box = UILongPressGestureRecognizer()
        private var boxStart: CGPoint?
        let pencilDetector = PencilDetector()
        private var paletteFlicks: [PaletteFlick] = []
        let restingFingers = RestingFingerDetector()
        let twist = TwistGestureRecognizer()
        private var fingerDraws = true
        let palette = PKToolPicker(toolItems: MagicPen.paletteItems())
        private var tool: AppModel.Tool?
        private var isFollowing = false
        private var arrangedViewSize = CGSize.zero
        private var isAtOpeningViewport = true
        private var isShowing = false
        private var topInset: CGFloat = 0
        private var hidesPalette = false
        private var zoomAnimation: ZoomAnimation?
        private var sketchStrokeCache: [Double: (pointCount: Int, result: SketchStroke)] = [:]
        private var drawings = DrawingSync()
        private var isShowingDrawings = false
        private var inkAreas: [(stroke: PKStroke, area: CGRect)]?
        private var isSketchPenDown = false

        var canvases: [PKCanvasView] { [documentCanvas, sketchCanvas] }

        init(model: AppModel) {
            self.model = model
            super.init()
            for canvas in canvases {
                canvas.backgroundColor = .clear
                canvas.isOpaque = false
                canvas.contentInsetAdjustmentBehavior = .never
                canvas.overrideUserInterfaceStyle = .light
                canvas.contentSize = Viewport.canvasSize
                canvas.minimumZoomScale = Viewport.zoomRange.lowerBound
                canvas.maximumZoomScale = Viewport.zoomRange.upperBound
                canvas.bouncesZoom = true
                canvas.showsVerticalScrollIndicator = false
                canvas.showsHorizontalScrollIndicator = false
                canvas.scrollsToTop = false
                canvas.delegate = self
            }
            showDrawings()
            documentCanvas.inkUndoManager.flushPendingInk = { [weak self] in self?.flushPendingInk() }
            documentCanvas.onMoveToWindow = { [weak self] in
                guard let self else { return }
                if pencilDetector.view !== documentCanvas.window {
                    pencilDetector.view?.removeGestureRecognizer(pencilDetector)
                    documentCanvas.window?.addGestureRecognizer(pencilDetector)
                }
                watchForFlicks()
                if restingFingers.view !== documentCanvas.window {
                    restingFingers.view?.removeGestureRecognizer(restingFingers)
                    documentCanvas.window?.addGestureRecognizer(restingFingers)
                }
                if twist.view !== documentCanvas.window {
                    twist.view?.removeGestureRecognizer(twist)
                    documentCanvas.window?.addGestureRecognizer(twist)
                }
                documentCanvas.window?.windowScene?.sizeRestrictions?.minimumSize = CGSize(width: 360, height: 480)
                refresh()
                takeFirstResponder()
            }
            documentCanvas.onLayout = { [weak self] in self?.arrangeViewportIfResized() }

            sketchCanvas.tool = PKInkingTool(.monoline, color: UIColor(Theme.ink), width: 2)
            sketchCanvas.drawingGestureRecognizer.addTarget(self, action: #selector(penMoved(_:)))
            sketchCanvas.addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(penMoved(_:))))

            tap.addTarget(self, action: #selector(tapped(_:)))
            lasso.addTarget(self, action: #selector(lassoed(_:)))
            lasso.delegate = self
            lasso.isEnabled = false
            box.addTarget(self, action: #selector(boxDragged(_:)))
            box.minimumPressDuration = 0.4
            box.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            pencilDetector.onPencil = { [weak self] touch in
                guard let self, let container = documentCanvas.superview else { return }
                model.pencilTouched(at: touch.location(in: container), elsewhere: Self.isInAnotherPresentation(touch.view, than: container))
            }
            model.restingFingers = { [weak self] in
                guard let self, let container = documentCanvas.superview else { return [] }
                return restingFingers.fingers(in: container)
            }
            restingFingers.onAllLifted = { [weak self] in self?.model.fingersLifted() }
            model.lastFingerTouch = { [weak self] in self?.restingFingers.lastTouch }
            twist.addTarget(self, action: #selector(twisted(_:)))
            twist.canTurn = { [weak self] in
                guard let model = self?.model else { return false }
                return model.canTurnSelection && !model.isTurning
            }
            twist.isOnSelection = { [weak self] point, touched in
                guard let self, let container = documentCanvas.superview,
                      !Self.isInAnotherPresentation(touched, than: container) else { return false }
                return model.isOnSelection(container.convert(point, from: twist.view))
            }
            for canvas in canvases {
                canvas.panGestureRecognizer.require(toFail: twist)
                canvas.pinchGestureRecognizer?.require(toFail: twist)
            }

            palette.stateAutosaveName = AppSettings.isRunningUnitTests ? nil : "app.layer.palette"
            palette.colorUserInterfaceStyle = .light
            palette.selectedToolItemIdentifier = MagicPen.identifier
            palette.addObserver(documentCanvas)
            palette.addObserver(self)
            watchTyping()
        }

        func apply(_ tool: AppModel.Tool) {
            guard self.tool != tool else { return }
            self.tool = tool
            refresh()
            takeFirstResponder()
        }

        func applyPaletteChoice() {
            guard model.tool == .draw else { return }
            if model.drawsWithMagicPen {
                if palette.selectedToolItemIdentifier != MagicPen.identifier {
                    palette.selectedToolItemIdentifier = MagicPen.identifier
                }
            } else if palette.selectedToolItemIdentifier == MagicPen.identifier {
                documentCanvas.tool = PKInkingTool(.monoline, color: model.inkColor.uiColor, width: 2)
            } else if documentCanvas.tool is PKInkingTool {
                documentCanvas.tool = PKInkingTool(.monoline, color: model.inkColor.uiColor, width: 2)
            }
            refresh()
        }

        func setFingerDraws(_ draws: Bool) {
            guard fingerDraws != draws else { return }
            fingerDraws = draws
            refresh()
        }

        func setHidesPalette(_ hides: Bool) {
            guard hidesPalette != hides else { return }
            hidesPalette = hides
            refresh()
            takeFirstResponder()
        }

        func refresh() {
            let isDrawing = tool == .draw
            let isMagicPen = isDrawing && model.drawsWithMagicPen && palette.selectedToolItemIdentifier == MagicPen.identifier
            let isLasso = isDrawing && palette.selectedToolItem is PKToolPickerLassoItem
            sketchCanvas.isUserInteractionEnabled = isDrawing && isMagicPen
            if !sketchCanvas.isUserInteractionEnabled, isSketchPenDown {
                isSketchPenDown = false
                model.penUp()
            }
            let showsSketch = (isDrawing && isMagicPen) || !sketchCanvas.drawing.strokes.isEmpty
            if sketchCanvas.isHidden == showsSketch {
                if showsSketch {
                    sketchCanvas.zoomScale = documentCanvas.zoomScale
                    sketchCanvas.contentOffset = documentCanvas.contentOffset
                }
                sketchCanvas.isHidden = !showsSketch
            }
            documentCanvas.isDrawingEnabled = isDrawing && !isLasso
            if !documentCanvas.isDrawingEnabled, isUsingDocumentTool {
                isUsingDocumentTool = false
                followInkNotYetFollowed()
            }
            tap.isEnabled = tool != .hand && (!isDrawing || !fingerDraws)
            tap.allowedTouchTypes = isDrawing
                ? [NSNumber(value: UITouch.TouchType.direct.rawValue)]
                : [UITouch.TouchType.direct, .pencil, .indirectPointer].map { NSNumber(value: $0.rawValue) }
            box.isEnabled = tap.isEnabled
            if !(isDrawing && isMagicPen) { model.pen.location = nil }

            let showsPalette = isDrawing && !hidesPalette
            let policy: PKCanvasViewDrawingPolicy = !isDrawing ? .default
                : fingerDraws && !UIPencilInteraction.prefersPencilOnlyDrawing ? .anyInput : .pencilOnly
            lasso.isEnabled = isLasso
            lasso.allowedTouchTypes = (policy == .anyInput ? [UITouch.TouchType.direct, .pencil] : [.pencil]).map { NSNumber(value: $0.rawValue) }
            if model.isLassoInHand != isLasso { model.isLassoInHand = isLasso }
            for canvas in canvases {
                if canvas.drawingPolicy != policy { canvas.drawingPolicy = policy }
                palette.setVisible(showsPalette, forFirstResponder: canvas)
                if tool == .hand, canvas.panGestureRecognizer.minimumNumberOfTouches != 1 {
                    canvas.panGestureRecognizer.minimumNumberOfTouches = 1
                }
            }
            watchForFlicks()
        }

        private var typing: [WeakResponder] = []
        private var typingObservers: [NSObjectProtocol] = []

        private struct WeakResponder {
            weak var responder: UIResponder?
        }

        private func watchTyping() {
            let began: [Notification.Name] = [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification]
            let ended: [Notification.Name] = [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification]
            typingObservers = began.map { name in
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                    let field = note.object as? UIView
                    MainActor.assumeIsolated { self?.typingBegan(in: field) }
                }
            } + ended.map { name in
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                    MainActor.assumeIsolated { self?.typingEnded() }
                }
            }
        }

        private func typingBegan(in field: UIView?) {
            guard let field, field.window != nil, field.window === documentCanvas.window else { return }
            typing.removeAll { $0.responder == nil || $0.responder === field }
            typing.append(WeakResponder(responder: field))
        }

        private func typingEnded() {
            guard !typing.isEmpty else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                typing.removeAll { $0.responder?.isFirstResponder != true }
                guard typing.isEmpty, tool == .draw, !hidesPalette else { return }
                takeFirstResponder()
            }
        }

        private var isTyping: Bool {
            typing.contains { $0.responder?.isFirstResponder == true }
        }

        private func stopWatchingTyping() {
            for observer in typingObservers { NotificationCenter.default.removeObserver(observer) }
            typingObservers = []
            typing = []
        }

        private func takeFirstResponder() {
            guard !isTyping else { return }
            if documentCanvas.window != nil, !canvases.contains(where: \.isFirstResponder) {
                documentCanvas.becomeFirstResponder()
            }
        }

        func setLocked(_ isLocked: Bool) {
            for canvas in canvases where canvas.isScrollEnabled == isLocked {
                canvas.isScrollEnabled = !isLocked
                canvas.pinchGestureRecognizer?.isEnabled = !isLocked
            }
        }

        private func isOnPencilBar(_ touch: UITouch) -> Bool {
            guard tool == .draw, !hidesPalette, model.isCompactSizeClass, palette.isVisible, let window = documentCanvas.window else { return false }
            let bar = palette.frameObscured(in: window)
            return !bar.isNull && !bar.isEmpty && bar.contains(touch.location(in: window))
        }

        private func watchForFlicks() {
            let windows = documentCanvas.window?.windowScene?.windows ?? []
            paletteFlicks.removeAll { flick in
                if let window = flick.view, windows.contains(where: { $0 === window }) { return false }
                flick.view?.removeGestureRecognizer(flick)
                return true
            }
            for window in windows where !paletteFlicks.contains(where: { $0.view === window }) {
                let flick = PaletteFlick()
                flick.isOnBar = { [weak self] in self?.isOnPencilBar($0) ?? false }
                flick.onFlick = { [weak self] in self?.model.pencilBarFlickedAway() }
                window.addGestureRecognizer(flick)
                paletteFlicks.append(flick)
            }
        }

        func hidePalette() {
            zoomAnimation?.stop()
            palette.removeObserver(self)
            palette.removeObserver(documentCanvas)
            pencilDetector.view?.removeGestureRecognizer(pencilDetector)
            for flick in paletteFlicks { flick.view?.removeGestureRecognizer(flick) }
            paletteFlicks = []
            restingFingers.view?.removeGestureRecognizer(restingFingers)
            twist.view?.removeGestureRecognizer(twist)
            stopWatchingTyping()
            for canvas in canvases {
                palette.setVisible(false, forFirstResponder: canvas)
            }
        }

        private var viewSize: CGSize { documentCanvas.bounds.size }

        var windowScene: UIWindowScene? { documentCanvas.window?.windowScene }

        private func arrangeViewportIfResized() {
            let size = viewSize
            guard size.width > 0, size.height > 0, size != arrangedViewSize else { return }
            let previous = arrangedViewSize
            arrangedViewSize = size
            zoomAnimation?.stop()
            zoomAnimation = nil
            if !isAtOpeningViewport {
                let middle = model.viewport.canvasPoint(for: CGPoint(x: previous.width / 2, y: previous.height / 2))
                show(.centered(on: middle, scale: model.viewport.scale, in: size))
            } else if let content = contentBounds {
                show(.fitting(content, within: clearArea))
            } else {
                let middle = CGPoint(x: Viewport.canvasSize.width / 2, y: Viewport.canvasSize.height / 2)
                show(.centered(on: middle, scale: 1, in: size))
            }
        }

        func setTopInset(_ inset: CGFloat) {
            guard inset != topInset else { return }
            topInset = inset
            guard isAtOpeningViewport, viewSize.width > 0, viewSize.height > 0, let content = contentBounds else { return }
            show(.fitting(content, within: clearArea))
        }

        private var clearArea: CGRect {
            let size = viewSize
            let top = min(topInset, size.height * 0.4)
            let bottom = min(92, size.height * 0.2)
            return CGRect(x: 0, y: top, width: size.width, height: size.height - top - bottom)
        }

        private var contentBounds: CGRect? {
            let ink = documentCanvas.drawing.strokes.isEmpty ? nil : documentCanvas.drawing.bounds
            guard let design = model.store.contentBounds else { return ink }
            return ink.map(design.union) ?? design
        }

        private func show(_ viewport: Viewport) {
            isShowing = true
            defer { isShowing = false }
            documentCanvas.zoomScale = viewport.scale
            documentCanvas.contentOffset = viewport.offset
            model.settledScale = documentCanvas.zoomScale
            viewportChanged(by: documentCanvas)
        }

        func zoom(to scale: CGFloat) {
            let center = model.viewport.canvasPoint(for: CGPoint(x: viewSize.width / 2, y: viewSize.height / 2))
            let clamped = min(max(scale, Viewport.zoomRange.lowerBound), Viewport.zoomRange.upperBound)
            animate(to: .centered(on: center, scale: clamped, in: viewSize))
        }

        func glide(toCenter center: CGPoint, scale: CGFloat) {
            let clamped = min(max(scale, Viewport.zoomRange.lowerBound), Viewport.zoomRange.upperBound)
            animate(to: .centered(on: center, scale: clamped, in: viewSize))
        }

        func glide(toShow area: CGRect) {
            animate(to: .fitting(area, within: clearArea))
        }

        func zoomToFit() {
            if let content = contentBounds {
                animate(to: .fitting(content, within: clearArea))
            } else {
                let middle = CGPoint(x: Viewport.canvasSize.width / 2, y: Viewport.canvasSize.height / 2)
                animate(to: .centered(on: middle, scale: 1, in: viewSize))
            }
        }

        private func animate(to target: Viewport, isByUser: Bool = true) {
            if isByUser { isAtOpeningViewport = false }
            zoomAnimation?.stop()
            zoomAnimation = ZoomAnimation(from: model.viewport, to: target, viewSize: viewSize) { [weak self] viewport, isDone in
                guard let self else { return }
                if isDone {
                    show(viewport)
                    zoomAnimation = nil
                } else {
                    documentCanvas.zoomScale = viewport.scale
                    documentCanvas.contentOffset = viewport.offset
                    viewportChanged(by: documentCanvas)
                }
            }
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            isAtOpeningViewport = false
            if isGliding {
                stopGliding()
                model.settledScale = documentCanvas.zoomScale
            }
        }

        func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
            if !isShowing { isAtOpeningViewport = false }
            if let pinch = scrollView.pinchGestureRecognizer, pinch.state == .began || pinch.state == .changed { stopGliding() }
        }

        var isGliding: Bool { zoomAnimation != nil }

        private func stopGliding() {
            zoomAnimation?.stop()
            zoomAnimation = nil
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            viewportChanged(by: scrollView)
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            viewportChanged(by: scrollView)
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            for canvas in canvases {
                canvas.minimumZoomScale = Viewport.zoomRange.lowerBound
                canvas.maximumZoomScale = Viewport.zoomRange.upperBound
            }
            model.settledScale = scale
        }

        private func viewportChanged(by leader: UIScrollView) {
            guard !isFollowing else { return }
            isFollowing = true
            defer { isFollowing = false }
            for follower in canvases where follower !== leader && !follower.isHidden {
                if follower.zoomScale != leader.zoomScale {
                    follower.minimumZoomScale = min(Viewport.zoomRange.lowerBound, leader.zoomScale)
                    follower.maximumZoomScale = max(Viewport.zoomRange.upperBound, leader.zoomScale)
                    follower.zoomScale = leader.zoomScale
                }
                if follower.contentOffset != leader.contentOffset {
                    follower.contentOffset = leader.contentOffset
                }
            }
            let viewport = Viewport(offset: leader.contentOffset, scale: leader.zoomScale)
            if model.viewport != viewport { model.viewport = viewport }
        }

        func toolPickerVisibilityDidChange(_ toolPicker: PKToolPicker) {
            watchForFlicks()
        }

        func toolPickerSelectedToolItemDidChange(_ toolPicker: PKToolPicker) {
            model.drawsWithMagicPen = palette.selectedToolItemIdentifier == MagicPen.identifier
            refresh()
            takeFirstResponder()
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            if canvasView === sketchCanvas {
                model.sketchChanged(sketch())
                return
            }
            inkAreas = nil
            guard !isShowingDrawings else { return }
            if isUsingDocumentTool {
                hasInkToFollow = true
                return
            }
            followInk()
        }

        private var isUsingDocumentTool = false
        private var hasInkToFollow = false

        private func followInkNotYetFollowed() {
            guard hasInkToFollow else { return }
            if let history = documentCanvas.documentUndoManager, history.isUndoing || history.isRedoing { return }
            hasInkToFollow = false
            followInk()
        }

        func flushPendingInk() {
            followInkNotYetFollowed()
        }

        private var watchedHistory: UndoManager?
        private var toolEdit: DesignStore.Edit?
        private var historyObservers: [NSObjectProtocol] = []

        func watchHistory(_ history: UndoManager?) {
            guard history !== watchedHistory else { return }
            stopWatchingHistory()
            watchedHistory = history
            guard let history else { return }
            historyObservers = [Notification.Name.NSUndoManagerWillUndoChange, .NSUndoManagerWillRedoChange].map { name in
                NotificationCenter.default.addObserver(forName: name, object: history, queue: nil) { [weak self] _ in
                    MainActor.assumeIsolated { self?.followBeforeHistoryMoves() }
                }
            }
        }

        private func followBeforeHistoryMoves() {
            guard hasInkToFollow else { return }
            guard toolEdit?.isInHistory == true else { return }
            hasInkToFollow = false
            followInk(evenWhileTheHistoryMoves: true)
        }

        func stopWatchingHistory() {
            for observer in historyObservers { NotificationCenter.default.removeObserver(observer) }
            historyObservers = []
            watchedHistory = nil
        }

        func showDrawings() {
            followInkNotYetFollowed()
            let canvas = documentCanvas
            guard let strokes = drawings.strokes(showing: model.store.tree, reading: {
                let current = canvas.drawing.strokes
                #if DEBUG
                CanvasWork.strokesRead += current.count
                #endif
                return current
            }) else { return }
            isShowingDrawings = true
            defer { isShowingDrawings = false }
            documentCanvas.drawing = PKDrawing(strokes: strokes)
            inkAreas = nil
        }

        private func followInk(evenWhileTheHistoryMoves: Bool = false) {
            if !evenWhileTheHistoryMoves, let history = documentCanvas.documentUndoManager, history.isUndoing || history.isRedoing { return }
            let reach = InkGeometry.reach / max(model.viewport.scale, 0.01)
            let changes = drawings.changes(for: documentCanvas.drawing.strokes, in: model.store.tree, reach: reach)
            model.store.act(for: toolEdit) { model.inkChanged(changes) }
            documentCanvas.inkUndoManager.removeAllActions()
        }

        static func stepName(for tool: any PKTool) -> String {
            tool is PKEraserTool ? String(localized: "Erase") : String(localized: "Drawing")
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            isAtOpeningViewport = false
            if canvasView === sketchCanvas {
                isSketchPenDown = true
                model.penDown()
            } else {
                isUsingDocumentTool = true
                if let toolEdit { model.store.endEdit(toolEdit) }
                toolEdit = model.store.beginEdit()
                model.store.name(toolEdit, Self.stepName(for: canvasView.tool))
            }
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            if canvasView === sketchCanvas {
                isSketchPenDown = false
                model.penUp()
            } else {
                isUsingDocumentTool = false
                followInkNotYetFollowed()
                if let toolEdit { model.store.endEdit(toolEdit) }
                toolEdit = nil
            }
        }

        @objc func penMoved(_ gesture: UIGestureRecognizer) {
            let isTracking = gesture.state == .began || gesture.state == .changed
            model.pen.location = isTracking ? gesture.location(in: sketchCanvas.superview) : nil
        }

        @objc func tapped(_ recognizer: UITapGestureRecognizer) {
            isAtOpeningViewport = false
            model.canvasTapped(at: recognizer.location(in: recognizer.view), adding: recognizer.modifierFlags.contains(.shift))
        }

        @objc func twisted(_ recognizer: TwistGestureRecognizer) {
            switch recognizer.state {
            case .began:
                model.beginTwist()
                model.twist(by: recognizer.turn)
            case .changed:
                model.twist(by: recognizer.turn)
            default:
                model.endTwist()
            }
        }

        @objc func lassoed(_ recognizer: LassoGestureRecognizer) {
            switch recognizer.state {
            case .began, .changed:
                isAtOpeningViewport = false
                model.lassoDrawn(recognizer.points)
            case .ended:
                if recognizer.isTap {
                    if let point = recognizer.points.first { model.canvasTapped(at: point) }
                } else {
                    model.lassoDrawn(recognizer.points)
                    model.sweepEnded()
                }
            default:
                model.sweepCancelled()
            }
        }

        @objc func boxDragged(_ recognizer: UILongPressGestureRecognizer) {
            let point = recognizer.location(in: recognizer.view)
            switch recognizer.state {
            case .began:
                isAtOpeningViewport = false
                boxStart = point
            case .changed:
                guard let boxStart, model.canvasMode == .design else { return }
                if model.sweep != nil || hypot(point.x - boxStart.x, point.y - boxStart.y) > 8 {
                    model.boxDragged(from: boxStart, to: point)
                }
            default:
                boxStart = nil
                model.sweepEnded()
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === lasso, let view = other.view else { return false }
            return canvases.contains { view.isDescendant(of: $0) }
        }

        static func isInAnotherPresentation(_ touched: UIView?, than canvas: UIView) -> Bool {
            guard let touched, let window = canvas.window, touched.window === window else { return false }
            func branch(of view: UIView) -> UIView? {
                var view = view
                while let parent = view.superview, parent !== window { view = parent }
                return view.superview === window ? view : nil
            }
            guard let canvasBranch = branch(of: canvas) else { return false }
            return branch(of: touched) !== canvasBranch
        }

        func drawing(at point: CGPoint, tolerance: CGFloat) -> LayerNode.ID? {
            let areas = inkAreas ?? documentCanvas.drawing.strokes.map { ($0, $0.renderBounds) }
            inkAreas = areas
            let hit = areas.last { stroke, area in
                guard area.insetBy(dx: -tolerance, dy: -tolerance).contains(point) else { return false }
                return stroke.path.interpolatedPoints(by: .distance(4)).contains { sample in
                    let location = sample.location.applying(stroke.transform)
                    return hypot(location.x - point.x, location.y - point.y) <= tolerance + max(sample.size.width, sample.size.height) / 2
                }
            }
            return hit.flatMap { drawings.drawing(owning: $0.stroke.key) }
        }

        func drawing(owning keys: Set<Double>) -> LayerNode.ID? {
            let owners = Set(keys.compactMap { drawings.drawing(owning: $0) })
            return owners.count == 1 ? owners.first : nil
        }

        func deleteInk(_ keys: Set<Double>) {
            var drawing = documentCanvas.drawing
            let removed = drawing.strokes.filter { keys.contains(Self.key(for: $0)) }
            guard !removed.isEmpty else { return }
            drawing.strokes.removeAll { keys.contains(Self.key(for: $0)) }
            setDocumentDrawing(drawing)
        }

        private func setDocumentDrawing(_ drawing: PKDrawing) {
            isShowingDrawings = true
            documentCanvas.drawing = drawing
            isShowingDrawings = false
            inkAreas = nil
            followInk()
        }

        func removeSketch(_ keys: Set<Double>) {
            sketchCanvas.drawing.strokes.removeAll { keys.contains(Self.key(for: $0)) }
            model.sketchChanged(sketch())
            refresh()
        }

        func clearSketch() {
            sketchCanvas.drawing = PKDrawing()
            sketchStrokeCache.removeAll()
            model.sketchChanged([])
            refresh()
        }

        @discardableResult
        func appendSketch(_ strokes: [[CGPoint]]) -> Set<Double> {
            let added = makeStrokes(strokes, ink: PKInk(.monoline, color: UIColor(Theme.ink)), width: 2)
            guard !added.isEmpty else { return [] }
            sketchCanvas.drawing.strokes.append(contentsOf: added)
            refresh()
            model.sketchChanged(sketch())
            return Set(added.map(Self.key(for:)))
        }

        @discardableResult
        func appendInk(_ strokes: [[CGPoint]], ink: PKInk, width: CGFloat) -> Set<Double> {
            let added = makeStrokes(strokes, ink: ink, width: width)
            guard !added.isEmpty else { return [] }
            var drawing = documentCanvas.drawing
            drawing.strokes.append(contentsOf: added)
            setDocumentDrawing(drawing)
            return Set(added.map(Self.key(for:)))
        }

        func inkKeys(touching area: CGRect?) -> Set<Double> {
            let strokes = documentCanvas.drawing.strokes.filter { stroke in
                guard let area else { return true }
                return stroke.renderBounds.intersects(area)
            }
            return Set(strokes.map(Self.key(for:)))
        }

        var inkSummary: (count: Int, bounds: CGRect?) {
            let strokes = documentCanvas.drawing.strokes
            return (strokes.count, strokes.isEmpty ? nil : documentCanvas.drawing.bounds)
        }

        private func makeStrokes(_ strokes: [[CGPoint]], ink: PKInk, width: CGFloat) -> [PKStroke] {
            strokes.filter { !$0.isEmpty }.map { points in
                let controlPoints = points.enumerated().map { offset, point in
                    PKStrokePoint(
                        location: point, timeOffset: Double(offset) * 0.008, size: CGSize(width: width, height: width),
                        opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
                    )
                }
                return PKStroke(ink: ink, path: PKStrokePath(controlPoints: controlPoints, creationDate: InkGeometry.newStrokeDate()))
            }
        }

        private func sketch() -> [SketchStroke] {
            let result = sketchCanvas.drawing.strokes.map { stroke -> SketchStroke in
                let key = Self.key(for: stroke)
                let pointCount = stroke.path.count
                if let cached = sketchStrokeCache[key], cached.pointCount == pointCount { return cached.result }
                let sketchStroke = SketchStroke(
                    key: key,
                    points: stroke.path.interpolatedPoints(by: .distance(3)).map { $0.location.applying(stroke.transform) }
                )
                sketchStrokeCache[key] = (pointCount, sketchStroke)
                return sketchStroke
            }
            let keys = Set(sketchCanvas.drawing.strokes.map(Self.key(for:)))
            if sketchStrokeCache.count != keys.count { sketchStrokeCache = sketchStrokeCache.filter { keys.contains($0.key) } }
            return result
        }

        private static func key(for stroke: PKStroke) -> Double {
            stroke.key
        }
    }
}

@MainActor
private final class ZoomAnimation: NSObject {
    private let start: Viewport
    private let end: Viewport
    private let viewSize: CGSize
    private let step: (Viewport, _ isDone: Bool) -> Void
    private let began = CACurrentMediaTime()
    private let duration = 0.3
    private var link: CADisplayLink?

    init(from start: Viewport, to end: Viewport, viewSize: CGSize, step: @escaping (Viewport, Bool) -> Void) {
        self.start = start
        self.end = end
        self.viewSize = viewSize
        self.step = step
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick() {
        let progress = min((CACurrentMediaTime() - began) / duration, 1)
        guard progress < 1 else {
            stop()
            step(end, true)
            return
        }
        let eased = progress * progress * (3 - 2 * progress)
        let scale = start.scale * pow(end.scale / start.scale, eased)
        let middle = CGPoint(x: viewSize.width / 2, y: viewSize.height / 2)
        let from = start.canvasPoint(for: middle)
        let to = end.canvasPoint(for: middle)
        let center = CGPoint(x: from.x + (to.x - from.x) * eased, y: from.y + (to.y - from.y) * eased)
        step(.centered(on: center, scale: scale, in: viewSize), false)
    }
}

final class PaletteFlick: UIGestureRecognizer, UIGestureRecognizerDelegate {
    var isOnBar: (UITouch) -> Bool = { _ in false }
    var onFlick: () -> Void = {}
    private var began: (point: CGPoint, time: TimeInterval)?

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    static func isFlick(_ translation: CGSize) -> Bool {
        let (sideways, down) = (abs(translation.width), translation.height)
        return (sideways >= 50 && sideways > abs(down)) || (down >= 40 && down > sideways)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard began == nil, let touch = touches.first, let view, isOnBar(touch) else {
            if began == nil { state = .failed }
            return
        }
        began = (touch.location(in: view), touch.timestamp)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        defer {
            began = nil
            state = .failed
        }
        guard let began, let touch = touches.first, let view else { return }
        let ended = touch.location(in: view)
        guard touch.timestamp - began.time < 0.6 else { return }
        if Self.isFlick(CGSize(width: ended.x - began.point.x, height: ended.y - began.point.y)) { onFlick() }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        began = nil
        state = .failed
    }

    override func reset() {
        began = nil
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

final class LassoGestureRecognizer: UIGestureRecognizer {
    private(set) var points: [CGPoint] = []
    private(set) var isTap = false
    private weak var touch: UITouch?
    private let slop: CGFloat = 6

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard touch == nil, touches.count == 1, let first = touches.first else {
            if state == .possible {
                state = .failed
            } else {
                for extra in touches where extra !== touch { ignore(extra, for: event) }
            }
            return
        }
        touch = first
        isTap = false
        points = [first.location(in: view)]
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch), let start = points.first else { return }
        if state == .possible {
            let now = touch.location(in: view)
            guard hypot(now.x - start.x, now.y - start.y) > slop else { return }
            points.append(now)
            state = .began
        } else {
            let passed = event.coalescedTouches(for: touch) ?? [touch]
            points.append(contentsOf: passed.map { $0.location(in: view) })
            state = .changed
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        if state == .possible {
            isTap = true
            state = .ended
        } else {
            state = .ended
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        state = state == .possible ? .failed : .cancelled
    }

    override func reset() {
        super.reset()
        touch = nil
        points = []
    }
}

final class RestingFingerDetector: UIGestureRecognizer, UIGestureRecognizerDelegate {
    var onAllLifted: (() -> Void)?

    private struct Finger {
        weak var touch: UITouch?
        var start: CGPoint
        var hasStrayed = false
        var landed: ContinuousClock.Instant
    }

    private var down: [ObjectIdentifier: Finger] = [:]
    private let drift: CGFloat = 14
    private(set) var lastTouch: (landed: ContinuousClock.Instant, lifted: ContinuousClock.Instant)?

    init() {
        super.init(target: nil, action: nil)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    func fingers(in view: UIView) -> [CGPoint] {
        down.values.compactMap { finger in
            guard !finger.hasStrayed, let touch = finger.touch else { return nil }
            switch touch.phase {
            case .began, .moved, .stationary: return touch.location(in: view)
            default: return nil
            }
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        let now = ContinuousClock.now
        for touch in touches {
            down[ObjectIdentifier(touch)] = Finger(touch: touch, start: touch.location(in: view), landed: now)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            guard let finger = down[ObjectIdentifier(touch)], !finger.hasStrayed else { continue }
            let now = touch.location(in: view)
            if hypot(now.x - finger.start.x, now.y - finger.start.y) > drift {
                down[ObjectIdentifier(touch)]?.hasStrayed = true
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        let now = ContinuousClock.now
        for touch in touches {
            if let finger = down[ObjectIdentifier(touch)] { lastTouch = (finger.landed, now) }
        }
        lifted(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        lifted(touches)
    }

    private func lifted(_ touches: Set<UITouch>) {
        for touch in touches { down[ObjectIdentifier(touch)] = nil }
        guard down.isEmpty else { return }
        onAllLifted?()
        state = .failed
    }

    override func reset() {
        super.reset()
        down.removeAll()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

final class PencilDetector: UIGestureRecognizer, UIGestureRecognizerDelegate {
    var onPencil: ((UITouch) -> Void)?

    init() {
        super.init(target: nil, action: nil)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let pencil = touches.first(where: { $0.type == .pencil }) { onPencil?(pencil) }
        state = .failed
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}
