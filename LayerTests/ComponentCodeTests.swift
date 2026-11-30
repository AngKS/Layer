import Foundation
import Testing
@testable import Layer

private final class ComponentCodeBundleMarker {}

/// The six components together (plan 4, Task 11): one screen holding all six, column and free, written with structure
/// and with exact positions, byte for byte (`Goldens/Code/components-structure.swift.txt` and `components-exact.swift.txt`).
/// They are made again by running this suite with TEST_RUNNER_LAYER_RECORD_CODE set to a folder on this Mac, then copying
/// the files written there into `Goldens/Code/`.
@Suite struct ComponentCodeTests {
    /// Every screen's code, each after a line naming it, as `SwiftUIExportTests` joins them.
    private static func everyScreensCode(_ content: TreeContent, settings: CodeSettings) -> String {
        content.screens.indices
            .map { "// ----- \(content.screens[$0].name)\n" + SwiftUIExportTests.code(content, screen: $0, settings: settings) }
            .joined(separator: "\n")
    }

    @Test func theComponentGoldensAreWhatIsWritten() throws {
        let design = ComponentShowcase.design()
        let written = [
            "components-structure.swift": Self.everyScreensCode(design, settings: CodeSettings()),
            "components-exact.swift": Self.everyScreensCode(design, settings: CodeSettings(layout: .absolute)),
        ]
        if let folder = ProcessInfo.processInfo.environment["LAYER_RECORD_CODE"] {
            for (name, source) in written {
                try source.write(toFile: (folder as NSString).appendingPathComponent(name + ".txt"), atomically: true, encoding: .utf8)
            }
            return
        }
        for (name, source) in written {
            let url = try #require(Bundle(for: ComponentCodeBundleMarker.self).url(forResource: name, withExtension: "txt"))
            #expect(source == (try String(contentsOf: url, encoding: .utf8)), "\(name)")
        }
    }
}
