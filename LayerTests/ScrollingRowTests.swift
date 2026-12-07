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
        let label = words("A label that is wider than its share")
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

        let (squeezed, overflow) = laidOut(row(scrolls: false, width: 300, children))
        #expect(squeezed.children[1].frame.width == 0)
        #expect(overflow.contains { $0.kind == .overflow })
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
