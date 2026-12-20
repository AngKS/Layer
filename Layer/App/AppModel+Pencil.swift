import SwiftUI
import UIKit

extension AppModel {
    enum SqueezePick: Equatable, Sendable {
        case magicPen
        case sketch
        case select
        case hand
        case color(RGBColor)
    }

    static let squeezeColors: [RGBColor] = [
        Theme.inkTint,
        Theme.accent,
        RGBColor(hex: 0x2F6FED),
        RGBColor(hex: 0x2F9E6B),
        RGBColor(hex: 0xC43C3C),
    ]

    func toggleSqueezePalette(at viewPoint: CGPoint?) {
        if squeezePaletteAt != nil {
            squeezePaletteAt = nil
            return
        }
        squeezePaletteAt = viewPoint ?? hoverPoint ?? CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
    }

    func dismissSqueezePalette() {
        squeezePaletteAt = nil
    }

    func takeSqueezePick(_ pick: SqueezePick) {
        switch pick {
        case .magicPen:
            drawsWithMagicPen = true
            tool = .draw
            ink?.applyPaletteChoice()
        case .sketch:
            drawsWithMagicPen = false
            tool = .draw
            ink?.applyPaletteChoice()
        case .select:
            tool = .select
        case .hand:
            tool = .hand
        case .color(let color):
            inkColor = color
            drawsWithMagicPen = false
            tool = .draw
            ink?.applyPaletteChoice()
        }
        squeezePaletteAt = nil
    }
}
