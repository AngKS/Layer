import CoreGraphics
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Layer

private final class BundleMarker {}

/// The canvas drawing recipes (plan 2, Task 8): `RecipeView` draws each view type as the stand-in `ElementView` drew,
/// and `ElementView` draws through it. `RecipeGoldenTests` holds every kind's pixels to what they were.
@MainActor
@Suite struct RecipeViewTests {
    @Test func everyKindDrawsAtAnySizeWithoutTrapping() {
        let sizes = [CGSize.zero, CGSize(width: 1, height: 300), CGSize(width: 300, height: 1)]
        let variants = RecipeShowcase.variants()
        #expect(Set(variants.map(\.node.kind)) == Set(ElementKind.allCases))
        for variant in variants {
            for size in sizes {
                var node = variant.node
                node.frame.size = size
                let view = ElementView(node: node, isLaidOut: variant.isLaidOut, tokens: variant.tokens)
                    .frame(width: size.width, height: size.height)
                    .frame(width: 320, height: 320)
                    .environment(RecipeShowcase.library().library)
                #expect(ImageRenderer(content: view).cgImage != nil, Comment(rawValue: "\(variant.name) at \(size)"))
            }
        }
    }

    @Test func aTextsFitComesFromItsRecipe() {
        let shrinking = ElementView.TextFit(lineLimit: 1, shrinks: true, vertical: .center)
        let top = ElementView.TextFit(lineLimit: nil, shrinks: false, vertical: .top)
        let centred = ElementView.TextFit(lineLimit: nil, shrinks: false, vertical: .center)
        for kind in ElementKind.allCases {
            let expected = switch kind {
            case .title: shrinking
            case .text: top
            default: centred
            }
            #expect(ElementView.textFit(for: kind, isLaidOut: false) == expected, Comment(rawValue: kind.rawValue))
            #expect(ElementView.textFit(for: kind, isLaidOut: true) == top, Comment(rawValue: kind.rawValue))
        }
    }

    /// An image's size and every channel of every pixel, through a PNG as the goldens were kept.
    private static func pixels(of image: CGImage) throws -> (width: Int, height: Int, bytes: [UInt8]) {
        let png = try #require(UIImage(cgImage: image).pngData())
        let kept = try #require(UIImage(data: png)?.cgImage)
        let (width, height) = (kept.width, kept.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(kept, in: CGRect(x: 0, y: 0, width: width, height: height))
        return (width, height, bytes)
    }

    @Test func aRecipeViewDrawsWhatElementViewDrew() throws {
        let variants = RecipeShowcase.variants()
        for name in ["toggle-on", "button-plain", "image-picture"] {
            let variant = try #require(variants.first { $0.name == name })
            let node = variant.node
            let view = RecipeView(step: node.kind.spec.recipe.root, reading: RecipeReading(node: node, tokens: variant.tokens),
                                  isLaidOut: variant.isLaidOut)
                .frame(width: node.frame.width, height: node.frame.height)
                .environment(RecipeShowcase.library().library)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let drawn = try #require(renderer.cgImage, Comment(rawValue: name))
            let url = try #require(Bundle(for: BundleMarker.self).url(forResource: "canvas-\(name)", withExtension: "png"))
            let recorded = try #require(UIImage(contentsOfFile: url.path)?.cgImage)
            let (now, then) = (try Self.pixels(of: drawn), try Self.pixels(of: recorded))
            #expect(now.width == then.width && now.height == then.height, Comment(rawValue: name))
            #expect(now.bytes == then.bytes, Comment(rawValue: name))
        }
    }
}
