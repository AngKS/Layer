import Foundation
import Observation
import SwiftUI

enum FlowIncomingPhase: Equatable {
    case idle
    case loading
    case playing
    case failed(FlowShareError)
}

@MainActor @Observable
final class FlowIncoming {
    static let shared = FlowIncoming()

    var phase = FlowIncomingPhase.idle
    var bundle: FlowPrototypeBundle?
    var images = ImageLibrary()
    private let client: FlowShareClient
    private var opening: Task<Void, Never>?

    init(client: FlowShareClient = FlowShareClient(uploadToken: "")) {
        self.client = client
    }

    var isPresented: Bool { phase != .idle }

    func open(_ url: URL) {
        guard let id = FlowLink.prototypeID(from: url) else { return }
        open(id: id)
    }

    func openLaunchEnvironment() {
        guard let id = FlowLink.prototypeID(fromLaunchEnvironment: ProcessInfo.processInfo.environment) else { return }
        open(id: id)
    }

    func open(id: String) {
        phase = .loading
        bundle = nil
        opening?.cancel()
        opening = Task { await load(id) }
    }

    func close() {
        opening?.cancel()
        phase = .idle
        bundle = nil
        images = ImageLibrary()
    }

    private func load(_ id: String) async {
        do {
            let fetched = try await client.fetch(id: id)
            guard !Task.isCancelled else { return }
            images = ImageLibrary(fetched.images)
            bundle = fetched
            phase = .playing
        } catch let error as FlowShareError {
            guard !Task.isCancelled else { return }
            phase = .failed(error)
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(.transport)
        }
    }
}

struct FlowIncomingHost: View {
    @Bindable var incoming = FlowIncoming.shared

    var body: some View {
        switch incoming.phase {
        case .idle:
            EmptyView()
        case .loading:
            ZStack {
                Color.black.opacity(0.92).ignoresSafeArea()
                ProgressView("Opening prototype")
                    .tint(.white)
                    .foregroundStyle(.white)
            }
        case .playing:
            if let bundle = incoming.bundle {
                FlowPlayerView(bundle: bundle) { incoming.close() }
                    .environment(incoming.images)
            }
        case .failed(let error):
            ZStack {
                Color.black.opacity(0.92).ignoresSafeArea()
                VStack(spacing: 16) {
                    Text(error.notice)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 32)
                    Button("Close") { incoming.close() }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}

extension View {
    func handlesFlowLinks() -> some View {
        modifier(FlowLinkHandling())
    }
}

private struct FlowLinkHandling: ViewModifier {
    func body(content: Content) -> some View {
        content
            .onOpenURL { FlowIncoming.shared.open($0) }
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                if let url = activity.webpageURL { FlowIncoming.shared.open(url) }
            }
            .onAppear { FlowIncoming.shared.openLaunchEnvironment() }
            .overlay { FlowIncomingHost() }
    }
}
