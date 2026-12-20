import SwiftUI

@main
struct LayerClipApp: App {
    var body: some Scene {
        WindowGroup {
            ClipRootView()
        }
    }
}

struct ClipRootView: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 12) {
                Text("Layer")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(.white)
                Text("Open a shared prototype link to play it.")
                    .foregroundStyle(.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
        }
        .handlesFlowLinks()
    }
}
