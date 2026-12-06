import Foundation

enum DesignFileName {
    static func fileName(for title: String) -> String {
        var name = title
            .components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.newlines).union(.controlCharacters))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespaces)
        while name.hasPrefix(".") { name.removeFirst() }
        return String(name.prefix(100)).trimmingCharacters(in: .whitespaces)
    }

    static var untitled: String {
        get { AppSettings.defaults.string(forKey: "untitledFileName") ?? "Untitled" }
        set { AppSettings.defaults.set(newValue, forKey: "untitledFileName") }
    }

    static func withoutNumber(_ name: String) -> String {
        let words = name.split(separator: " ", omittingEmptySubsequences: false)
        guard words.count > 1, let last = words.last, Int(last) != nil else { return name }
        return words.dropLast().joined(separator: " ")
    }

    static func isUntitled(_ name: String) -> Bool {
        let base = withoutNumber(name)
        return base == untitled || base == "Untitled"
    }

    static func unused(_ name: String, extension ext: String, in folder: URL, isTaken: (URL) -> Bool) -> URL {
        var candidate = folder.appendingPathComponent(name).appendingPathExtension(ext)
        var number = 2
        while isTaken(candidate) {
            candidate = folder.appendingPathComponent("\(name) \(number)").appendingPathExtension(ext)
            number += 1
        }
        return candidate
    }

    static func rename(_ url: URL, to name: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let isScoped = url.startAccessingSecurityScopedResource()
                defer { if isScoped { url.stopAccessingSecurityScopedResource() } }

                let folder = url.deletingLastPathComponent()
                let source = url.standardizedFileURL.path
                let destination = unused(name, extension: url.pathExtension, in: folder) {
                    $0.standardizedFileURL.path != source && FileManager.default.fileExists(atPath: $0.path)
                }
                guard destination.standardizedFileURL.path != source else {
                    continuation.resume(returning: url)
                    return
                }
                let coordinator = NSFileCoordinator(filePresenter: nil)
                var coordinationError: NSError?
                var outcome: Result<URL, any Error> = .failure(CocoaError(.fileWriteUnknown))
                coordinator.coordinate(
                    writingItemAt: url, options: .forMoving,
                    writingItemAt: destination, options: .forReplacing,
                    error: &coordinationError
                ) { from, to in
                    do {
                        try FileManager.default.moveItem(at: from, to: to)
                        coordinator.item(at: from, didMoveTo: to)
                        outcome = .success(to)
                    } catch {
                        outcome = .failure(error)
                    }
                }
                if let coordinationError { outcome = .failure(coordinationError) }
                continuation.resume(with: outcome)
            }
        }
    }
}
