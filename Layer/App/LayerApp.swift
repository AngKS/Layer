import SwiftUI

@main
struct LayerApp: App {
    init() {
        CloudFile.prepareContainer()
        DesignLibrary.prepare()
        Task { @MainActor in
            if !AppSettings.isRunningUnitTests { await ExampleDesign.installOnce() }
            await DesignIndexer.reindexLibrary()
            LayerShortcuts.updateAppShortcutParameters()
        }
    }

    var body: some Scene {
        DocumentGroup { LayerDocument() } editor: { configuration in
            DesignEditor(document: configuration.document, fileURL: configuration.fileURL)
                .id(ObjectIdentifier(configuration.document))
                .handlesFlowLinks()
        }

        DocumentGroupLaunchScene("Layer") {
            NewDocumentButton("New Design")
            Button("Open Example") { Task { await ExampleDesign.open() } }
        } background: {
            CanvasGrid()
                .task { await SettingsButton.install() }
                .handlesFlowLinks()
        }
    }
}

private struct DesignEditor: View {
    @State private var made = MadeOnce()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppModel.squeezesToTalkKey, store: AppSettings.defaults) private var squeezesToTalk = true

    private let document: LayerDocument
    private let fileURL: URL?

    init(document: LayerDocument, fileURL: URL?) {
        self.document = document
        self.fileURL = fileURL
    }

    var body: some View {
        let model = made.model(for: document)
        CanvasScreen()
            .environment(model)
            .environment(model.images)
            .onChange(of: fileURL, initial: true) { _, url in model.fileURL = url }
            .onDisappear { model.close() }
            .onChange(of: scenePhase) { _, phase in
                model.isActive = phase == .active
                if phase == .active {
                    model.checkFile()
                    model.engine.prepare()
                } else if phase == .background {
                    model.leavingTheScreen()
                } else {
                    Task { await model.refreshPreview() }
                    model.withdrawTakenActionsWithNothingLeft()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIDocument.stateChangedNotification)) { note in
                guard let saved = note.object as? UIDocument,
                      saved.fileURL.standardizedFileURL == model.fileURL?.standardizedFileURL
                else { return }
                model.checkFile()
            }
            .onReceive(NotificationCenter.default.publisher(for: ModelPreferences.changed)) { _ in
                model.applyModelChoice()
                model.engine.prepare()
            }
            .onChange(of: squeezesToTalk) { model.readSqueezesToTalk() }
            .toolbar(.hidden, for: .navigationBar)
            .persistentSystemOverlays(.hidden)
    }
}

@MainActor
private final class MadeOnce {
    private var model: AppModel?

    func model(for document: LayerDocument) -> AppModel {
        if let model { return model }
        let made = AppModel(document: document)
        model = made
        return made
    }
}
