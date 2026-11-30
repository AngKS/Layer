import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import Layer

/// The canvas's stand-ins for plan 4's view types, drawn from hand-made recipes in Layer's palette, over white, read
/// pixel by pixel (Tasks 2 and 3).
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
        // The slider's value, not a number, is its lowest: the knob at the start, inside the frame.
        let slider = try picture("odd-slider")
        #expect(slider.shows(0xFFFFFF, at: 14, 16))
        #expect(slider.shows(0xE2DFD8, at: 200, 16))
    }

    @Test func everyControlDrawsAtAnySize() throws {
        let sizes = [CGSize.zero, CGSize(width: 1, height: 300), CGSize(width: 300, height: 1)]
        for made in HandMadeRecipes.controls() {
            for size in sizes {
                let view = HandMadeRecipes.view(made, size: size).frame(width: 320, height: 320)
                #expect(ImageRenderer(content: view.environment(ImageLibrary())).cgImage != nil,
                        Comment(rawValue: "\(made.name) at \(size)"))
            }
        }
    }
}
