import CoreGraphics
import Foundation
import Testing
@testable import Layer

// The code writes pinned children in a bottom safe area inset (plan 3, Task 3): on a column screen with its alignment,
// spacing and margins, the content padded to leave the same room as the canvas; on a free screen each at its x; exact
// positions as laid out. `Goldens/Code/form-structure.swift.txt` is made again by running this suite with
// TEST_RUNNER_LAYER_RECORD_CODE set to a folder on this Mac, then copying the file written there into `Goldens/Code/`.

private final class FormCodeBundleMarker {}

@Suite struct FormCodeTests {
    typealias Tests = SwiftUIExportTests

    // MARK: - Making designs

    static func pinned(_ node: LayerNode) -> LayerNode {
        var node = node
        node.pin = .bottom
        return node
    }

    /// A button that fills across and fits down, of a look.
    static func button(_ words: String, look: ButtonLook = .filled) -> LayerNode {
        var node = Tests.leaf(.button, words)
        node.width = LayerNode.Sizing(.fill(weight: 1))
        node.content.buttonLook = look
        return node
    }

    private static func checkout(justify: LayerNode.Justify = .start) -> TreeContent {
        Tests.design(Tests.stack(.vertical, spacing: 24, justify: justify),
                     [Tests.leaf(.title, "Checkout"), Tests.leaf(.body, "Two items"), Self.pinned(Self.button("Pay"))])
    }

    /// Every screen's code in one text, each after a line naming its screen, as `SwiftUIExportTests` joins them.
    private static func everyScreensCode(_ content: TreeContent, settings: CodeSettings) -> String {
        content.screens.indices
            .map { "// ----- \(content.screens[$0].name)\n" + Tests.code(content, screen: $0, settings: settings) }
            .joined(separator: "\n")
    }

    /// Three iPhone screens and one MacBook Air screen with pinned children, and an iPhone screen of images that keep
    /// their shapes.
    static func formDesign() -> TreeContent {
        let row = Self.pinned(Tests.container(.group, Tests.stack(.horizontal, spacing: 12),
                                              [Self.button("Back", look: .bordered), Self.button("Pay")]))
        let column: [LayerNode] = [Tests.leaf(.title, "Checkout"), Tests.leaf(.body, "Two items, delivered tomorrow"),
                                   Tests.leaf(.image), row, Self.pinned(Tests.text("Secure payment"))]
        var terms = Tests.text("Terms", frame: CGRect(x: 146, y: 500, width: 100, height: 24))
        terms.style.textAlignment = .center
        let free: [LayerNode] = [Tests.leaf(.title, "Welcome", frame: CGRect(x: 20, y: 80, width: 228, height: 40)),
                                 Tests.leaf(.image, frame: CGRect(x: 20, y: 140, width: 353, height: 200)),
                                 Self.pinned(Tests.leaf(.button, "Continue", frame: CGRect(x: 20, y: 400, width: 353, height: 50))),
                                 Self.pinned(terms)]
        let desktop: [LayerNode] = [Tests.leaf(.title, "Settings"), Self.pinned(Self.button("Save"))]
        let grid = Tests.container(.group, .grid(LayerNode.Grid(columns: 3, columnSpacing: 8, rowSpacing: 8)),
                                   (0..<3).map { _ in Self.shaped("square") })
        var fixed = Self.shaped("4:3")
        fixed.width = LayerNode.Sizing(.fixed)
        fixed.frame.size.width = 200
        let aspect: [LayerNode] = [Self.shaped("16:9"), grid, fixed]
        return Tests.design([(Tests.stack(.vertical, spacing: 24), column), (.free, free),
                             (Tests.stack(.vertical, spacing: 24), desktop), (Tests.stack(.vertical, spacing: 24), aspect)],
                            devices: [nil, nil, "macbook-air", nil],
                            names: ["Pinned Column", "Pinned Free", "Pinned Desktop", "Aspect"])
    }

    /// An image that fills across and keeps `aspect`.
    static func shaped(_ aspect: String) -> LayerNode {
        var image = Tests.leaf(.image)
        image.content[.aspect] = .text(aspect)
        return image
    }

    // MARK: - A column screen

    @Test func aColumnScreensPinsAreWrittenInABottomInset() throws {
        let code = Tests.code(Self.checkout())
        let frame = try #require(code.range(of: ".frame(maxHeight: .infinity, alignment: .top)"))
        let inset = try #require(code.range(of: ".safeAreaInset(edge: .bottom, spacing: 24) {"))
        #expect(frame.upperBound <= inset.lowerBound)
        #expect(Tests.inside(startingWith: ".safeAreaInset(edge: .bottom", in: code).contains("Text(\"Pay\")"))
        #expect(!Tests.inside(startingWith: "VStack(", in: code).contains("Text(\"Pay\")"))
        let padding = try #require(code.range(of: ".padding([.top, .horizontal], "), "the content leaves the bottom to the pins")
        #expect(padding.upperBound <= frame.lowerBound)
    }

    @Test func theRoomAboveThePinsDecidesTheSpacers() {
        let end = Tests.code(Self.checkout(justify: .end))
        #expect(Tests.inside(startingWith: "VStack(", in: end).first == "Spacer()")
        let start = Tests.code(Self.checkout())
        #expect(!Tests.inside(startingWith: "VStack(", in: start).contains("Spacer()"))
    }

    // MARK: - A free screen

    @Test func aFreeScreensPinsAreWrittenInABottomInset() throws {
        let content = Tests.design(.free, [Tests.leaf(.title, "Welcome", frame: CGRect(x: 20, y: 80, width: 228, height: 40)),
                                           Self.pinned(Tests.leaf(.button, "Go", frame: CGRect(x: 40, y: 400, width: 200, height: 50)))])
        let code = Tests.code(content)
        #expect(code.contains(".safeAreaInset(edge: .bottom, spacing: 0) {"))
        let inset = Tests.inside(startingWith: ".safeAreaInset(edge: .bottom", in: code)
        #expect(inset.contains(".padding(.leading, 40)"), "\(inset)")
        #expect(!inset.contains("Text(\"Welcome\")"))
        #expect(code.contains("Text(\"Welcome\")"))
    }

    // MARK: - Exact positions

    @Test func exactPositionsWriteAPinnedChildWhereItIsLaidOut() {
        let code = Tests.code(Self.checkout(), settings: CodeSettings(layout: .absolute))
        #expect(code.contains(".offset(x: 20, y: 748)"))
        #expect(!code.contains("safeAreaInset"))
    }

    // MARK: - The golden

    @Test func theFormGoldenIsWhatIsWritten() throws {
        let written = Self.everyScreensCode(Self.formDesign(), settings: CodeSettings())
        let name = "form-structure.swift"
        if let folder = ProcessInfo.processInfo.environment["LAYER_RECORD_CODE"] {
            try written.write(toFile: (folder as NSString).appendingPathComponent(name + ".txt"), atomically: true, encoding: .utf8)
            return
        }
        let url = try #require(Bundle(for: FormCodeBundleMarker.self).url(forResource: name, withExtension: "txt"))
        #expect(written == (try String(contentsOf: url, encoding: .utf8)))
    }
}
