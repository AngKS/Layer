import A2UICore
import CoreGraphics
import Foundation
@testable import Layer
import OrderedJSON
import SwiftUI
import Testing

@Suite struct ScrollingRowTests {
    private let measure = TextMeasure.shared

    private func shape(_ width: CGFloat, _ height: CGFloat) -> LayerNode {
        var node = LayerNode(kind: .shape)
        node.frame = CGRect(x: 0, y: 0, width: width, height: height)
        return node
    }

    private func words(_ text: String) -> LayerNode {
        var node = LayerNode(kind: .text)
        node.content.text = text
        node.width = LayerNode.Sizing(.fill(weight: 1))
        node.height = LayerNode.Sizing(.fit)
        return node
    }

    private func row(scrolls: Bool, justify: LayerNode.Justify = .start, width: CGFloat, _ children: [LayerNode]) -> LayerNode {
        var node = LayerNode(kind: .group)
        node.layout = .stack(LayerNode.Stack(axis: .horizontal, spacing: 10, justify: justify, scrolls: scrolls))
        node.frame = CGRect(x: 0, y: 0, width: width, height: 100)
        node.children = children
        return node
    }

    private func laidOut(_ node: LayerNode) -> (node: LayerNode, diagnostics: [LayoutDiagnostic]) {
        var node = node
        var diagnostics: [LayoutDiagnostic] = []
        LayoutEngine.layOut(&node, previous: nil, measure: measure, diagnostics: &diagnostics)
        return (node, diagnostics)
    }

    @Test func childrenKeepTheirWidthsAndRunPastTheTrailingEdge() {
        var label = words("A label that is wider than its share")
        label.width = LayerNode.Sizing(.fit)
        let natural = LayoutEngine.size(of: label, proposal: ProposedSize(width: nil, height: nil), measure: measure).width
        let children = [shape(150, 40), label, shape(150, 40)]

        let (scrolling, quiet) = laidOut(row(scrolls: true, justify: .end, width: 300, children))
        let frames = scrolling.children.map(\.frame)
        #expect(scrolling.frame.width == 300)
        #expect(frames[0].minX == 0)
        #expect(frames[0].width == 150 && frames[2].width == 150)
        #expect(abs(frames[1].width - natural) <= 1)
        #expect(abs(frames[1].minX - frames[0].maxX - 10) <= 1 && abs(frames[2].minX - frames[1].maxX - 10) <= 1)
        #expect(frames[2].maxX > 300)
        #expect(quiet.isEmpty)

        let (_, overflow) = laidOut(row(scrolls: false, width: 300, children))
        #expect(overflow.contains { $0.kind == .overflow })
    }

    private func picture() -> LayerNode {
        var node = LayerNode(kind: .image)
        (node.width, node.height) = NaturalSize.defaultSizing(for: .image)
        node.width = LayerNode.Sizing(.fill(weight: 1))
        node.set(.aspect, to: .text("4:3"))
        return node
    }

    private func card() -> LayerNode {
        var node = LayerNode(kind: .card)
        node.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 8))
        (node.width, node.height) = NaturalSize.defaultSizing(for: .card)
        node.children = [words("Inside")]
        return node
    }

    private func button(_ label: String) -> LayerNode {
        var node = LayerNode(kind: .button)
        node.content.text = label
        (node.width, node.height) = NaturalSize.defaultSizing(for: .button)
        return node
    }

    private func naturalWidth(of node: LayerNode) -> CGFloat {
        var fitting = node
        fitting.width = LayerNode.Sizing(.fit)
        return LayoutEngine.size(of: fitting, proposal: ProposedSize(width: nil, height: nil), measure: measure).width
    }

    @Test func aFillChildTakesACarouselCardsShareOfTheRowSoTheNextOneShows() {
        var fitting = words("Fits")
        fitting.width = LayerNode.Sizing(.fit)
        let natural = naturalWidth(of: fitting)
        let (laid, _) = laidOut(row(scrolls: true, width: 353, [picture(), card(), fitting, shape(150, 40)]))
        let frames = laid.children.map(\.frame)
        #expect(abs(frames[0].width - 220) <= 1)
        #expect(frames[1].width == frames[0].width)
        #expect(abs(frames[0].height - frames[0].width * 3 / 4) <= 1)
        #expect(abs(frames[2].width - natural) <= 1)
        #expect(frames[3].width == 150)
        #expect(frames[1].minX < 353 && frames[1].maxX > 353)
    }

    @Test func aFillChildSizedByItsWordsKeepsItsOwnWidth() {
        let buttons = ["All", "Beaches", "Markets"].map(button)
        #expect(buttons.allSatisfy { $0.width.mode == .fill(weight: 1) })
        let (laid, _) = laidOut(row(scrolls: true, width: 353, buttons + [words("A caption")]))
        let frames = laid.children.map(\.frame)
        for (frame, child) in zip(frames, buttons + [words("A caption")]) {
            #expect(abs(frame.width - naturalWidth(of: child)) <= 1, "\(child.content.text): \(frame.width)")
        }
        #expect(frames[0].width < frames[1].width && frames[1].width < 353 * LayerNode.Stack.scrollingFillShare)
    }

    @Test func exportLeavesAFillChildSizedByItsWordsAtItsOwnWidth() throws {
        let chips = SwiftUIExportTests.container(
            .group, .stack(LayerNode.Stack(axis: .horizontal, spacing: 8, alignment: .center, scrolls: true)),
            ["All", "Beaches", "Markets"].map { SwiftUIExportTests.leaf(.button, $0) } + [picture()])
        let lines = SwiftUIExportTests.lines(SwiftUIExportTests.code(SwiftUIExportTests.design(
            SwiftUIExportTests.stack(.vertical, spacing: 16), [chips])))

        let open = try #require(lines.firstIndex(of: "ScrollView(.horizontal, showsIndicators: false) {"))
        let buttons = try lines[open..<#require(lines.firstIndex(of: #"Image("photo")"#))]
        #expect(!buttons.contains { $0.contains("containerRelativeFrame") || $0.contains("width:") || $0.contains("maxWidth") },
                "\(lines.joined(separator: "\n"))")
        #expect(lines.filter { $0 == ".containerRelativeFrame(.horizontal) { length, _ in length * 0.62 }" }.count == 1)
    }

    @Test func theRowTakesTheWidthOfferedAndTheHeightOfItsTallestChild() {
        var scrolling = row(scrolls: true, width: 0, [shape(200, 40), shape(200, 100), shape(200, 60)])
        scrolling.width = LayerNode.Sizing(.fit)
        scrolling.height = LayerNode.Sizing(.fit)

        #expect(LayoutEngine.size(of: scrolling, proposal: ProposedSize(width: 393, height: nil), measure: measure)
            == CGSize(width: 393, height: 100))
        #expect(LayoutEngine.size(of: scrolling, proposal: ProposedSize(width: nil, height: nil), measure: measure)
            == CGSize(width: 620, height: 100))
    }

    @Test func aVerticalStackNeverScrolls() throws {
        var stack = LayerNode.Stack(axis: .vertical, scrolls: true)
        #expect(!stack.scrolls)
        stack.axis = .horizontal
        stack.scrolls = true
        #expect(stack.scrolls)
        stack.axis = .vertical
        #expect(!stack.scrolls)

        let written = Data(#"{"id":"\#(UUID())","kind":"group","layout":{"type":"stack","axis":"vertical","scrolls":true}}"#.utf8)
        let read = try JSONDecoder().decode(LayerNode.self, from: written)
        #expect(!read.scrolls)
        #expect(String(decoding: try JSONEncoder().encode(read), as: UTF8.self).contains("scrolls") == false)
    }

    @Test func anOldFileOpensWithRowsThatDontScroll() throws {
        let written = Data(#"""
            {"id":"\#(UUID())","kind":"group","layout":{"type":"stack","axis":"horizontal","spacing":8,"alignment":"center","justify":"start"}}
            """#.utf8)
        let read = try JSONDecoder().decode(LayerNode.self, from: written)
        #expect(read.layout == .stack(LayerNode.Stack(axis: .horizontal, spacing: 8, alignment: .center)))
        #expect(!read.scrolls)
        #expect(read.unknownPartKeys.isEmpty)
        #expect(String(decoding: try JSONEncoder().encode(read), as: UTF8.self).contains("scrolls") == false)
    }

    @Test func aScrollingRowIsSavedAndOpened() throws {
        let saved = row(scrolls: true, width: 300, [shape(120, 40)])
        let opened = try JSONDecoder().decode(LayerNode.self, from: try JSONEncoder().encode(saved))
        #expect(opened == saved)
        #expect(opened.scrolls)
        #expect(opened.unknownPartKeys.isEmpty)
    }

    @Test func exportWrapsTheRowInAHorizontalScrollView() throws {
        var scrolling = SwiftUIExportTests.container(
            .group, .stack(LayerNode.Stack(axis: .horizontal, spacing: 13, alignment: .center, justify: .spaceBetween, scrolls: true)),
            [SwiftUIExportTests.text("One"), SwiftUIExportTests.text("Two")])
        scrolling.padding = LayerNode.Padding(top: 0, leading: 15, bottom: 0, trailing: 15)
        let code = SwiftUIExportTests.code(SwiftUIExportTests.design(SwiftUIExportTests.stack(.vertical, spacing: 16), [scrolling]))
        let lines = SwiftUIExportTests.lines(code)

        let open = try #require(lines.firstIndex(of: "ScrollView(.horizontal, showsIndicators: false) {"), "\(code)")
        #expect(Array(lines[(open + 1)...(open + 8)]) == [
            "HStack(alignment: .center, spacing: 13) {", #"Text("One")"#, ".font(.body)", #"Text("Two")"#, ".font(.body)", "}",
            ".padding(.horizontal, 15)", "}",
        ], "\(code)")
        #expect(lines.count { $0.hasPrefix(".padding(.horizontal, 15)") } == 1)
        #expect(!lines.contains("Spacer()"))
    }

    @Test func exportSizesAFillChildByTheScrollViewsWidth() throws {
        var images = SwiftUIExportTests.container(
            .group, .stack(LayerNode.Stack(axis: .horizontal, spacing: 12, alignment: .start, scrolls: true)),
            [picture(), picture(), SwiftUIExportTests.text("More", frame: CGRect(x: 0, y: 0, width: 60, height: 20))])
        let plain = SwiftUIExportTests.lines(SwiftUIExportTests.code(SwiftUIExportTests.design(
            SwiftUIExportTests.stack(.vertical, spacing: 16), [images])))
        images.padding = LayerNode.Padding(top: 0, leading: 15, bottom: 0, trailing: 15)
        let padded = SwiftUIExportTests.lines(SwiftUIExportTests.code(SwiftUIExportTests.design(
            SwiftUIExportTests.stack(.vertical, spacing: 16), [images])))

        for (lines, length) in [(plain, "length"), (padded, "(length - 30)")] {
            let open = try #require(lines.firstIndex(of: "ScrollView(.horizontal, showsIndicators: false) {"))
            let held = try lines[open..<#require(lines.firstIndex(of: #"Text("More")"#))]
            #expect(held.filter { $0 == ".containerRelativeFrame(.horizontal) { length, _ in \(length) * 0.62 }" }.count == 2,
                    "\(lines.joined(separator: "\n"))")
            #expect(!held.contains { $0.contains("maxWidth: .infinity)") && !$0.contains("minWidth: 0") })
            #expect(lines.contains(".frame(width: 60, height: 20, alignment: .topLeading)"))
        }
    }

    @Test func a2uiKeepsAFillChildsShareOfAScrollingRow() throws {
        var root = LayerNode(kind: .group)
        root.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 16))
        var images = LayerNode(kind: .group)
        images.layout = .stack(LayerNode.Stack(axis: .horizontal, spacing: 12, alignment: .start, scrolls: true))
        images.children = [picture(), picture(), picture()]
        root.children = [images]

        let result = A2UIImporter.importJSON(Data(A2UIExporter.jsonLines(for: root, surfaceID: "s").utf8))
        #expect(result.diagnostics.isEmpty, "\(result.diagnostics)")
        var read = try #require(result.screens.first?.root.children.first)
        #expect(read.children.map(\.width) == images.children.map(\.width))
        read.frame = CGRect(x: 0, y: 0, width: 353, height: 0)
        let (laid, _) = laidOut(read)
        #expect(laid.children.allSatisfy { abs($0.frame.width - 220) <= 1 }, "\(laid.children.map(\.frame))")
    }

    @Test func a2uiWritesAHorizontalListAndReadsItBack() throws {
        var root = LayerNode(kind: .group)
        root.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 16))
        var first = LayerNode(kind: .text), second = LayerNode(kind: .text)
        first.content.text = "One"
        second.content.text = "Two"
        var scrolling = LayerNode(kind: .group)
        scrolling.layout = .stack(LayerNode.Stack(axis: .horizontal, spacing: 12, alignment: .fill, scrolls: true))
        scrolling.children = [first, second]
        root.children = [scrolling]

        let messages = A2UIExporter.messages(for: root, surfaceID: "s")
        let components = messages.compactMap { $0.object?["updateComponents"]?.object?["components"]?.array }.flatMap(\.self)
            .compactMap(\.object)
        let list = try #require(components.first { $0["component"]?.string == "List" })
        #expect(list["direction"]?.string == "horizontal")
        #expect(list["align"]?.string == "stretch")
        #expect(list["justify"] == nil)
        let validator = PayloadValidator(catalog: LayerCatalog.catalog, config: ValidationConfig(protocolVersion: .v10))
        #expect(throws: Never.self) {
            try validator.validateComponent(Dictionary(uniqueKeysWithValues: list.map { ($0.key, $0.value) }))
        }

        let result = A2UIImporter.importJSON(Data(A2UIExporter.jsonLines(for: root, surfaceID: "s").utf8))
        #expect(result.diagnostics.isEmpty, "\(result.diagnostics)")
        let read = try #require(result.screens.first?.root.children.first)
        #expect(read.layout == scrolling.layout)
        #expect(read.children.map(\.content.text) == ["One", "Two"])
    }

    @Test func aForeignHorizontalListScrollsAndAVerticalOneStaysAColumn() throws {
        let components = """
            {"id":"root","component":"Column","children":["across","down"]},
            {"id":"across","component":"List","direction":"horizontal","children":["a"]},
            {"id":"a","component":"Text","text":"A"},
            {"id":"down","component":"List","children":["b"]},
            {"id":"b","component":"Text","text":"B"}
            """
        let basic = "https://a2ui.org/specification/v1_0/catalogs/basic/catalog.json"
        let result = A2UIImporter.importJSON(Data("""
            [{"version":"1.0","createSurface":{"surfaceId":"s","catalogId":"\(basic)"}},
             {"version":"1.0","updateComponents":{"surfaceId":"s","components":[\(components)]}}]
            """.utf8))
        let root = try #require(result.screens.first?.root)
        #expect(root.children[0].scrolls)
        #expect(!root.children[1].scrolls)
        let nearest = result.diagnostics.filter { $0.reason == .nearestKind }.compactMap(\.componentID)
        #expect(nearest == ["down"])
    }

    @Test func theOutlineReadsAScrollingRow() throws {
        let root = Outline.parse("""
            title: Places
            scrolling row:
              card:
                image
                text: Lisbon
              card:
                image
                text: Porto
            scrolling row: button: All | button: Beaches | button: Cities
            row: text: Wi-Fi | toggle [on]
            """, isComplete: true)
        let rows = root.children.flatMap { $0.isContainer ? [$0] + $0.children : [$0] }.filter {
            if case .stack(let stack) = $0.resolvedLayout { stack.axis == .horizontal } else { false }
        }
        #expect(rows.map(\.scrolls) == [true, true, false])
        #expect(rows[0].children.map(\.kind) == [.card, .card])
        #expect(rows[1].children.map(\.content.text) == ["All", "Beaches", "Cities"])
    }

    @Test func theFullGrammarNamesAScrollingRowAndTheCompactOneDoesNot() {
        #expect(ScreenPrompt.grammar(.full).contains(Outline.scrollingRow))
        #expect(!ScreenPrompt.grammar(.compact).contains(Outline.scrollingRow))
        #expect(A2UIPrompt.form.contains(#"- List: children, side by side, and direction horizontal"#))
        let layout = LayerNode.Layout.stack(LayerNode.Stack(axis: .horizontal, spacing: 12, scrolls: true))
        #expect(CanvasPicture.words(for: layout) == "scrolling row, spacing 12")
    }

    @MainActor
    @Test func theCanvasClipsAScrollingRowToItsFrame() throws {
        func drawn(scrolls: Bool) throws -> (inside: Bool, past: Bool) {
            var red = shape(200, 100)
            red.frame.origin.x = 150
            red.style.tint = RGBColor(hex: 0xFF0000)
            var scrolling = row(scrolls: scrolls, width: 200, [red])
            scrolling.width = LayerNode.Sizing(.fixed)
            var holder = LayerNode(kind: .group)
            holder.layout = .free
            holder.frame = CGRect(x: 0, y: 0, width: 400, height: 100)
            holder.children = [scrolling]
            let view = NodeView(node: holder)
                .frame(width: 400, height: 100)
                .environment(RecipeShowcase.library().library)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            let image = try #require(renderer.cgImage)
            return (try Self.isRed(image, x: 175, y: 50), try Self.isRed(image, x: 300, y: 50))
        }
        #expect(try drawn(scrolls: true) == (inside: true, past: false))
        #expect(try drawn(scrolls: false) == (inside: true, past: true))
    }

    private static func isRed(_ image: CGImage, x: Int, y: Int) throws -> Bool {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return pixel[0] > 200 && pixel[1] < 60 && pixel[2] < 60 && pixel[3] > 200
    }
}
