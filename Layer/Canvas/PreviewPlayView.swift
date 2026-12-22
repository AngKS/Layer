import SwiftUI

struct PreviewPlayView: View {
    @Environment(AppModel.self) private var model
    @State private var session: PreviewPlay.Session?

    init(start: UUID?) {
        _session = State(initialValue: start.map(PreviewPlay.start(on:)))
    }

    var body: some View {
        if let playing = session {
            FlowPlayer(tree: model.store.tree, session: Binding(get: { session ?? playing }, set: { session = $0 }), onExit: model.stopPreview)
                .onChange(of: model.store.treeScreen(playing.shown) == nil) { _, isGone in
                    if isGone { model.stopPreview() }
                }
        }
    }
}
