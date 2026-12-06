import Foundation

enum SyncState: Equatable, Sendable {
    case local(canUseICloud: Bool)
    case upToDate
    case uploading
    case waitingToUpload
    case failed(String)

    var title: String {
        switch self {
        case .local: "On this iPad only"
        case .upToDate: "In iCloud Drive"
        case .uploading: "Uploading to iCloud…"
        case .waitingToUpload: "Waiting to upload"
        case .failed: "iCloud couldn't upload this design"
        }
    }

    var detail: String? {
        switch self {
        case .local(canUseICloud: true): "Move it to iCloud Drive in Files to have it on your other devices."
        case .local(canUseICloud: false): "Sign in to iCloud in Settings to have designs on your other devices."
        case .upToDate, .uploading: nil
        case .waitingToUpload: "It goes up when this iPad is next online."
        case .failed(let reason): reason
        }
    }

    var symbol: String {
        switch self {
        case .local: "ipad"
        case .upToDate: "checkmark.icloud"
        case .uploading: "icloud.and.arrow.up"
        case .waitingToUpload: "icloud.slash"
        case .failed: "exclamationmark.icloud"
        }
    }

    var isInFlux: Bool { self == .uploading || self == .waitingToUpload }
}

enum CloudFile {
    static func syncState(of url: URL) -> SyncState {
        var url = url
        url.removeAllCachedResourceValues()
        let keys: Set<URLResourceKey> = [
            .isUbiquitousItemKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey, .ubiquitousItemUploadingErrorKey,
        ]
        guard let values = try? url.resourceValues(forKeys: keys), values.isUbiquitousItem == true else {
            return .local(canUseICloud: FileManager.default.ubiquityIdentityToken != nil)
        }
        if let error = values.ubiquitousItemUploadingError { return .failed(error.localizedDescription) }
        if values.ubiquitousItemIsUploaded == true { return .upToDate }
        return values.ubiquitousItemIsUploading == true ? .uploading : .waitingToUpload
    }

    static func prepareContainer() {
        settling.async {
            guard let container = FileManager.default.url(forUbiquityContainerIdentifier: nil) else { return }
            settleConflicts(in: container.appendingPathComponent("Documents"))
        }
    }

    private static let settling = DispatchQueue(label: "kahshin.Layer.settlingVersions", qos: .utility)

    nonisolated static func settleConflicts(in folder: URL) {
        guard let items = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsPackageDescendants, .skipsHiddenFiles]
        ) else { return }
        for case let url as URL in items where url.pathExtension == "layer" {
            if NSFileVersion.unresolvedConflictVersionsOfItem(at: url)?.isEmpty == false {
                _ = keepConflictingVersionsNow(of: url)
            }
        }
    }

    static func copyName(for name: String, savedOn device: String?) -> String {
        guard let device, !device.isEmpty else { return "\(name) (other version)" }
        return "\(name) (from \(DesignFileName.fileName(for: device)))"
    }

    static func keepConflictingVersions(of url: URL, resolving resolve: @escaping @Sendable (URL) -> [String] = keepConflictingVersionsNow) async -> [String] {
        await withCheckedContinuation { continuation in
            settling.async {
                continuation.resume(returning: resolve(url))
            }
        }
    }

    nonisolated static func keepConflictingVersionsNow(of url: URL) -> [String] {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }

        guard let versions = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !versions.isEmpty else {
            return []
        }
        let folder = url.deletingLastPathComponent()
        let name = url.deletingPathExtension().lastPathComponent
        var copies: [String] = []
        for version in versions {
            let copyName = copyName(for: name, savedOn: version.localizedNameOfSavingComputer)
            let destination = DesignFileName.unused(copyName, extension: url.pathExtension, in: folder) {
                FileManager.default.fileExists(atPath: $0.path)
            }
            var coordinationError: NSError?
            var isCopied = false
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: destination, options: .forReplacing, error: &coordinationError) { to in
                isCopied = (try? FileManager.default.copyItem(at: version.url, to: to)) != nil
            }
            guard isCopied else { continue }
            version.isResolved = true
            copies.append(destination.deletingPathExtension().lastPathComponent)
        }
        if NSFileVersion.unresolvedConflictVersionsOfItem(at: url)?.isEmpty ?? true {
            try? NSFileVersion.removeOtherVersionsOfItem(at: url)
        }
        return copies
    }
}
