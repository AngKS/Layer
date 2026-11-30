import CoreGraphics
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Layer

// What the canvas draws, what each code writer writes and how big each kind is, pinned before the component
// catalogue's recipes replace how each is made (plan 2). The records were made from today's code, with
// `RecipeShowcase`: every kind in about fifty variants, drawn by `ElementView` at scale 2 and compared pixel for pixel,
// and written by each of the three writers in six places.
//
// To record again on purpose, run this suite with the environment variable TEST_RUNNER_LAYER_RECORD_RECIPES set to a
// folder on this Mac, then copy what it writes into `Goldens/` (the `canvas-*.png` files into `Goldens/Canvas/`).
// When LAYER_RECORD_RECIPES is set, each test writes its files and returns.

private final class BundleMarker {}

@Suite("Recipes pinned")
@MainActor
struct RecipeGoldenTests {
    private static func record(_ data: Data, as file: String) throws -> Bool {
        guard let folder = ProcessInfo.processInfo.environment["LAYER_RECORD_RECIPES"] else { return false }
        let folderURL = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        try data.write(to: folderURL.appendingPathComponent(file))
        return true
    }

    private static func resource(_ name: String, _ ext: String) throws -> Data {
        let url = try #require(Bundle(for: BundleMarker.self).url(forResource: name, withExtension: ext))
        return try Data(contentsOf: url)
    }

    /// An image's size and every channel of every pixel, drawn into one RGBA context.
    private static func pixels(of image: CGImage) throws -> (width: Int, height: Int, bytes: [UInt8]) {
        let (width, height) = (image.width, image.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return (width, height, bytes)
    }

    private static func png(_ image: CGImage) throws -> Data {
        try #require(UIImage(cgImage: image).pngData())
    }

    /// Whether `image` is the recorded picture `name`, with a message naming the first pixel that differs.
    private static func matches(_ image: CGImage, golden name: String) throws -> String? {
        let recorded = try #require(UIImage(data: try resource(name, "png"))?.cgImage, "\(name).png")
        // Both sides through a PNG, as the record was made: a nearly clear pixel is not kept exactly by one.
        let kept = try #require(UIImage(data: try png(image))?.cgImage)
        let (now, then) = (try pixels(of: kept), try pixels(of: recorded))
        if (now.width, now.height) != (then.width, then.height) {
            return "\(name) is \(now.width) x \(now.height), recorded \(then.width) x \(then.height)"
        }
        if let index = zip(now.bytes, then.bytes).enumerated().first(where: { $0.element.0 != $0.element.1 })?.offset {
            let pixel = index / 4
            return "\(name): pixel (\(pixel % now.width), \(pixel / now.width)) channel \(index % 4) is "
                + "\(now.bytes[index]), recorded \(then.bytes[index])"
        }
        return nil
    }

    private static func showcaseScreen() throws -> CGImage {
        let tree = PropertyShowcase.design()
        let screen = try #require(tree.screens.first)
        let view = ScreenView(screen: screen, device: tree.device(of: screen), tokens: tree.settings.tokens, showsName: false)
            .environment(RecipeShowcase.library().library)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        return try #require(renderer.cgImage)
    }

    @Test func everyKindIsDrawnAsRecorded() throws {
        let variants = RecipeShowcase.variants()
        #expect(Set(variants.map(\.name)).count == variants.count)
        if ProcessInfo.processInfo.environment["LAYER_RECORD_RECIPES"] != nil {
            for variant in variants { _ = try Self.record(Self.png(try RecipeShowcase.picture(of: variant)), as: "canvas-\(variant.name).png") }
            _ = try Self.record(Self.png(try Self.showcaseScreen()), as: "canvas-showcase-screen.png")
            return
        }
        for variant in variants {
            let message = try Self.matches(try RecipeShowcase.picture(of: variant), golden: "canvas-\(variant.name)")
            #expect(message == nil, Comment(rawValue: message ?? ""))
        }
        let message = try Self.matches(try Self.showcaseScreen(), golden: "canvas-showcase-screen")
        #expect(message == nil, Comment(rawValue: message ?? ""))
    }

    @Test func everyKindIsWrittenAsRecorded() throws {
        var lines: [String] = []
        for variant in RecipeShowcase.variants() {
            for place in RecipeShowcase.writerPlaces {
                lines.append("## \(variant.name) | \(place)")
                lines += RecipeShowcase.written(variant, in: place)
            }
        }
        let tree = PropertyShowcase.design()
        let screen = try #require(tree.screens.first)
        let context = SwiftUICodeGenerator.Context(tree)
        lines.append("## screen structure")
        lines += SwiftUICodeGenerator.code(for: screen, in: context, settings: CodeSettings()).components(separatedBy: "\n")
        lines.append("## screen exact")
        lines += SwiftUICodeGenerator.code(for: screen, in: context, settings: CodeSettings(layout: .absolute))
            .components(separatedBy: "\n")
        let text = lines.joined(separator: "\n") + "\n"
        if try Self.record(Data(text.utf8), as: "Code-kinds.txt") { return }
        try Self.compare(text, with: String(decoding: try Self.resource("Code-kinds", "txt"), as: UTF8.self))
    }

    /// Line by line, so that a difference names its section.
    private static func compare(_ text: String, with recorded: String) throws {
        let (now, then) = (text.components(separatedBy: "\n"), recorded.components(separatedBy: "\n"))
        #expect(now.count == then.count)
        var section = ""
        for (line, expected) in zip(now, then) {
            if line.hasPrefix("## ") { section = String(line.dropFirst(3)) }
            #expect(line == expected, Comment(rawValue: section))
        }
    }

    private static func n(_ value: CGFloat) -> String {
        let rounded = (Double(value) * 100).rounded() / 100
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }

    private static func s(_ size: CGSize) -> String { "\(n(size.width))x\(n(size.height))" }

    private static func naturalSizes() -> String {
        var other = DesignTokens.standard
        other.textSizes = DesignTokens.TextSizes(title: 34, body: 13, text: 19)
        let measure = TextMeasure.shared
        return ElementKind.allCases.map { kind -> String in
            var node = LayerNode.standard(kind)
            let sizes = [nil, 120, 400].map { (width: CGFloat?) in s(NaturalSize.of(node, width: width, measure: measure)) }
            node.content.text = "Supercalifragilisticexpialidocious"
            node.frame.size.width = 60
            var root = LayerNode.container(layout: .stack(LayerNode.Stack(axis: .vertical, spacing: 0, alignment: .start)),
                                           frame: CGRect(x: 0, y: 0, width: 60, height: 400),
                                           width: LayerNode.Sizing(.fixed), height: LayerNode.Sizing(.fixed), children: [node])
            var diagnostics: [LayoutDiagnostic] = []
            LayoutEngine.layOut(&root, previous: nil, measure: measure, diagnostics: &diagnostics)
            let tooWide = diagnostics.contains { $0.node == node.id && $0.kind == .textTooWide }
            let plain = LayerNode.standard(kind)
            return "\(kind.rawValue) | natural nil \(sizes[0]), 120 \(sizes[1]), 400 \(sizes[2])"
                + " | takesTheWidthOffered \(NaturalSize.takesTheWidthOffered(kind)) | keepsItsShape \(NaturalSize.keepsItsShape(kind))"
                + " | font \(n(NaturalSize.fontSize(of: plain, tokens: .standard))) / \(n(NaturalSize.fontSize(of: plain, tokens: other)))"
                + " | measuredDifferently \(NaturalSize.isMeasuredDifferently(plain, with: .standard, and: other))"
                + " | textTooWide \(tooWide)"
        }.joined(separator: "\n") + "\n"
    }

    @Test func everyKindsNaturalSizeIsAsRecorded() throws {
        let text = Self.naturalSizes()
        if try Self.record(Data(text.utf8), as: "NaturalSizes.txt") { return }
        try Self.compare(text, with: String(decoding: try Self.resource("NaturalSizes", "txt"), as: UTF8.self))
    }
}
