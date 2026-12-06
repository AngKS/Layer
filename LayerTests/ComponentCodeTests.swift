import Foundation
import Testing
@testable import Layer

private final class ComponentCodeBundleMarker {}

@Suite struct ComponentCodeTests {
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
