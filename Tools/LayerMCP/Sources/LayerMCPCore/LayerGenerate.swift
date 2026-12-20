import Foundation

enum LayerGenerate {
    static func swiftUI(for content: TreeContent, screen handle: String?, handles: LayerHandles) throws -> String {
        LayerEditor.assign(content, handles: handles)
        let settings = content.settings.code
        if let handle, !handle.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let tidy = LayerHandles.tidied(handle), let id = handles.screen(tidy),
                  let screen = content.screens.first(where: { $0.id == id })
            else { throw LayerEditor.Failure(line: "There is no \(handle).") }
            let context = SwiftUICodeGenerator.Context(content)
            return SwiftUICodeGenerator.code(for: screen, in: context, settings: settings)
        }
        return SwiftUICodeGenerator.files(for: content, settings: settings)
            .map { "\($0.name)\n\($0.source)" }
            .joined(separator: "\n\n")
    }
}
