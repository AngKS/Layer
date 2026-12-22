import SwiftUI

struct FlowPlayerView: View {
    let bundle: FlowPrototypeBundle
    let onClose: () -> Void
    @State private var session: PreviewPlay.Session?

    var body: some View {
        let tree = bundle.tree
        ZStack {
            Color.black.opacity(0.92).ignoresSafeArea()
            if let playing = session {
                FlowPlayer(tree: tree, session: Binding(get: { session ?? playing }, set: { session = $0 }), onExit: onClose)
            } else if tree.screens.isEmpty {
                VStack(spacing: 16) {
                    Text("This prototype has no screens.")
                        .foregroundStyle(.white)
                    Button("Close", action: onClose).buttonStyle(.borderedProminent)
                }
            }
        }
        .onAppear {
            if session == nil, let start = PreviewPlay.startScreen(in: tree, selectedScreenID: nil) {
                session = PreviewPlay.start(on: start)
            }
        }
    }
}
