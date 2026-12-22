import Foundation
import os

enum ExampleDesign {
    nonisolated static let name = "Restaurant Example"
    nonisolated static let installedKey = "hasInstalledRestaurantExample"
    nonisolated static var bundled: URL? { Bundle.main.url(forResource: "RestaurantExample", withExtension: "layer") }

    private static let log = Logger(subsystem: "kahshin.Layer", category: "example")

    nonisolated private static var library: URL { DesignLibrary.roots.cloud ?? DesignLibrary.roots.local }

    static func installOnce() async {
        await Task.detached(priority: .userInitiated) {
            do {
                try install(into: library, settings: AppSettings.defaults)
            } catch {
                log.error("Couldn't add the example design: \(error.localizedDescription)")
            }
        }.value
    }

    static func open() async {
        do {
            let url = try await Task.detached(priority: .userInitiated) { try add(to: library) }.value
            _ = try await OpenDesigns.shared.open(design: DesignLibrary.id(for: url))
        } catch {
            log.error("Couldn't open the example design: \(error.localizedDescription)")
        }
    }

    nonisolated static func install(from source: URL? = bundled, into folder: URL, settings: UserDefaults) throws {
        guard !settings.bool(forKey: installedKey) else { return }
        try add(from: source, to: folder)
        settings.set(true, forKey: installedKey)
    }

    @discardableResult
    nonisolated static func add(from source: URL? = bundled, to folder: URL) throws -> URL {
        guard let source else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(name).appendingPathExtension("layer")
        let isTaken = DesignLibrary.list(in: [folder]).designs.contains {
            $0.url.lastPathComponent == destination.lastPathComponent
        }
        if !isTaken { try copy(source, to: destination) }
        return destination
    }

    nonisolated private static func copy(_ source: URL, to destination: URL) throws {
        var coordinationError: NSError?
        var copyError: (any Error)?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: destination, error: &coordinationError) { target in
            do {
                try FileManager.default.copyItem(at: source, to: target)
            } catch {
                copyError = error
            }
        }
        if let error = coordinationError ?? copyError { throw error }
    }
}
