import Combine
import SwiftUI

struct ZoomControl: View {
    @Environment(AppModel.self) private var model
    var isBare = false
    @State private var frame = CGRect.zero
    @State private var showsMenu = false
    @State private var wasHeld = false
    @State private var requestedStop: CGFloat?
    @GestureState private var isHeld = false

    var body: some View {
        let percent = Int((model.zoomScale * 100).rounded())
        let scrubber = model.scrubber
        Button {
            if wasHeld { wasHeld = false } else { showsMenu = true }
        } label: {
            HStack(spacing: 4) {
                if model.isCanvasLocked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .semibold))
                }
                Text("\(percent)%")
                    .font(.system(size: 17, weight: .medium).monospacedDigit())
            }
            .foregroundStyle(.primary)
            .frame(minWidth: 60)
            .frame(height: 44)
            .contentShape(.rect)
        }
        .popover(isPresented: $showsMenu, arrowEdge: .bottom) {
            ZoomMenu(model: model) { showsMenu = false }
                .presentationCompactAdaptation(.popover)
        }
        .accessibilityLabel("Zoom")
        .accessibilityValue(model.isCanvasLocked ? "\(percent) percent, canvas locked" : "\(percent) percent")
        .accessibilityAdjustableAction { direction in
            let stop = ZoomStops.step(
                from: model.zoomScale, requested: requestedStop,
                isGliding: model.ink?.isGliding ?? false, by: direction == .increment ? 1 : -1
            )
            requestedStop = stop
            model.ink?.zoom(to: stop)
        }
        .accessibilityAction(.default) {
            wasHeld = false
            showsMenu = true
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active: ZoomStops.hover(scrubber, frame: frame) { target }
            case .ended: scrubber.forgetHovered(.zoom)
            }
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: PencilVoice.holdThreshold / .seconds(1))
                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
                .updating($isHeld) { value, isHeld, _ in
                    if case .second(true, _) = value { isHeld = true }
                }
                .onChanged { value in
                    switch value {
                    case .first:
                        wasHeld = false
                    case .second(true, let drag):
                        wasHeld = true
                        scrubber.fingerDragged(target, by: drag?.translation.width ?? 0)
                    case .second:
                        break
                    }
                }
        )
        .onChange(of: isHeld) { _, held in if !held { scrubber.fingerLifted(.zoom) } }
        .onDisappear {
            scrubber.fingerLifted(.zoom)
            scrubber.forgetHovered(.zoom)
        }
        .buttonStyle(ZoomButton(isHeld: isHeld))
        .modifier(ControlCapsule(isBare: isBare, axis: .horizontal))
    }

    private var target: Scrubber.Target {
        ZoomStops.target(frame: frame, current: { model.zoomScale }, zoom: { model.ink?.zoom(to: $0) })
    }
}

private struct ZoomMenu: View {
    let model: AppModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(ZoomStops.menuLevels.reversed(), id: \.self) { level in
                row("\(level)%") { model.ink?.zoom(to: CGFloat(level) / 100) }
            }
            Divider()
                .padding(.vertical, 4)
            row("Zoom to Fit Content", symbol: "arrow.up.left.and.arrow.down.right") { model.ink?.zoomToFit() }
            row("Lock Canvas", symbol: "lock", isOn: model.isCanvasLocked) { model.isCanvasLocked.toggle() }
        }
        .padding(.vertical, 6)
        .frame(width: 240)
    }

    private func row(_ title: String, symbol: String? = nil, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            action()
            close()
        } label: {
            HStack(spacing: 10) {
                if let symbol {
                    Image(systemName: symbol)
                        .frame(width: 20)
                }
                Text(title)
                Spacer(minLength: 8)
                if isOn {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(ZoomMenuRow())
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct ZoomButton: ButtonStyle {
    let isHeld: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed && !isHeld ? 0.4 : 1)
    }
}

private struct ZoomMenuRow: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .background(Color.primary.opacity(configuration.isPressed ? 0.08 : 0))
    }
}

private struct ControlCapsule: ViewModifier {
    let isBare: Bool
    let axis: Axis

    func body(content: Content) -> some View {
        if isBare {
            content
        } else {
            content
                .padding(axis == .horizontal ? .horizontal : .vertical, 4)
                .glassEffect(.regular, in: .capsule)
        }
    }
}

struct ViewControls: View {
    var body: some View {
        HStack(spacing: 0) {
            UndoControl(axis: .horizontal, isBare: true)
            ZoomControl(isBare: true)
        }
        .modifier(ControlCapsule(isBare: false, axis: .horizontal))
        .overlay(alignment: .topLeading) { ZoomRuler() }
    }
}

private struct ZoomRuler: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let scrubber = model.scrubber
        let isUp = scrubber.target?.owner == .zoom
        ZStack(alignment: .bottomLeading) {
            if let target = scrubber.target, target.owner == .zoom {
                ScrubberRuler(
                    value: scrubber.value, text: target.shown(scrubber.value),
                    spacing: target.pointsPerStep, isMajor: target.isMajor
                )
                    .frame(width: max(min(280, model.canvasSize.width - 40), 0))
                    .fixedSize()
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomLeading)))
            }
        }
        .alignmentGuide(.top) { $0[.bottom] + 8 }
        .animation(.snappy(duration: 0.18), value: isUp)
        .allowsHitTesting(false)
    }
}

struct UndoControl: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @State private var canUndo = false
    @State private var canRedo = false
    var axis = Axis.vertical
    var isBare = false

    var body: some View {
        let layout = axis == .vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        ZStack {
            if canUndo || canRedo {
                layout {
                    if canUndo {
                        button("arrow.uturn.backward", label: "Undo") {
                            model.prepareHistoryMove()
                            undoManager?.undo()
                        }
                    }
                    if canRedo {
                        button("arrow.uturn.forward", label: "Redo") {
                            model.prepareHistoryMove()
                            undoManager?.redo()
                        }
                    }
                    if isBare {
                        Rectangle()
                            .fill(.separator)
                            .frame(width: axis == .horizontal ? 1 : 22, height: axis == .horizontal ? 22 : 1)
                            .padding(axis == .horizontal ? .horizontal : .vertical, 3)
                    }
                }
                .buttonStyle(.plain)
                .modifier(ControlCapsule(isBare: isBare, axis: axis))
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .onReceive(undoChanges) { _ in refresh() }
        .onAppear { refresh() }
        .onChange(of: undoManager) { refresh() }
    }

    private func refresh() {
        let (undo, redo) = (undoManager?.canUndo ?? false, undoManager?.canRedo ?? false)
        guard undo != canUndo || redo != canRedo else { return }
        withAnimation(.smooth(duration: 0.25)) {
            canUndo = undo
            canRedo = redo
        }
    }

    private func button(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.smooth(duration: 0.3)) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(label)
        .transition(.opacity.combined(with: .scale(scale: 0.6)))
    }

    private var undoChanges: some Publisher<Notification, Never> { Self.changes(of: undoManager) }

    static func changes(of undoManager: UndoManager?) -> some Publisher<Notification, Never> {
        let center = NotificationCenter.default
        return center.publisher(for: .NSUndoManagerDidCloseUndoGroup, object: undoManager)
            .merge(with: center.publisher(for: .NSUndoManagerDidUndoChange, object: undoManager))
            .merge(with: center.publisher(for: .NSUndoManagerDidRedoChange, object: undoManager))
            .merge(with: center.publisher(for: DesignStore.historyDidChange, object: undoManager))
    }
}
