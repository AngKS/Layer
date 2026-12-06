@_weakLinked import AppIntents
import CoreSpotlight
import os

@MainActor
enum DesignIndexer {
    private static var pending: [String: Task<Void, Never>] = [:]
    private static var dueAt: [String: ContinuousClock.Instant] = [:]
    private static let log = Logger(subsystem: "kahshin.Layer", category: "spotlight")

    static var spotlight: any SpotlightIndex = AppSettings.isRunningUnitTests ? NoSpotlight() : SystemSpotlight()
    static var recordDefaults = AppSettings.defaults {
        didSet { record = nil }
    }
    private static let recordKey = "spotlightIndexedScreens"
    private static let recordCompleteKey = "spotlightIndexRecordComplete"

    private static var record: [String: Set<String>]?
    private static var isPassing = false

    private static var indexedScreens: [String: Set<String>] {
        get {
            if let record { return record }
            let stored = storedRecord() ?? [:]
            record = stored
            return stored
        }
        set {
            record = newValue
            if !isPassing { saveRecord() }
        }
    }

    private static func storedRecord() -> [String: Set<String>]? {
        (recordDefaults.object(forKey: recordKey) as? [String: [String]])?.mapValues { Set($0) }
    }

    private static func saveRecord() {
        recordDefaults.set((record ?? [:]).mapValues { Array($0) }, forKey: recordKey)
    }

    static func designChanged(_ model: AppModel) {
        guard let id = model.designID else { return }
        dueAt[id] = .now + .seconds(3)
        guard pending[id] == nil else { return }
        pending[id] = Task { [weak model] in
            while true {
                guard let due = dueAt[id] else { return }
                if ContinuousClock.now >= due { break }
                try? await Task.sleep(until: due)
                if Task.isCancelled { return }
            }
            pending[id] = nil
            dueAt[id] = nil
            guard let model, let snapshot = DesignActions.snapshot(of: model) else { return }
            await index(snapshot)
        }
    }

    static func index(_ snapshot: DesignSnapshot) async {
        let screens = snapshot.screens
        let current = Set(screens.map(\.id))
        let gone = Array((indexedScreens[snapshot.id] ?? []).subtracting(current))
        indexedScreens[snapshot.id] = current
        do {
            try await spotlight.index(designs: [snapshot.entity])
            if !screens.isEmpty { try await spotlight.index(screens: screens) }
            if !gone.isEmpty { try await spotlight.delete(screens: gone) }
        } catch {
            log.error("Couldn't index a design: \(error.localizedDescription)")
        }
    }

    static func forget(design id: String) {
        let screens = Array(indexedScreens.removeValue(forKey: id) ?? [])
        let spotlight = spotlight
        Task {
            try? await spotlight.delete(designs: [id])
            if !screens.isEmpty { try? await spotlight.delete(screens: screens) }
        }
    }

    static func reindexLibrary() async {
        let listing = await DesignLibrary.everything()
        await reindex(DesignActions.snapshots(with: listing.designs), hasGone: listing.hasGone)
    }

    static func reindex(_ snapshots: [DesignSnapshot], hasGone: (String) -> Bool = { _ in true }) async {
        isPassing = true
        defer { isPassing = false }
        let stored = storedRecord()
        let isKnown = stored != nil && recordDefaults.bool(forKey: recordCompleteKey)
        record = isKnown ? stored : [:]
        do {
            if !isKnown { try await spotlight.deleteAll() }
            let present = Set(snapshots.map(\.id))
            let gone = indexedScreens.filter { !present.contains($0.key) && hasGone($0.key) }
            if !gone.isEmpty {
                indexedScreens = indexedScreens.filter { gone[$0.key] == nil }
                try await spotlight.delete(designs: Array(gone.keys))
                let screens = gone.values.flatMap(\.self)
                if !screens.isEmpty { try await spotlight.delete(screens: screens) }
            }
            for snapshot in snapshots {
                if snapshot.isRead {
                    await index(snapshot)
                } else if indexedScreens[snapshot.id] == nil {
                    indexedScreens[snapshot.id] = []
                    try await spotlight.index(designs: [snapshot.entity])
                }
            }
            saveRecord()
            recordDefaults.set(true, forKey: recordCompleteKey)
        } catch {
            saveRecord()
            log.error("Couldn't bring the design index up to date: \(error.localizedDescription)")
        }
    }
}

protocol SpotlightIndex: Sendable {
    func index(designs: [DesignEntity]) async throws
    func index(screens: [ScreenEntity]) async throws
    func delete(designs: [String]) async throws
    func delete(screens: [String]) async throws
    func deleteAll() async throws
}

struct NoSpotlight: SpotlightIndex {
    func index(designs: [DesignEntity]) async throws {}
    func index(screens: [ScreenEntity]) async throws {}
    func delete(designs: [String]) async throws {}
    func delete(screens: [String]) async throws {}
    func deleteAll() async throws {}
}

struct SystemSpotlight: SpotlightIndex {
    func index(designs: [DesignEntity]) async throws {
        try await CSSearchableIndex.default().indexAppEntities(designs)
    }

    func index(screens: [ScreenEntity]) async throws {
        try await CSSearchableIndex.default().indexAppEntities(screens)
    }

    func delete(designs: [String]) async throws {
        try await CSSearchableIndex.default().deleteAppEntities(identifiedBy: designs, ofType: DesignEntity.self)
    }

    func delete(screens: [String]) async throws {
        try await CSSearchableIndex.default().deleteAppEntities(identifiedBy: screens, ofType: ScreenEntity.self)
    }

    func deleteAll() async throws {
        try await CSSearchableIndex.default().deleteAppEntities(ofType: DesignEntity.self)
        try await CSSearchableIndex.default().deleteAppEntities(ofType: ScreenEntity.self)
    }
}
