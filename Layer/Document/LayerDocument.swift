import os
import SwiftUI
import UniformTypeIdentifiers

final class LayerDocument: ReferenceFileDocument {
    static let readableContentTypes: [UTType] = [.layerDesign]

    private let state: OSAllocatedUnfairLock<State>

    private struct State {
        var file: DesignFile
        var changes = 0
        var snapshotted = 0
    }
    let isNew: Bool

    init(model: ModelChoice = ModelPreferences.defaultChoice) {
        var new = DesignFile()
        new.content.settings.model = model
        state = OSAllocatedUnfairLock(initialState: State(file: new))
        isNew = true
    }

    init(file opened: DesignFile) {
        state = OSAllocatedUnfairLock(initialState: State(file: opened))
        isNew = false
    }

    init(configuration: ReadConfiguration) throws {
        state = OSAllocatedUnfairLock(initialState: State(file: try DesignFile(wrapper: configuration.file)))
        isNew = false
    }

    var current: DesignFile {
        state.withLock { $0.file }
    }

    func update(_ change: @Sendable (inout DesignFile) -> Void) {
        state.withLock {
            change(&$0.file)
            $0.changes += 1
        }
    }

    var hasChangesSinceSnapshot: Bool {
        state.withLock { $0.changes != $0.snapshotted }
    }

    func snapshot(contentType: UTType) throws -> DesignFile {
        state.withLock {
            $0.snapshotted = $0.changes
            return $0.file
        }
    }

    func fileWrapper(snapshot: DesignFile, configuration: WriteConfiguration) throws -> FileWrapper {
        try snapshot.wrapper(replacing: configuration.existingFile)
    }
}
