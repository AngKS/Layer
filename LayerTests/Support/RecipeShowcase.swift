import CoreGraphics
import Foundation
import SwiftUI
import UIKit
@testable import Layer

/// Every kind in about fifty variants, drawn and written, for the recipe goldens (plan 2, Task 1). Later tasks read the
/// same variants, so what they hold must not change: the goldens in `Goldens/` were recorded from them.
enum RecipeShowcase {
    struct Variant {
        /// Unique; the picture is `canvas-<name>.png`.
        var name: String
        var node: LayerNode
        var isLaidOut = false
        var tokens = DesignTokens.standard
    }

    /// The six places a variant is written, in order.
    static let writerPlaces = ["inferred filling", "inferred centred", "inferred inset", "positioned",
                               "laid out fitting", "laid out framed"]

    private static func id(_ n: Int) -> UUID { PropertyShowcase.id(1000 + n) }

    /// The table in the plan, in order: the 16 showcase leaves, then each change, then plan 4's kinds.
    @MainActor static func variants() -> [Variant] {
        let leaves = PropertyShowcase.leaves()
        let names = ["title", "body", "image", "button-bordered", "textField", "divider", "symbol", "text-trailing",
                     "stickyNote", "toggle-off", "avatar", "checkbox-off", "radio-off", "progress", "shape-star", "text-stray"]
        var all: [Variant] = zip(names, leaves).map { Variant(name: $0, node: $1) }
        var counter = 0

        func leaf(_ name: String) -> LayerNode { all.first { $0.name == name }!.node }
        func add(_ name: String, from base: String? = nil, node: LayerNode? = nil, laidOut: Bool = false,
                 tokens: DesignTokens = .standard, _ change: (inout LayerNode) -> Void = { _ in }) {
            var made = node ?? leaf(base!)
            counter += 1
            made.id = id(counter)
            change(&made)
            all.append(Variant(name: name, node: made, isLaidOut: laidOut, tokens: tokens))
        }

        let frame = CGRect(x: 20, y: 60, width: 200, height: 40)
        func fresh(_ kind: ElementKind, text: String = "Hello", frame: CGRect = frame) -> LayerNode {
            .leaf(kind, frame: frame, text: text)
        }

        add("title-leading", from: "title") { $0.style.textAlignment = .leading }
        add("title-laid-out", from: "title", laidOut: true)
        var large = DesignTokens.standard
        large.textSizes.title = 34
        add("title-large", node: fresh(.title), tokens: large)
        add("body-trailing", from: "body") { $0.style.textAlignment = .trailing }
        add("body-laid-out", from: "body", laidOut: true)
        add("body-own-15", from: "body") { $0.style.fontSize = 15 }
        var small = DesignTokens.standard
        small.textSizes.body = 13
        add("body-small-tokens", node: fresh(.body), tokens: small)
        add("button-filled", from: "button-bordered") { $0.content.buttonLook = .filled; $0.style.tint = nil }
        add("button-plain", from: "button-bordered") { $0.content.buttonLook = .plain }
        add("button-radius", from: "button-bordered") { $0.style.cornerRadius = 8; $0.style.textColor = RGBColor(hex: 0x112233) }
        add("button-finished", from: "button-bordered") {
            $0.content.buttonLook = .filled
            $0.style.tint = nil
            $0.style.borderColor = RGBColor(hex: 0xFF0000)
            $0.style.borderWidth = 2
            $0.style.hasShadow = true
            $0.style.opacity = 0.5
        }
        add("textField-centre", from: "textField") { $0.style.textAlignment = .center }
        add("symbol-ink", from: "symbol") { $0.style.tint = nil }
        add("symbol-unknown", from: "symbol") { $0.content.symbol = "not.a.symbol" }
        add("text-empty", from: "text-trailing") { $0.content.text = "" }
        add("text-laid-out", from: "text-trailing", laidOut: true) { $0.style.textAlignment = .leading }
        add("text-turned", from: "text-trailing") { $0.rotation = 15 }
        add("toggle-on", from: "toggle-off") { $0.content.isOn = true }
        add("checkbox-on", from: "checkbox-off") { $0.content.isOn = true }
        add("radio-on", from: "radio-off") { $0.content.isOn = true }
        add("progress-none", from: "progress") { $0.content.value = nil }
        add("progress-nan", from: "progress") { $0.content.value = .nan }
        add("shape-rectangle", from: "shape-star") { $0.content.shape = .rectangle; $0.content.isOn = true }
        add("shape-rounded", from: "shape-star") { $0.content.shape = .roundedRectangle; $0.content.isOn = false }
        add("shape-ellipse", from: "shape-star") { $0.content.shape = .ellipse; $0.content.isOn = true }
        add("shape-capsule", from: "shape-star") { $0.content.shape = .capsule; $0.content.isOn = false }
        add("image-picture", from: "image") { $0.content.imageID = library().picture }
        add("avatar-circle", from: "avatar") {
            $0.frame.size = CGSize(width: 48, height: 48)
            $0.style.borderWidth = 1
        }
        var card = LayerNode(kind: .card)
        card.frame = CGRect(x: 20, y: 60, width: 200, height: 100)
        add("card", node: card)
        var cardTokens = DesignTokens.standard
        cardTokens.card.fill = RGBColor(hex: 0x112233)
        cardTokens.card.radius = 20
        add("card-tokens", node: card, tokens: cardTokens)
        var group = LayerNode(kind: .group)
        group.frame = CGRect(x: 20, y: 60, width: 200, height: 100)
        add("group", node: group)
        var drawing = LayerNode(kind: .drawing)
        drawing.frame = CGRect(x: 20, y: 60, width: 200, height: 100)
        drawing.isLocked = false
        add("drawing", node: drawing)
        // Plan 4's kinds: each showcase leaf, then a new one of its kind at its size.
        for leaf in ComponentShowcase.leaves() {
            add(leaf.kind.rawValue, node: leaf)
            var standard = LayerNode.standard(leaf.kind)
            standard.frame.origin = CGPoint(x: 20, y: 60)
            add("\(leaf.kind.rawValue)-standard", node: standard)
            // A list row with nothing but its words.
            if leaf.kind == .listRow {
                add("listRow-plain", node: standard) { $0.set(.accessory, to: .text("none")) }
            }
            // A tab bar holding as many tabs as it can.
            if leaf.kind == .tabBar {
                add("tabBar-five", node: standard) {
                    $0.set(.items, to: .items(["Home", "Search", "Inbox", "Saved", "Me"].map {
                        PropertyItem(title: $0, symbol: TabSymbols.guess($0) ?? TabSymbols.fallback)
                    }))
                    $0.set(.selection, to: .number(4))
                }
            }
        }
        return all
    }

    @MainActor private static var made: (library: ImageLibrary, picture: UUID)?

    /// An image library holding one 4 x 4 red picture, made with `ImageLibrary.add(ImageImport.prepare(_:)!)`. The same
    /// library every time, so a variant can name its picture.
    @MainActor static func library() -> (library: ImageLibrary, picture: UUID) {
        if let made { return made }
        let size = CGSize(width: 4, height: 4)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let png = UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let library = ImageLibrary()
        let picture = library.add(ImageImport.prepare(png)!)
        made = (library, picture)
        return (library, picture)
    }

    /// The variant's lines from the writer `place` names, its rotation the node's.
    static func written(_ variant: Variant, in place: String) -> [String] {
        let node = variant.node
        func leaf(_ frame: CGRect) -> SwiftUICodeGenerator.Leaf {
            SwiftUICodeGenerator.Leaf(node: node, frame: frame, rotation: node.rotation, tokens: variant.tokens)
        }
        let height = node.frame.height, y = node.frame.minY
        func inferred(x: CGFloat, width: CGFloat) -> [String] {
            SwiftUICodeGenerator.inferredLeaf(leaf(CGRect(x: x, y: y, width: width, height: height)),
                                              margin: 20, contentWidth: 353, screenWidth: 393)
        }
        switch place {
        case "inferred filling": return inferred(x: 20, width: 353)
        case "inferred centred": return inferred(x: 96.5, width: 200)
        case "inferred inset": return inferred(x: 40, width: 200)
        case "positioned": return SwiftUICodeGenerator.positionedLeaf(leaf(node.frame))
        case "laid out fitting": return SwiftUICodeGenerator.laidOutLeaf(leaf(node.frame), frames: [])
        case "laid out framed":
            return SwiftUICodeGenerator.laidOutLeaf(leaf(node.frame), frames: [".frame(maxWidth: .infinity, minHeight: 44)"])
        default: fatalError("no writer place \(place)")
        }
    }

    /// The variant drawn by `ElementView`, framed to its size, at scale 2, with `library()`.
    @MainActor static func picture(of variant: Variant) throws -> CGImage {
        let size = variant.node.frame.size
        let view = ElementView(node: variant.node, isLaidOut: variant.isLaidOut, tokens: variant.tokens)
            .frame(width: size.width, height: size.height)
            .environment(library().library)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { throw PictureError.none(variant.name) }
        return image
    }

    enum PictureError: Error { case none(String) }
}
