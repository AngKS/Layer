import SwiftUI

struct FlowPlayerView: View {
    let bundle: FlowPrototypeBundle
    var onClose: (() -> Void)?
    @State private var session: PreviewPlay.Session?
    @State private var pressed: UUID?
    @State private var showsHotspots = false

    var body: some View {
        let tree = bundle.tree
        ZStack {
            Color.black.opacity(0.92).ignoresSafeArea()
            if let session, let shown = screen(session.shown, in: tree), let underlying = screen(session.underlying, in: tree) {
                VStack(spacing: 16) {
                    chrome(session: session)
                    FlowPlayerStage(session: session, shown: shown, underlying: underlying, tree: tree,
                                    pressed: pressed, showsHotspots: showsHotspots,
                                    onTap: { tapped($0, tree: tree) },
                                    onEmpty: flashHotspots,
                                    onDismiss: dismiss)
                }
                .padding(.vertical, 20)
            } else {
                Text("This prototype has no screens.")
                    .foregroundStyle(.white)
            }
        }
        .onAppear {
            if session == nil, let start = PreviewPlay.startScreen(in: tree, selectedScreenID: bundle.startScreenID) {
                session = PreviewPlay.start(on: start)
            }
        }
    }

    private func chrome(session: PreviewPlay.Session) -> some View {
        HStack {
            if session.canGoBack {
                Button("Back") { dismiss() }
                    .frame(minWidth: 44, minHeight: 44)
            }
            Spacer()
            if let title = bundle.title, !title.isEmpty {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            Spacer()
            if let onClose {
                Button("Done") { onClose() }
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        .padding(.horizontal, 20)
        .foregroundStyle(.white)
    }

    private func screen(_ id: UUID, in tree: TreeContent) -> TreeScreen? {
        tree.screens.first { $0.id == id }
    }

    private func tapped(_ target: PreviewPlay.Target, tree: TreeContent) {
        guard var session else { return }
        showsHotspots = false
        pressed = target.node.id
        if PreviewPlay.isStateful(target.node) {
            session = PreviewPlay.toggling(target, in: session, documentOn: target.node.content.isOn)
        }
        if let interaction = target.node.interaction {
            session = PreviewPlay.applying(interaction, to: session, screens: tree.screens)
        }
        self.session = session
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(160))
            if pressed == target.node.id { pressed = nil }
        }
    }

    private func flashHotspots() {
        showsHotspots = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            showsHotspots = false
        }
    }

    private func dismiss() {
        guard var session else { return }
        session = PreviewPlay.applying(.dismiss(transition: session.transition), to: session, screens: bundle.screens)
        self.session = session
    }
}

private struct FlowPlayerStage: View {
    let session: PreviewPlay.Session
    let shown: TreeScreen
    let underlying: TreeScreen
    let tree: TreeContent
    let pressed: UUID?
    let showsHotspots: Bool
    let onTap: (PreviewPlay.Target) -> Void
    let onEmpty: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let liveShown = PreviewPlay.applyingLive(session, to: shown, components: tree.components)
        let liveUnder = PreviewPlay.applyingLive(session, to: underlying, components: tree.components)
        GeometryReader { proxy in
            let device = tree.device(of: shown)
            let scale = min(proxy.size.width / max(device.size.width, 1), proxy.size.height / max(device.size.height, 1), 1)
            ZStack {
                screen(liveUnder, interactive: !session.presentsModal)
                if session.presentsModal {
                    modal(liveShown)
                } else {
                    screen(liveShown, interactive: true)
                        .id(session.stack)
                        .transition(transition)
                }
            }
            .scaleEffect(scale)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .animation(animation, value: session.shown)
        }
    }

    private var animation: Animation? {
        let transition = session.transition
        if transition.animation == .instant { return nil }
        switch transition.easing {
        case .spring: return .spring(duration: transition.duration)
        case .easeInOut: return .easeInOut(duration: transition.duration)
        case .easeOut: return .easeOut(duration: transition.duration)
        case .easeIn: return .easeIn(duration: transition.duration)
        case .linear: return .linear(duration: transition.duration)
        }
    }

    private var transition: AnyTransition {
        switch session.transition.animation {
        case .system, .slideLeft: .asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading))
        case .slideRight: .asymmetric(insertion: .move(edge: .leading), removal: .move(edge: .trailing))
        case .slideUp: .move(edge: .bottom)
        case .dissolve: .opacity
        case .instant: .identity
        }
    }

    private func modal(_ screen: TreeScreen) -> some View {
        let device = tree.device(of: screen)
        return ZStack(alignment: .bottom) {
            if session.sheet != nil {
                Color.black.opacity(0.18)
                self.screen(screen, interactive: true)
                    .clipShape(.rect(cornerRadius: device.cornerRadius, style: .continuous))
                    .padding(.top, 48)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                self.screen(screen, interactive: true)
                    .transition(.opacity)
            }
        }
    }

    private func screen(_ screen: TreeScreen, interactive: Bool) -> some View {
        ScreenView(screen: screen, device: tree.device(of: screen), tokens: tree.settings.tokens, showsName: false,
                   components: tree.components)
            .overlay {
                if interactive {
                    FlowPlayerTapLayer(screen: screen, session: session, components: tree.components,
                                       onTap: onTap, onEmpty: onEmpty, onDismiss: onDismiss)
                }
            }
            .overlay {
                if showsHotspots {
                    FlowPlayerHotspots(screen: screen, components: tree.components)
                }
            }
            .scaleEffect(pressed == nil ? 1 : 0.997)
    }
}

private struct FlowPlayerHotspots: View {
    let screen: TreeScreen
    let components: [UserComponent]

    var body: some View {
        let nodes = FlowGeometry.wiredNodes(on: screen, components: components)
        ZStack(alignment: .topLeading) {
            ForEach(nodes) { item in
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.blue.opacity(0.9), lineWidth: 2)
                    .background(Color.blue.opacity(0.12), in: .rect(cornerRadius: 8, style: .continuous))
                    .frame(width: item.frame.width * screen.scale, height: item.frame.height * screen.scale)
                    .offset(x: item.frame.minX * screen.scale, y: item.frame.minY * screen.scale)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct FlowPlayerTapLayer: View {
    let screen: TreeScreen
    let session: PreviewPlay.Session
    let components: [UserComponent]
    let onTap: (PreviewPlay.Target) -> Void
    let onEmpty: () -> Void
    let onDismiss: () -> Void
    @State private var dragStart: CGPoint?

    var body: some View {
        Color.clear
            .contentShape(.rect)
            .gesture(SpatialTapGesture().onEnded { event in
                let point = CGPoint(x: event.location.x / max(screen.scale, 0.001), y: event.location.y / max(screen.scale, 0.001))
                if let target = PreviewPlay.hit(point, in: screen.root, components: components) {
                    onTap(target)
                } else {
                    onEmpty()
                }
            })
            .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { value in
                if dragStart == nil { dragStart = value.startLocation }
            }.onEnded { value in
                let start = dragStart ?? value.startLocation
                dragStart = nil
                if session.presentsModal, PreviewPlay.swipeDown(translation: value.translation) {
                    onDismiss()
                } else if session.canGoBack, PreviewPlay.swipeBack(from: start, translation: value.translation) {
                    onDismiss()
                }
            })
    }
}
