import Foundation
import os

struct DesignSummary: Sendable {
    let id: String
    let url: URL
    let title: String
    let modified: Date?
    let content: TreeContent
    var isRead = true
}

enum DesignLibrary {
    struct Roots: Sendable {
        var cloud: URL?
        var local: URL
    }

    private static let cachedRoots = OSAllocatedUnfairLock<Roots?>(initialState: nil)

    nonisolated static var roots: Roots {
        if let roots = cachedRoots.withLock({ $0 }) { return roots }
        let cloud = FileManager.default.url(forUbiquityContainerIdentifier: nil)?.appendingPathComponent("Documents")
        let local = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let roots = Roots(cloud: cloud?.standardizedFileURL, local: local.standardizedFileURL)
        cachedRoots.withLock { $0 = roots }
        return roots
    }

    static func prepare() {
        DispatchQueue.global(qos: .utility).async { _ = roots }
    }

    private static let cloudPrefix = "icloud:"
    private static let localPrefix = "local:"
    private static let filePrefix = "file:"

    nonisolated static func id(for url: URL) -> String {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        let roots = roots
        if let cloud = roots.cloud?.resolvingSymlinksInPath().path, let relative = relativePath(path, inside: cloud) {
            return cloudPrefix + relative
        }
        if let relative = relativePath(path, inside: roots.local.resolvingSymlinksInPath().path) {
            return localPrefix + relative
        }
        return filePrefix + path
    }

    nonisolated static func url(for id: String) -> URL? {
        let roots = roots
        if id.hasPrefix(cloudPrefix) {
            return roots.cloud?.appendingPathComponent(String(id.dropFirst(cloudPrefix.count)))
        }
        if id.hasPrefix(localPrefix) {
            return roots.local.appendingPathComponent(String(id.dropFirst(localPrefix.count)))
        }
        if id.hasPrefix(filePrefix) {
            return URL(fileURLWithPath: String(id.dropFirst(filePrefix.count)))
        }
        return nil
    }

    nonisolated private static func relativePath(_ path: String, inside folder: String) -> String? {
        let base = folder.hasSuffix("/") ? folder : folder + "/"
        guard path.hasPrefix(base) else { return nil }
        return String(path.dropFirst(base.count))
    }

    nonisolated static func read(_ url: URL) -> DesignSummary? {
        let name = url.deletingPathExtension().lastPathComponent
        let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        var content = TreeContent()
        var refused = false
        var error: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: .withoutChanges, error: &error) { readable in
            do {
                content = try DesignFile.content(at: readable)
            } catch is DesignFile.ReadError {
                refused = true
            } catch {}
        }
        guard !refused else { return nil }
        return DesignSummary(id: id(for: url), url: url, title: content.title ?? name, modified: modified, content: content)
    }

    nonisolated static func isDownloaded(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
              values.isUbiquitousItem == true
        else { return true }
        return values.ubiquitousItemDownloadingStatus == .current
    }

    nonisolated static func listed(_ url: URL, isDownloaded: (URL) -> Bool = isDownloaded) -> DesignSummary? {
        guard isDownloaded(url) else { return byName(url, modified: modified(of: url)) }
        let stamp = Stamp(of: url)
        if let stamp, let kept = listedSummaries.withLock({ $0[url] }), kept.stamp == stamp { return kept.summary }
        let summary = read(url)
        if let stamp { listedSummaries.withLock { $0[url] = (stamp, summary) } }
        return summary
    }

    private struct Stamp: Equatable, Sendable {
        let package: Date
        let design: Date?

        nonisolated init?(of url: URL) {
            let key: Set<URLResourceKey> = [.contentModificationDateKey]
            guard let package = try? url.resourceValues(forKeys: key).contentModificationDate else { return nil }
            self.package = package
            design = try? url.appendingPathComponent(DesignPackage.design).resourceValues(forKeys: key).contentModificationDate
        }
    }

    private static let listedSummaries = OSAllocatedUnfairLock<[URL: (stamp: Stamp, summary: DesignSummary?)]>(initialState: [:])

    nonisolated private static func byName(_ url: URL, modified: Date?) -> DesignSummary {
        DesignSummary(
            id: id(for: url), url: url, title: url.deletingPathExtension().lastPathComponent,
            modified: modified, content: TreeContent(), isRead: false
        )
    }

    nonisolated private static func modified(of url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    nonisolated private static func design(heldBy placeholder: URL) -> URL? {
        let name = placeholder.lastPathComponent
        let suffix = ".layer.icloud"
        guard name.hasPrefix("."), name.hasSuffix(suffix), name.count > suffix.count + 1 else { return nil }
        return placeholder.deletingLastPathComponent().appendingPathComponent(String(name.dropFirst().dropLast(".icloud".count)))
    }

    struct Listing: Sendable {
        var designs: [DesignSummary]
        var folders: [URL]

        func hasGone(_ id: String) -> Bool {
            if id.hasPrefix(DesignLibrary.filePrefix) { return true }
            guard let url = DesignLibrary.url(for: id) else { return false }
            let path = url.standardizedFileURL.path
            return folders.contains { path.hasPrefix($0.standardizedFileURL.path + "/") }
        }
    }

    nonisolated static func list(in folders: [URL], isDownloaded: (URL) -> Bool = isDownloaded) -> Listing {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        var looked: [URL] = []
        var found: [String: DesignSummary] = [:]
        var refused: Set<String> = []
        var present: Set<URL> = []
        for folder in folders {
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue,
                  let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsPackageDescendants])
            else { continue }
            looked.append(folder)
            for case let url as URL in items {
                if !url.lastPathComponent.hasPrefix(".") {
                    guard url.pathExtension == "layer" else { continue }
                    let key = url.standardizedFileURL.path
                    found[key] = listed(url, isDownloaded: isDownloaded)
                    if found[key] == nil { refused.insert(key) }
                    present.insert(url)
                } else if let design = design(heldBy: url) {
                    let key = design.standardizedFileURL.path
                    if found[key] == nil, !refused.contains(key) { found[key] = byName(design, modified: modified(of: url)) }
                } else if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    items.skipDescendants()
                }
            }
        }
        let listedNow = present
        let lookedIn = looked.map { $0.standardizedFileURL.path + "/" }
        listedSummaries.withLock {
            $0 = $0.filter { url, _ in
                listedNow.contains(url) || !lookedIn.contains { url.standardizedFileURL.path.hasPrefix($0) }
            }
        }
        let designs = found.values.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        return Listing(designs: designs, folders: looked)
    }

    static func all() async -> [DesignSummary] {
        await everything().designs
    }

    static func everything() async -> Listing {
        await Task.detached(priority: .userInitiated) {
            let roots = roots
            return list(in: [roots.cloud, roots.local].compactMap(\.self))
        }.value
    }

    static func summary(for id: String) async -> DesignSummary? {
        guard let url = url(for: id) else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> DesignSummary? in
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return read(url)
        }.value
    }
}
