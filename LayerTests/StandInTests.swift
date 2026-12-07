import CoreGraphics
import Foundation
@testable import Layer
import SwiftUI
import Testing

@MainActor
@Suite struct StandInTests {
    private func picture(_ name: String) throws -> Picture {
        try Picture(of: HandMadeRecipes.view(HandMadeRecipes.made(name)).background(Color.white))
    }

    @Test func theChosenSegmentIsAWhitePill() throws {
        let picture = try picture("segmented")
        #expect(picture.shows(0xFFFFFF, at: 150, 4))
        #expect(picture.shows(0xE8E5DE, at: 50, 4))
        #expect(picture.shows(0xE8E5DE, at: 250, 4))
    }

    @Test func theSliderIsFilledToItsValue() throws {
        let picture = try picture("slider")
        #expect(picture.shows(0xFF0000, at: 40, 14))
        #expect(picture.shows(0xFFFFFF, at: 82, 14))
        #expect(picture.shows(0xE2DFD8, at: 200, 14))
    }

    @Test func theStepperHasTwoHalves() throws {
        let picture = try picture("stepper")
        #expect(picture.shows(0xE8E5DE, at: 216, 6))
        #expect(picture.shows(0xE8E5DE, at: 290, 6))
        #expect(picture.shows(0xB8B5AE, at: 253, 16))
        #expect(picture.hasInk(rows: 0, 32, columns: 206, 253))
        #expect(picture.hasInk(rows: 0, 32, columns: 253, 300))
        #expect(picture.hasInk(rows: 0, 32, columns: 0, 200))
    }

    @Test func thePickersChevronsAreInTheTint() throws {
        let picture = try picture("menu")
        #expect(picture.count(near: 0xFF0000, in: CGRect(x: 270, y: 0, width: 30, height: 44)) > 10)
        #expect(picture.count(near: 0xFF0000, in: CGRect(x: 0, y: 0, width: 120, height: 44)) == 0)
    }

    @Test func aControlDrawsOddValuesWithoutTrapping() throws {
        for name in ["odd-slider", "odd-stepper", "odd-segmented"] {
            let picture = try picture(name)
            #expect(picture.width == 300 && picture.height == 32, Comment(rawValue: name))
        }
        let slider = try picture("odd-slider")
        #expect(slider.shows(0xFFFFFF, at: 14, 16))
        #expect(slider.shows(0xE2DFD8, at: 200, 16))
    }

    @Test func everyControlDrawsAtAnySize() throws {
        let sizes = [CGSize.zero, CGSize(width: 1, height: 300), CGSize(width: 300, height: 1)]
        for made in HandMadeRecipes.controls() + HandMadeRecipes.newKinds() {
            for size in sizes {
                let view = HandMadeRecipes.view(made, size: size).frame(width: 320, height: 320)
                #expect(ImageRenderer(content: view.environment(ImageLibrary())).cgImage != nil,
                        Comment(rawValue: "\(made.name) at \(size)"))
            }
        }
    }
}

extension StandInTests {
    private func pixels(_ made: HandMadeRecipes.Made) throws -> [UInt8] {
        let renderer = ImageRenderer(content: HandMadeRecipes.view(made).background(Color.white).environment(ImageLibrary()))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }

    @Test func theListRowsChevronIsShownOnlyWithIt() throws {
        let edge = CGRect(x: 284, y: 0, width: 16, height: 44)
        #expect(try picture("row").count(near: 0xB8B5AE, in: edge) > 5)
        #expect(try picture("row-plain").count(near: 0xB8B5AE, in: edge) == 0)
    }

    @Test func theTabBarsChosenItemIsTinted() throws {
        let bar = try picture("bar")
        #expect(bar.count(near: 0xFF0000, in: CGRect(x: 100, y: 0, width: 100, height: 56)) > 20)
        #expect(bar.count(near: 0xFF0000, in: CGRect(x: 0, y: 0, width: 100, height: 56)) == 0)
        #expect(bar.count(near: 0xFF0000, in: CGRect(x: 200, y: 0, width: 100, height: 56)) == 0)
    }

    @Test func longWordsInASmallFrameStayOnOneLine() throws {
        for name in ["long-row", "long-bar", "long-segmented"] {
            let made = HandMadeRecipes.made(name)
            let size = made.size
            let picture = try Picture(of: HandMadeRecipes.view(made)
                .frame(width: size.width, height: size.height * 2, alignment: .top)
                .background(Color.white))
            #expect(picture.height == Int(size.height * 2), Comment(rawValue: name))
            #expect(!Self.isMarked(picture, rows: size.height, size.height * 2), Comment(rawValue: name))
            #expect(Self.isMarked(picture, rows: 0, size.height), Comment(rawValue: name))
        }
    }

    private static func isMarked(_ picture: Picture, rows top: CGFloat, _ bottom: CGFloat) -> Bool {
        stride(from: Int(top), to: min(Int(bottom), picture.height), by: 1).contains { y in
            (0..<picture.width).contains { x in picture.pixel(CGFloat(x), CGFloat(y)).contains { $0 < 215 } }
        }
    }

    @Test func anUnknownSymbolIsDrawnAsTheFallback() throws {
        let fallback = SystemSymbol.resolve("nope.nope")
        var row = HandMadeRecipes.made("unknown-row")
        let unknownRow = try pixels(row)
        row.node.content.others["mark"] = .text(fallback)
        #expect(try pixels(row) == unknownRow)

        var bar = HandMadeRecipes.made("unknown-bar")
        let unknownBar = try pixels(bar)
        var tabs = HandMadeRecipes.tabs
        tabs[2].symbol = fallback
        bar.node.content.others["tabs"] = .items(tabs)
        #expect(try pixels(bar) == unknownBar)
    }

    @Test func everyPartDrawsAtAnySize() throws {
        let sizes = [CGSize.zero, CGSize(width: 1, height: 300), CGSize(width: 300, height: 1)]
        for made in HandMadeRecipes.parts() {
            for size in sizes {
                let view = HandMadeRecipes.view(made, size: size).frame(width: 320, height: 320)
                #expect(ImageRenderer(content: view.environment(ImageLibrary())).cgImage != nil,
                        Comment(rawValue: "\(made.name) at \(size)"))
            }
        }
    }
}
