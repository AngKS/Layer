import CoreGraphics
import Foundation

struct SketchReadingLogEntry: Codable, Sendable, Identifiable {
    var id: UUID
    var timestamp: Date
    var placementKind: String
    var existingKinds: [String]
    var existingFrames: [[Double]]
    var screenSize: [Double]?
    var strokes: [[[Double]]]
    var candidates: [String]
    var scores: [Double]
    var chosen: String
    var escalated: Bool
    var decidedBy: String
    var correctedAfter: Double?
    var correctedTo: String?
}

actor SketchReadingLog {
    static let shared = SketchReadingLog()

    static let correctionWindow: TimeInterval = 20

    private var entries: [UUID: SketchReadingLogEntry] = [:]
    private var order: [UUID] = []
    private var elementToEntry: [UUID: UUID] = [:]
    private let fileURL: URL?

    init(fileURL: URL? = SketchReadingLog.defaultFileURL()) {
        self.fileURL = fileURL
    }

    static func defaultFileURL() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let directory = base.appendingPathComponent("SketchLog", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var url = directory.appendingPathComponent("readings.jsonl")
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }

    @discardableResult
    func record(
        placementKind: String, existingKinds: [String], existingFrames: [[Double]], screenSize: [Double]?,
        strokes: [[[Double]]], candidates: [String], scores: [Double], chosen: String, escalated: Bool, decidedBy: String
    ) -> UUID {
        let entry = SketchReadingLogEntry(
            id: UUID(), timestamp: .now, placementKind: placementKind, existingKinds: existingKinds,
            existingFrames: existingFrames, screenSize: screenSize, strokes: strokes, candidates: candidates,
            scores: scores, chosen: chosen, escalated: escalated, decidedBy: decidedBy, correctedAfter: nil, correctedTo: nil
        )
        entries[entry.id] = entry
        order.append(entry.id)
        append(entry)
        return entry.id
    }

    func link(element elementID: UUID, toEntry entryID: UUID) {
        elementToEntry[elementID] = entryID
    }

    func noteDeleted(_ elementID: UUID) {
        guard let entryID = elementToEntry.removeValue(forKey: elementID), var entry = entries[entryID], entry.correctedAfter == nil else { return }
        let elapsed = Date.now.timeIntervalSince(entry.timestamp)
        guard elapsed <= Self.correctionWindow else { return }
        entry.correctedAfter = elapsed
        entries[entryID] = entry
        rewrite()
    }

    func noteDeleted(_ elementIDs: some Sequence<UUID>) {
        for elementID in elementIDs { noteDeleted(elementID) }
    }

    func noteCorrected(_ elementID: UUID, to kind: String) {
        guard let entryID = elementToEntry[elementID], var entry = entries[entryID] else { return }
        entry.correctedTo = kind
        entries[entryID] = entry
        rewrite()
    }

    func allEntries() -> [SketchReadingLogEntry] {
        order.compactMap { entries[$0] }
    }

    func exportAsFixtures(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for entry in allEntries() {
            let existing = zip(entry.existingKinds, entry.existingFrames).map { ["kind": $0, "frame": $1] as [String: Any] }
            let object: [String: Any] = [
                "id": entry.id.uuidString,
                "label": entry.correctedTo ?? "unknown",
                "variant": "confusable",
                "placementKind": entry.placementKind,
                "existing": existing,
                "screenSize": entry.screenSize as Any,
                "strokes": entry.strokes,
            ]
            let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: directory.appendingPathComponent("\(entry.id.uuidString).json"))
        }
    }

    private func append(_ entry: SketchReadingLogEntry) {
        guard let fileURL, let data = try? JSONEncoder().encode(entry), let line = String(data: data, encoding: .utf8) else { return }
        let lineData = Data((line + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            guard (try? handle.seekToEnd()) != nil else { return }
            try? handle.write(contentsOf: lineData)
        } else {
            try? lineData.write(to: fileURL)
        }
    }

    private func rewrite() {
        guard let fileURL else { return }
        let encoder = JSONEncoder()
        func line(for entry: SketchReadingLogEntry) -> String? {
            guard let data = try? encoder.encode(entry) else { return nil }
            return String(data: data, encoding: .utf8)
        }
        struct Identified: Decodable { var id: UUID }
        let existing = (try? String(contentsOf: fileURL, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
        var written: Set<UUID> = []
        var lines = existing.map { existingLine -> String in
            guard let id = try? JSONDecoder().decode(Identified.self, from: Data(existingLine.utf8)).id,
                  let entry = entries[id], let updated = line(for: entry) else { return existingLine }
            written.insert(id)
            return updated
        }
        lines += order.filter { !written.contains($0) }.compactMap { entries[$0] }.compactMap(line(for:))
        try? (lines.joined(separator: "\n") + "\n").write(to: fileURL, atomically: true, encoding: .utf8)
    }
}
