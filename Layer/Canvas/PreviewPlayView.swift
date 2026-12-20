import SwiftUI

struct PreviewPlayView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isPreviewing, let session = model.previewSession,
           let screen = model.store.tree.screens.first(where: { $0.id == session.shown }) {
            let tree = model.store.tree
            ZStack {
                Color.black.opacity(0.28).ignoresSafeArea()
                    .onTapGesture { model.stopPreview() }
                VStack(spacing: 16) {
                    HStack {
                        if session.stack.count > 1 || session.sheet != nil {
                            Button("Back") {
                                var next = session
                                next = PreviewPlay.applying(.dismiss, to: next, screens: tree.screens)
                                model.previewSession = next
                            }
                            .frame(minWidth: 44, minHeight: 44)
                        }
                        Spacer()
                        Button("Done") { model.stopPreview() }
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .padding(.horizontal, 20)
                    ScreenView(screen: screen, device: tree.device(of: screen), tokens: tree.settings.tokens, showsName: false,
                               components: tree.components)
                        .overlay {
                            PreviewTapLayer(screen: screen)
                        }
                }
            }
        }
    }
}

private struct PreviewTapLayer: View {
    @Environment(AppModel.self) private var model
    let screen: TreeScreen

    var body: some View {
        Color.clear
            .contentShape(.rect)
            .gesture(SpatialTapGesture().onEnded { event in
                if let node = hit(event.location, in: screen.root) {
                    model.previewTapped(node)
                }
            })
    }

    private func hit(_ point: CGPoint, in node: LayerNode) -> LayerNode? {
        for child in node.children.reversed() where !child.isHidden {
            if child.frame.contains(point), let found = hit(point, in: child) ?? (child.interaction != nil ? child : nil) {
                return found
            }
            if child.frame.contains(point), child.interaction != nil { return child }
        }
        return node.interaction != nil && node.frame.contains(point) ? node : nil
    }
}
