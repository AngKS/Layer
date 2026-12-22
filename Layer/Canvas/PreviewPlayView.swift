import SwiftUI

struct PreviewPlayView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let session = model.previewSession {
            ZStack {
                Color.black.opacity(0.28)
                    .contentShape(.rect)
                    .onTapGesture { model.stopPreview() }
                    .accessibilityHidden(true)
                FlowPlayer(tree: model.store.tree, session: playing(session), onClose: model.stopPreview)
                    .padding(.top, model.topBarBottom + 4)
                    .padding(.bottom, 24)
            }
            .onChange(of: model.store.treeScreen(session.shown) == nil) { _, isGone in
                if isGone { model.stopPreview() }
            }
        }
    }

    private func playing(_ session: PreviewPlay.Session) -> Binding<PreviewPlay.Session> {
        Binding(
            get: { model.previewSession ?? session },
            set: { if model.isPreviewing { model.previewSession = $0 } }
        )
    }
}
