@_weakLinked import AppIntents
import SwiftUI

struct CanvasScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var importReport: A2UIImportReport?

    var body: some View {
        let accent = Theme.accent.color
        let usesSheets = model.isCompactSizeClass
        let isInCall = model.isInVoiceCall
        ZStack(alignment: .topLeading) {
                LiveCanvasGrid()

                OnCanvas {
                    let tree = model.store.tree
                    let tokens = tree.settings.tokens
                    let showsNames = tree.settings.showsFrameNames
                    let raised = model.screensBeingDraggedFrom
                    ForEach(tree.screens) { screen in
                        ScreenView(screen: screen, device: tree.device(of: screen), tokens: tokens, showsName: showsNames,
                                   components: tree.components)
                            .equatable()
                            .offset(x: screen.origin.x, y: screen.origin.y)
                            .zIndex(raised.contains(screen.id) ? 1 : 0)
                            .transition(.blurReplace)
                    }
                    ForEach(tree.canvas) { node in
                        CanvasNodeView(node: node, tokens: tokens, components: tree.components)
                            .equatable()
                            .zIndex(node.kind == .drawing ? 3 : 2)
                            .transition(.blurReplace)
                    }
                }

                InkCanvas(
                    model: model, tool: model.canvasMode == .flow ? .select : model.tool, isLocked: model.isCanvasLocked,
                    hidesPalette: model.isPreviewing || (usesSheets && (model.isLayersOpen || model.isInspectorOpen)),
                    fingerDraws: model.fingerDraws,
                    watchesPencil: model.needsPencilDetector,
                    topInset: model.topBarBottom, undoManager: undoManager
                )

                OnCanvas {
                    ForEach(model.effects) { effect in
                        RetraceView(effect: effect, accent: accent)
                            .transition(.opacity)
                    }
                    ForEach(model.ghosts) { ghost in
                        GhostView(ghost: ghost)
                    }
                }
                .allowsHitTesting(false)

                if model.canvasMode == .design {
                    SelectionLayer()
                    HoverOutline()
                    HoverToolPreview()
                    SweepOutline()
                    SelectionActions()
                }
                FlowLayer()
                SqueezePalette()
                SuggestionPill()
                PenCursor(pen: model.pen)
                EdgeGlow(accent: accent, isActive: !model.effects.isEmpty)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onGeometryChange(for: CGSize.self, of: \.size) { model.canvasSize = $0 }
        .onContinuousHover(coordinateSpace: .local) { phase in
            if case .active = phase { model.pencilVoice.hovered() }
            guard !model.isHoveringList else { return }
            var target: CanvasSelection?
            var point: CGPoint?
            if case .active(let hover) = phase, hover.y > model.topBarBottom,
               !model.chromeFrames.values.contains(where: { $0.contains(hover) }) {
                point = hover
                if model.tool == .select {
                    target = model.hoverTarget(at: hover).map { model.pickTarget($0) }
                }
            }
            if model.hovered != target { model.hovered = target }
            let preview = model.tool == .hand || model.hoveredHandle != nil ? point : nil
            if model.hoverPoint != preview { model.hoverPoint = preview }
            if point == nil, model.hoveredHandle != nil { model.hoveredHandle = nil }
        }
        .background { WindowSqueeze() }
        .modifier(CanvasDrops(model: model, report: $importReport))
        .ignoresSafeArea()
        .overlay(alignment: .bottom) {
            if !isInCall {
                GenerationStatus()
                    .reportsChromeFrame("generation", to: model)
                    .padding(.bottom, 20)
                    .animation(.smooth(duration: 0.3), value: model.generation == nil)
            }
        }
        .overlay(alignment: .top) {
            VStack(spacing: 12) {
                TopBar()
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { model.topBarBottom = $0 }
                    .reportsChromeFrame("top bar", to: model)
                DescribeScreenPrompt()
                    .animation(.smooth(duration: 0.3), value: model.isWaitingForAFirstScreen)
                if !usesSheets {
                    HStack(alignment: .top, spacing: 12) {
                        if model.isLayersOpen {
                            LayersPanel(maxHeight: panelRoom)
                                .reportsChromeFrame("layers", to: model)
                                .transition(.move(edge: .leading).combined(with: .opacity))
                        }
                        Spacer(minLength: 0)
                        if model.isInspectorOpen {
                            StylePanel(maxHeight: panelRoom)
                                .accessibilityElement(children: .contain)
                                .accessibilityIdentifier("Format panel")
                                .reportsChromeFrame(AppModel.formatChrome, to: model)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                }
            }
            .padding(.horizontal, usesSheets ? 12 : 20)
            .padding(.top, 12)
        }
        .onChange(of: sizeClass, initial: true) { _, sizeClass in
            model.isCompactSizeClass = sizeClass == .compact
        }
        .sheet(isPresented: sheet(\.isLayersOpen)) {
            PanelSheet(model: model) { LayersPanel(isSheet: true) }
        }
        .sheet(isPresented: sheet(\.isInspectorOpen)) {
            PanelSheet(model: model) { StylePanel(isSheet: true) }
        }
        .sheet(isPresented: Binding(get: { model.flowShare.isSheetOpen }, set: { model.flowShare.isSheetOpen = $0 })) {
            FlowShareSheet()
                .environment(model)
        }
        .fullScreenCover(isPresented: Binding(get: { model.isPreviewing }, set: { if !$0 { model.stopPreview() } })) {
            PreviewPlayView(start: model.previewStart)
                .environment(model)
                .environment(model.images)
        }
        .overlay {
            if usesSheets {
                VStack(alignment: .trailing, spacing: 12) {
                    phoneButton
                    viewControls
                }
                .modifier(BottomCorner(edge: .trailing))
            } else {
                viewControls
                    .modifier(BottomCorner(edge: .leading))
                phoneButton
                    .modifier(BottomCorner(edge: .trailing))
            }
        }
        .overlay(alignment: .bottom) {
            CallPill()
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
        }
        .overlay {
            PencilVoiceLayer()
                .ignoresSafeArea()
        }
        .modifier(CanvasEvents(model: model, undoManager: undoManager))
        .onEscape { model.escape() }
    }

    @ViewBuilder private var phoneButton: some View {
        if model.isCompactWidth, model.offersVoiceMode {
            PhoneButton()
                .reportsChromeFrame("phone button", to: model)
                .transition(.opacity)
        }
    }

    @ViewBuilder private var viewControls: some View {
        if !model.isInVoiceCall {
            ViewControls()
                .reportsChromeFrame("view controls", to: model)
                .transition(.opacity)
        }
    }

    private var panelRoom: CGFloat {
        max(model.canvasSize.height - model.topBarBottom - 12 - 96, 180)
    }

    private func sheet(_ isOpen: ReferenceWritableKeyPath<AppModel, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.panelIsASheet && model[keyPath: isOpen] },
            set: { model[keyPath: isOpen] = $0 }
        )
    }
}

private struct CanvasDrops: ViewModifier {
    let model: AppModel
    @Binding var report: A2UIImportReport?

    func body(content: Content) -> some View {
        content
            .dropDestination(for: CanvasDrop.DroppedText.self) { items, location in
                switch CanvasDrop.payload(ofDropped: items) {
                case .assets(let ids):
                    withAnimation(.smooth(duration: 0.3)) {
                        for (index, asset) in ids.compactMap(AssetLibrary.asset(id:)).enumerated() {
                            let offset = CGFloat(index) * 24
                            model.dropAsset(asset, at: CGPoint(x: location.x + offset, y: location.y + offset))
                        }
                    }
                    return true
                case .a2ui(let data):
                    let point = model.viewport.canvasPoint(for: location)
                    Task { report = await model.importA2UI(data, near: point) }
                    return true
                case .tooLarge:
                    report = A2UIImportReport(screens: [], diagnostics: [A2UIImporter.tooLarge])
                    return true
                case nil:
                    return false
                }
            }
            .pasteDestination(for: String.self) { strings in
                guard case .a2ui(let data)? = CanvasDrop.payload(of: strings) else { return }
                Task { report = await model.importA2UI(data) }
            } validator: { strings in
                strings.filter(A2UIImporter.looksLikeA2UI)
            }
            .a2uiImportSheet($report)
    }
}

private struct CanvasEvents: ViewModifier {
    let model: AppModel
    let undoManager: UndoManager?

    func body(content: Content) -> some View {
        content
        .onReceive(NotificationCenter.default.publisher(for: UIScene.didEnterBackgroundNotification)) { note in
            if let scene = note.object as? UIScene, scene === model.ink?.windowScene { model.windowLeftTheScreen() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            model.windowLeftTheScreen()
        }
        .alert("Voice Mode", isPresented: Binding(
            get: { model.voiceNotice != nil },
            set: { if !$0 { model.voiceNotice = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.voiceNotice ?? "")
        }
        .background(model.store.canvas.resolvedBackground.color)
        .appEntityUIElements { [model] context in model.onscreenEntities(context) }
        .appEntityIdentifier(model.designEntityIdentifier)
        .background { Color.clear.modifier(ImagePlaygroundPresenter()) }
        .alert("Couldn't Undo", isPresented: Binding(
            get: { model.undoNotice != nil },
            set: { if !$0 { model.undoNotice = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.undoNotice ?? "")
        }
        .alert("Couldn't Add the Screen", isPresented: Binding(
            get: { model.screenNotice != nil },
            set: { if !$0 { model.screenNotice = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.screenNotice ?? "")
        }
        .alert("Couldn't Add It", isPresented: Binding(
            get: { model.addNotice != nil },
            set: { if !$0 { model.addNotice = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.addNotice ?? "")
        }
        .alert(model.keptVersionsNoticeTitle, isPresented: Binding(
            get: { model.keptVersionsNotice != nil },
            set: { if !$0 { model.keptVersionsNotice = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.keptVersionsNotice ?? "")
        }
        .onChange(of: undoManager, initial: true) { _, undoManager in
            model.store.undoManager = undoManager
        }
        .task {
            model.engine.prepare()
            #if DEBUG
            await DemoScript.runIfRequested(on: model)
            await VoiceDemo.runIfRequested(on: model)
            #endif
        }
    }
}

private struct PanelSheet<Content: View>: View {
    let model: AppModel
    @ViewBuilder var content: Content
    @State private var detent = PresentationDetent.medium

    var body: some View {
        content
            .background {
                WindowFrameReporter(name: AppModel.panelSheetChrome, model: model)
                SheetSqueeze(model: model)
            }
            .environment(model)
            .environment(model.images)
            .presentationDetents([.medium, .large], selection: $detent)
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
            .presentationDragIndicator(.visible)
    }
}

struct WindowFrameReporter: UIViewRepresentable {
    let name: String
    let model: AppModel

    func makeUIView(context: Context) -> ReportingView {
        let view = ReportingView()
        view.isUserInteractionEnabled = false
        view.report = { [weak model] frame in model?.chromeFrames[name] = frame }
        return view
    }

    func updateUIView(_ view: ReportingView, context: Context) {
        view.reportFrame()
    }

    static func dismantleUIView(_ view: ReportingView, coordinator: ()) {
        view.report(nil)
    }

    final class ReportingView: UIView {
        var report: (CGRect?) -> Void = { _ in }
        private var reported: CGRect?

        override func layoutSubviews() {
            super.layoutSubviews()
            reportFrame()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            reportFrame()
        }

        func reportFrame() {
            let frame = window.map { convert(bounds, to: $0) }
            guard frame != reported else { return }
            reported = frame
            report(frame)
        }
    }
}

private struct BottomCorner: ViewModifier {
    let edge: HorizontalEdge

    func body(content: Content) -> some View {
        content
            .padding(edge == .leading ? .leading : .trailing, 20)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge == .leading ? .bottomLeading : .bottomTrailing)
    }
}

private struct WindowSqueeze: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let router = model.squeezeRouter
        let isOn = router.windowHandlerIsOn
        ZStack {
            PencilBridge(scrubber: model.scrubber)
            Color.black.opacity(0.001)
                .modifier(Squeezable(router: router, isOn: isOn))
        }
        .onChange(of: isOn, initial: true) { _, isOn in
            VoiceLog.log.info("pencil: the window's squeeze handler is \(isOn ? "on" : "off", privacy: .public)")
            if !isOn { router.failed() }
        }
        .onDisappear { router.failed() }
    }
}

private struct SheetSqueeze: View {
    let model: AppModel

    var body: some View {
        let router = model.squeezeRouter
        let isOn = router.sheetHandlerIsOn
        Color.black.opacity(0.001)
            .modifier(Squeezable(router: router, isOn: isOn, offset: { router.sheetOrigin }))
            .onChange(of: isOn) { _, isOn in
                VoiceLog.log.info("pencil: the panel sheet's squeeze handler is \(isOn ? "on" : "off", privacy: .public)")
                if !isOn { router.failed() }
            }
            .onDisappear { if isOn { router.failed() } }
    }
}

struct Squeezable: ViewModifier {
    let router: SqueezeRouter
    let isOn: Bool
    var offset: () -> CGPoint = { .zero }

    func body(content: Content) -> some View {
        if isOn {
            content.onPencilSqueeze { phase in
                switch phase {
                case .active(let value):
                    let pose = value.hoverPose
                    router.began(at: SqueezeRouter.windowPoint(pose?.location, offsetBy: offset()), azimuth: pose?.azimuth, roll: pose?.roll)
                case .ended:
                    router.ended()
                case .failed:
                    router.failed()
                }
            }
        } else {
            content
        }
    }
}

private struct HoverOutline: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let target = model.hovered, model.selection?.contains(target) != true,
           let canvasShape = model.store.canvasShape(of: target) {
            let shape = model.viewport.viewShape(for: canvasShape)
            let outer = shape.rect.insetBy(dx: -3, dy: -3)
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Theme.accent.color.opacity(0.55), lineWidth: 1.5)
                .background(Theme.accent.color.opacity(0.05), in: .rect(cornerRadius: 6, style: .continuous))
                .frame(width: outer.width, height: outer.height)
                .rotationEffect(.degrees(shape.degrees))
                .position(x: outer.midX, y: outer.midY)
                .allowsHitTesting(false)
                .transition(.opacity)
                .animation(.easeOut(duration: 0.12), value: target)
        }
    }
}

private struct SweepOutline: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.sweep {
        case .lasso(let points):
            if let first = points.first {
                Path { path in
                    path.move(to: first)
                    for point in points.dropFirst() { path.addLine(to: point) }
                    path.closeSubpath()
                }
                .fill(Theme.accent.color.opacity(0.06))
                .allowsHitTesting(false)
                Path { path in
                    path.move(to: first)
                    for point in points.dropFirst() { path.addLine(to: point) }
                }
                .stroke(Theme.accent.color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round, dash: [6, 5]))
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel("Lasso")
            }
        case .box(let start, let end):
            let rect = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Theme.accent.color.opacity(0.08))
                .strokeBorder(Theme.accent.color.opacity(0.8), lineWidth: 1)
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel("Selection box")
        case nil:
            EmptyView()
        }
    }
}

private struct LiveCanvasGrid: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        CanvasGrid(viewport: model.viewport, settings: model.store.canvas)
    }
}

extension View {
    func reportsChromeFrame(_ name: String, to model: AppModel, shapeOnly: Bool = false) -> some View {
        self
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                if !shapeOnly { model.chromeFrames[name] = frame }
            }
            .onDisappear { model.chromeFrames[name] = nil }
    }
}

extension EnvironmentValues {
    @Entry var isCanvasZooming = false
}

private struct OnCanvas<Content: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var displayScale
    @ViewBuilder var content: Content

    var body: some View {
        let viewport = model.viewport
        Color.clear.overlay(alignment: .topLeading) {
            ZStack(alignment: .topLeading) { content }
                .fixedSize()
            .environment(\.displayScale, displayScale * min(max(model.settledScale, 1), 2))
            .environment(\.isCanvasZooming, abs(model.zoomScale - model.settledScale) > 0.001)
                .scaleEffect(viewport.scale, anchor: .topLeading)
                .offset(x: -viewport.offset.x, y: -viewport.offset.y)
        }
    }
}
