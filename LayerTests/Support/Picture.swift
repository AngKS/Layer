import CoreGraphics
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Layer

/// A picture of a view, made at scale 1, read pixel by pixel.
@MainActor
struct Picture {
    let width: Int
    let height: Int
    private let pixels: [UInt8]

    init(of view: some View) throws {
        let renderer = ImageRenderer(content: view.environment(ImageLibrary()))
        renderer.scale = 1
        try self.init(try #require(renderer.cgImage))
    }

    init(_ image: CGImage) throws {
        width = image.width
        height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        self.pixels = pixels
    }

    /// Red, green and blue at a point, each 0–255.
    func pixel(_ x: CGFloat, _ y: CGFloat) -> [Int] {
        let at = (Int(y) * width + Int(x)) * 4
        return (0..<3).map { Int(pixels[at + $0]) }
    }

    /// Whether the point is `hex`, each channel within 2/255.
    func shows(_ hex: Int, at x: CGFloat, _ y: CGFloat) -> Bool {
        let got = pixel(x, y)
        return [(hex >> 16) & 255, (hex >> 8) & 255, hex & 255].enumerated().allSatisfy { abs(got[$0.offset] - $0.element) <= 2 }
    }

    /// Whether anything dark is drawn along the rows from `top` up to `bottom`, between `left` and `right`.
    func hasInk(rows top: CGFloat, _ bottom: CGFloat, columns left: CGFloat, _ right: CGFloat) -> Bool {
        stride(from: Int(top), to: Int(bottom), by: 1).contains { y in
            stride(from: Int(left), to: Int(right), by: 1).contains { x in pixel(CGFloat(x), CGFloat(y))[0] < 128 }
        }
    }

    /// How many rows, from the first with anything dark in `rect` to the last, its ink spans: 0 for none.
    func inkHeight(in rect: CGRect) -> Int {
        let rows = stride(from: Int(rect.minY), to: Int(rect.maxY), by: 1).filter { y in
            stride(from: Int(rect.minX), to: Int(rect.maxX), by: 1).contains { x in pixel(CGFloat(x), CGFloat(y))[0] < 128 }
        }
        guard let first = rows.first, let last = rows.last else { return 0 }
        return last - first + 1
    }

    /// How many pixels in `rect` are within `tolerance` of `hex` in every channel.
    func count(near hex: Int, in rect: CGRect, within tolerance: Int = 48) -> Int {
        let want = [(hex >> 16) & 255, (hex >> 8) & 255, hex & 255]
        let left = max(Int(rect.minX), 0), right = min(Int(rect.maxX), width)
        let top = max(Int(rect.minY), 0), bottom = min(Int(rect.maxY), height)
        guard left < right, top < bottom else { return 0 }
        var count = 0
        for y in top..<bottom {
            for x in left..<right {
                let got = pixel(CGFloat(x), CGFloat(y))
                if (0..<3).allSatisfy({ abs(got[$0] - want[$0]) <= tolerance }) { count += 1 }
            }
        }
        return count
    }
}
