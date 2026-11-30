import CoreGraphics
import Foundation
import Testing
@testable import Layer

// What the app writes, exports and says for every kind, pinned before the component catalogue's properties replace
// how a node holds what it holds (plan 1). A version 4 design is written as the same bytes after as before; every kind
// exports to A2UI as the same lines; and the canvas picture says the same of every kind. The records were made from
// 01a3027's code, with `PropertyShowcase` (one of every kind) and four of the designs in `Fixtures/Designs`.
//
// To record again on purpose, run this suite with the environment variable TEST_RUNNER_LAYER_RECORD_PROPERTIES set to
// a folder on this Mac, then copy what it writes into `Goldens/` (the `encoded-*` files into `Goldens/Encoded/`).
// When LAYER_RECORD_PROPERTIES is set, each test writes its file and returns.

private final class BundleMarker {}

@Suite("Properties pinned")
@MainActor
struct PropertyGoldenTests {
    private static let fixtures = ["design-profile", "design-sketch", "design-sketched-milestone", "design-structures"]

    private static func resource(_ name: String, _ ext: String) throws -> Data {
        let url = try #require(Bundle(for: BundleMarker.self).url(forResource: name, withExtension: ext))
        return try Data(contentsOf: url)
    }

    private static func text(_ name: String, _ ext: String) throws -> String {
        String(decoding: try resource(name, ext), as: UTF8.self)
    }

    private static func record(_ data: Data, as file: String) throws -> Bool {
        guard let folder = ProcessInfo.processInfo.environment["LAYER_RECORD_PROPERTIES"] else { return false }
        let folderURL = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        try data.write(to: folderURL.appendingPathComponent(file))
        return true
    }

    /// The exporter's lines with each object's keys in sorted order: the order it writes them in is not the same from one
    /// run to the next, so the record and the comparison both read each line as JSON and write it again sorted.
    private static func sorted(_ lines: String) throws -> String {
        try lines.split(separator: "\n").map { line in
            let object = try JSONSerialization.jsonObject(with: Data(line.utf8))
            let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
            return String(decoding: data, as: UTF8.self)
        }.joined(separator: "\n")
    }

    @Test func aDesignIsWrittenAsTheSameBytes() throws {
        var recorded = false
        for fixture in Self.fixtures {
            let (content, fileName) = try TreeManifest.decode(try Self.resource(fixture, "json"))
            let bytes = try TreeManifest.encode(content, fileName: fileName)
            if try Self.record(bytes, as: "encoded-\(fixture).json") { recorded = true; continue }
            #expect(bytes == (try Self.resource("encoded-\(fixture)", "json")), "\(fixture)")
        }
        let showcase = try TreeManifest.encode(PropertyShowcase.design(), fileName: "Showcase")
        if try Self.record(showcase, as: "encoded-showcase.json") { recorded = true }
        if recorded { return }
        let golden = try Self.resource("encoded-showcase", "json")
        #expect(showcase == golden)
        #expect(try TreeManifest.decode(golden).content == PropertyShowcase.design())
    }

    @Test func everyKindIsExportedToA2UIAsRecorded() throws {
        let lines = try Self.sorted(A2UIExporter.jsonLines(for: PropertyShowcase.root(), surfaceID: "showcase"))
        if try Self.record(Data(lines.utf8), as: "A2UI-kinds.jsonl") { return }
        #expect(lines == (try Self.text("A2UI-kinds", "jsonl")))
    }

    @Test func thePictureOfEveryKindIsAsRecorded() throws {
        let model = AppModel(document: LayerDocument())
        var leaves = PropertyShowcase.leaves()
        let note = leaves.remove(at: 8)
        model.store.addFreeScreen(leaves, name: "Showcase")
        model.store.addCanvasNode(note)
        let picture = CanvasPicture.capture(from: model, handles: VoiceHandles()).text(.full)
        if try Self.record(Data(picture.utf8), as: "CanvasPicture-kinds.txt") { return }
        #expect(picture == (try Self.text("CanvasPicture-kinds", "txt")))
    }
}
