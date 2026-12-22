import SwiftUI

struct FlowShareSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if model.flowShare.isPublishing {
                    ProgressView("Publishing prototype")
                } else if let published = model.flowShare.published {
                    publishedBody(published)
                } else {
                    idleBody
                }
            }
            .padding(24)
            .navigationTitle("Test on Device")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var idleBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Publish a snapshot of this prototype. Anyone with the link can play it in Layer or the Layer App Clip.")
            if !FlowUploadToken.isConfigured {
                Text(FlowShareError.missingUploadToken.notice)
                    .foregroundStyle(.secondary)
            }
            if let problem = model.flowShare.problem {
                Text(problem)
                    .foregroundStyle(.red)
            }
            Button(model.flowShare.problem == nil ? "Publish" : "Try Again") {
                Task { await model.publishFlow() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!FlowUploadToken.isConfigured || model.store.tree.screens.isEmpty)
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func publishedBody(_ published: FlowPublishedPrototype) -> some View {
        VStack(spacing: 16) {
            FlowQRCodeView(text: published.url.absoluteString)
                .frame(width: 220, height: 220)
            Text("Scan with the Camera on an iPhone or iPad to play it in the Layer App Clip.")
                .multilineTextAlignment(.center)
            Text(published.url.absoluteString)
                .font(.footnote)
                .textSelection(.enabled)
                .multilineTextAlignment(.center)
            Text("Expires \(published.expiresAt.formatted(date: .abbreviated, time: .shortened))")
                .foregroundStyle(.secondary)
            ShareLink(item: published.url) {
                Label("Share Link", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.borderedProminent)
            if model.flowShare.canRevoke {
                Button("Revoke Link", role: .destructive) {
                    Task { await model.revokeFlow() }
                }
            }
            if let problem = model.flowShare.problem {
                Text(problem)
                    .foregroundStyle(.red)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}
