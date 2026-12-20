import SwiftUI

struct PreviewPlayView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isPreviewing, let session = model.previewSession,
           let shown = screen(session.shown), let underlying = screen(session.underlying) {
            let tree = model.store.tree
            ZStack {
                Color.black.opacity(0.28).ignoresSafeArea()
                    .onTapGesture { model.stopPreview() }
                VStack(spacing: 16) {
                    chrome(session: session, tree: tree)
                    PreviewStage(session: session, shown: shown, underlying: underlying, tree: tree)
                }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: model.previewPressed)
        }
    }

    private func chrome(session: PreviewPlay.Session, tree: TreeContent) -> some View {
        HStack {
            if session.canGoBack {
                Button("Back") { model.previewDismissed() }
                    .frame(minWidth: 44, minHeight: 44)
            }
            Spacer()
            Button("Done") { model.stopPreview() }
                .frame(minWidth: 44, minHeight: 44)
        }
        .padding(.horizontal, 20)
    }

    private func screen(_ id: UUID) -> TreeScreen? {
        model.store.tree.screens.first { $0.id == id }
    }
}

private struct PreviewStage: View {
    @Environment(AppModel.self) private var model
    let session: PreviewPlay.Session
    let shown: TreeScreen
    let underlying: TreeScreen
    let tree: TreeContent

    var body: some View {
        let liveShown = PreviewPlay.applyingLive(session, to: shown, components: tree.components)
        let liveUnder = PreviewPlay.applyingLive(session, to: underlying, components: tree.components)
        ZStack {
            previewScreen(liveUnder, interactive: !session.presentsModal)
            if session.presentsModal {
                modal(liveShown)
            } else if shown.id != underlying.id {
                previewScreen(liveShown, interactive: true)
                    .transition(transition)
            } else {
                previewScreen(liveShown, interactive: true)
                    .id(session.stack)
                    .transition(transition)
            }
        }
        .animation(animation, value: session.shown)
        .animation(animation, value: session.stack)
        .animation(animation, value: session.sheet)
        .animation(animation, value: session.cover)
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
        case .slideRight: .asymmetric(insertion: .move(edge: .leading), removal: .move(edge: trailingRemoval))
        case .slideUp: .move(edge: .bottom)
        case .dissolve: .opacity
        case .instant: .identity
        }
    }

    private var trailingRemoval: Edge { .trailing }

    private func modal(_ screen: TreeScreen) -> some View {
        let device = tree.device(of: screen)
        return ZStack(alignment: .bottom) {
            if session.sheet != nil {
                Color.black.opacity(0.18)
                previewScreen(screen, interactive: true)
                    .clipShape(.rect(cornerRadius: device.cornerRadius, style: .continuous))
                    .padding(.top, 48)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                previewScreen(screen, interactive: true)
                    .transition(.opacity)
            }
        }
    }

    private func previewScreen(_ screen: TreeScreen, interactive: Bool) -> some View {
        ScreenView(screen: screen, device: tree.device(of: screen), tokens: tree.settings.tokens, showsName: false,
                   components: tree.components)
            .overlay {
                if interactive {
                    PreviewTapLayer(screen: screen)
                }
            }
            .overlay {
                PreviewHotspots(screen: screen)
            }
            .scaleEffect(model.previewPressed == nil ? 1 : 0.997)
    }
}

private struct PreviewHotspots: View {
    @Environment(AppModel.self) private var model
    let screen: TreeScreen

    var body: some View {
        if model.previewHotspots {
            let nodes = FlowGeometry.wiredNodes(on: screen, components: model.store.tree.components)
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
            .transition(.opacity)
        }
    }
}

private struct PreviewTapLayer: View {
    @Environment(AppModel.self) private var model
    let screen: TreeScreen
    @State private var dragStart: CGPoint?

    var body: some View {
        Color.clear
            .contentShape(.rect)
            .gesture(SpatialTapGesture().onEnded { event in
                let point = CGPoint(x: event.location.x / max(screen.scale, 0.001), y: event.location.y / max(screen.scale, 0.001))
                if let target = PreviewPlay.hit(point, in: screen.root, components: model.store.tree.components) {
                    model.previewTapped(target)
                } else {
                    model.previewTappedEmpty()
                }
            })
            .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { value in
                if dragStart == nil { dragStart = value.startLocation }
            }.onEnded { value in
                let start = dragStart ?? value.startLocation
                dragStart = nil
                let session = model.previewSession
                if session?.presentsModal == true, PreviewPlay.swipeDown(translation: value.translation) {
                    model.previewDismissed()
                } else if session?.canGoBack == true, PreviewPlay.swipeBack(from: start, translation: value.translation) {
                    model.previewDismissed()
                }
            })
    }
}
