import CoreGraphics
import Foundation
@testable import Layer

/// One of every kind that holds something, each holding something, for the property goldens (plan 1, Task 1). Later
/// tasks read the same design, so what it holds and where must not change: the goldens in `Goldens/` were recorded
/// from it.
enum PropertyShowcase {
    /// `00000000-0000-0000-0000-` and `n` as 12 digits.
    static func id(_ n: Int) -> UUID {
        UUID(uuidString: "00000000-0000-0000-0000-" + String(format: "%012d", n))!
    }

    /// The 16 leaves in order, fixed sizing, each at its frame: (20, 60 + 48 x (n - 1)) at 200 x 40, except the
    /// sticky note (the ninth) at (500, 0) at 150 x 150.
    static func leaves() -> [LayerNode] {
        func frame(_ n: Int) -> CGRect {
            n == 9 ? CGRect(x: 500, y: 0, width: 150, height: 150)
                : CGRect(x: 20, y: 60 + 48 * CGFloat(n - 1), width: 200, height: 40)
        }
        return [
            .leaf(.title, frame: frame(1), text: "Welcome back", fontSize: 30, fontWeight: .bold, id: id(1)),
            .leaf(.body, frame: frame(2), text: "Two lines\nof words", textColor: RGBColor(hex: 0x8E8E93), id: id(2)),
            .leaf(.image, frame: frame(3), imageID: id(300), name: "Cover", id: id(3)),
            .leaf(.button, frame: frame(4), text: "Sign in", tint: RGBColor(hex: 0xFF3B30), buttonLook: .bordered, id: id(4)),
            .leaf(.textField, frame: frame(5), text: "Email", id: id(5)),
            .leaf(.divider, frame: frame(6), id: id(6)),
            .leaf(.symbol, frame: frame(7), tint: RGBColor(hex: 0x007AFF), symbol: "heart.fill", id: id(7)),
            .leaf(.text, frame: frame(8), text: "Label", textAlignment: .trailing, id: id(8)),
            .leaf(.stickyNote, frame: frame(9), text: "Note", id: id(9)),
            .leaf(.toggle, frame: frame(10), text: "Wi-Fi", name: "Wi-Fi", isOn: false, id: id(10)),
            .leaf(.avatar, frame: frame(11), name: "Alex", id: id(11)),
            .leaf(.checkbox, frame: frame(12), name: "Agree", isOn: false, id: id(12)),
            .leaf(.radio, frame: frame(13), isOn: false, id: id(13)),
            .leaf(.progress, frame: frame(14), value: 0.25, id: id(14)),
            .leaf(.shape, frame: frame(15), tint: RGBColor(hex: 0x34C759), shape: .star, isOn: false, id: id(15)),
            .leaf(.text, frame: frame(16), text: "Stray", isOn: false, value: 0.3, id: id(16)),
        ]
    }

    /// A column (spacing 12, start) of `leaves()`, each sized to fit.
    static func root() -> LayerNode {
        let fitting: [LayerNode] = leaves().map {
            var leaf = $0
            leaf.width = LayerNode.Sizing(.fit)
            leaf.height = LayerNode.Sizing(.fit)
            return leaf
        }
        return .container(layout: .stack(LayerNode.Stack(axis: .vertical, spacing: 12, alignment: .start)), children: fitting,
                          id: id(100))
    }

    /// The screen "Showcase" on an iPhone, its free root holding every leaf but the sticky note, which is on the canvas.
    static func design() -> TreeContent {
        var all = leaves()
        let note = all.remove(at: 8)
        var root = LayerNode(kind: .group)
        root.id = id(201)
        root.children = all
        var screen = TreeScreen(name: "Showcase", origin: .zero, scale: 1, deviceID: nil, root: root)
        screen.id = id(200)
        var tree = TreeContent()
        tree.screens = [screen]
        var onCanvas = note
        onCanvas.scale = 1
        tree.canvas = [onCanvas]
        return tree
    }
}
