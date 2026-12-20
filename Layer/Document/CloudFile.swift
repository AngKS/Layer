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

struct SettledConflicts: Equatable, Sendable {
    var kept: [String] = []
    var failed: Int = 0
    var reasons: [String] = []

    var isEmpty: Bool { kept.isEmpty && failed == 0 }

    var noticeTitle: String {
        if failed == 0 { return "Another Version Was Kept" }
        if kept.isEmpty { return "Another Version Couldn't Be Kept" }
        return "Some Versions Couldn't Be Kept"
    }

    var notice: String? {
        guard !isEmpty else { return nil }
        if failed == 0 {
            let names = kept.map { "“\($0)”" }.formatted(.list(type: .and))
            return kept.count == 1
                ? "This design was changed on another device at the same time. That version is kept as \(names), beside this one."
                : "This design was changed on other devices at the same time. Those versions are kept as \(names), beside this one."
        }
        let failedLine = failed == 1
            ? "Layer couldn't keep 1 other version, so that version is still waiting to be settled."
            : "Layer couldn't keep \(failed) other versions, so those versions are still waiting to be settled."
        if kept.isEmpty {
            return failed == 1
                ? "This design was changed on another device at the same time, but Layer couldn't keep that version. It is still waiting to be settled."
                : "This design was changed on other devices at the same time, but Layer couldn't keep those versions. They are still waiting to be settled."
        }
        let names = kept.map { "“\($0)”" }.formatted(.list(type: .and))
        let keptLine = kept.count == 1
            ? "This design was changed on another device at the same time. That version is kept as \(names), beside this one."
            : "This design was changed on other devices at the same time. Those versions are kept as \(names), beside this one."
        return "\(keptLine) \(failedLine)"
    }
}

struct ConflictCopy: Equatable, Sendable {
    var source: URL
    var savedOn: String?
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

    static func keepConflictingVersions(
        of url: URL,
        resolving resolve: @escaping @Sendable (URL) -> SettledConflicts = keepConflictingVersionsNow
    ) async -> SettledConflicts {
        await withCheckedContinuation { continuation in
            settling.async {
                continuation.resume(returning: resolve(url))
            }
        }
    }

    nonisolated static func keepConflictingVersionsNow(of url: URL) -> SettledConflicts {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }

        guard let versions = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !versions.isEmpty else {
            return SettledConflicts()
        }
        let folder = url.deletingLastPathComponent()
        let name = url.deletingPathExtension().lastPathComponent
        let copies = versions.map { ConflictCopy(source: $0.url, savedOn: $0.localizedNameOfSavingComputer) }
        let settled = keepCopies(copies, of: name, extension: url.pathExtension, in: folder, markResolved: { index in
            versions[index].isResolved = true
        })
        if NSFileVersion.unresolvedConflictVersionsOfItem(at: url)?.isEmpty ?? true {
            try? NSFileVersion.removeOtherVersionsOfItem(at: url)
        }
        return settled
    }

    nonisolated static func keepCopies(
        _ versions: [ConflictCopy],
        of name: String,
        extension ext: String,
        in folder: URL,
        copying: (URL, URL) throws -> Void = { try FileManager.default.copyItem(at: $0, to: $1) },
        markResolved: (Int) -> Void = { _ in }
    ) -> SettledConflicts {
        var kept: [String] = []
        var reasons: [String] = []
        for (index, version) in versions.enumerated() {
            let copyName = copyName(for: name, savedOn: version.savedOn)
            let destination = DesignFileName.unused(copyName, extension: ext, in: folder) {
                FileManager.default.fileExists(atPath: $0.path)
            }
            var coordinationError: NSError?
            var copyError: (any Error)?
            var isCopied = false
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: destination, options: .forReplacing, error: &coordinationError) { to in
                do {
                    try copying(version.source, to)
                    isCopied = true
                } catch {
                    copyError = error
                }
            }
            guard isCopied else {
                reasons.append(copyError?.localizedDescription ?? coordinationError?.localizedDescription ?? "The copy could not be written.")
                continue
            }
            markResolved(index)
            kept.append(destination.deletingPathExtension().lastPathComponent)
        }
        return SettledConflicts(kept: kept, failed: reasons.count, reasons: reasons)
    }
}
