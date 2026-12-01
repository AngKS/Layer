#if DEBUG
import CoreGraphics
import Foundation
import SwiftUI

/// Draws the reference demo's five sketches with the Magic Pen's own canvas, so the whole path
/// from ink to elements can be watched and screenshotted in the simulator.
///
/// Launch with `-LayerDemo all` (or a comma-separated subset of
/// `screen,button,title,image,body`; `closeCall`, `toggle`, `avatar`, `scratch` and `note`
/// can be asked for by name too). `-LayerDemoEnd` picks the closing state:
/// `select:<kind>`, `adjust:<kind>`, `layers` or `code`.
@MainActor
enum DemoScript {
    static func runIfRequested(on model: AppModel) async {
        let defaults = UserDefaults.standard
        guard let requested = defaults.string(forKey: "LayerDemo") else { return }
        let steps = requested == "all"
            ? ["screen", "button", "title", "image", "body"]
            : requested.split(separator: ",").map(String.init)
        await run(steps, on: model)

        guard let ending = defaults.string(forKey: "LayerDemoEnd") else { return }
        try? await Task.sleep(for: .milliseconds(600))
        let parts = ending.split(separator: ":").map(String.init)
        switch parts.first {
        case "layers", "code":
            model.panelTab = parts[0] == "code" ? .code : .layers
            withAnimation(.smooth(duration: 0.35)) { model.isLayersOpen = true }
        case "select", "adjust":
            guard let screen = model.store.tree.screens.first,
                  let kind = parts.dropFirst().first.flatMap(ElementKind.init(rawValue:)),
                  let leaf = screen.root.leaves.first(where: { $0.kind == kind })
            else { return }
            model.tool = .select
            model.selection = .element(.init(host: .screen(screen.id), node: leaf.id))
            model.isAdjusting = parts[0] == "adjust"
        default:
            break
        }
    }

    /// Draws each step's sketch with the Magic Pen, once the canvas is up, and reads it. It is read at once rather than
    /// after the pen's pause, whatever Convert After a Pause says: that setting is remembered between launches, and the
    /// UI tests that read by hand turn it off, so a demo left to it after one of them read nothing.
    static func run(_ steps: [String], on model: AppModel) async {
        await wait { model.ink != nil && model.canvasSize != .zero }
        for step in steps {
            guard let sketch = sketch(for: step, on: model) else { continue }
            model.ink?.appendSketch(sketch)
            model.convertNow()
            await wait { !model.isBusy }
        }
    }

    private static func sketch(for step: String, on model: AppModel) -> [[CGPoint]]? {
        if step == "screen" {
            // In the middle of what the canvas is showing, between the top bar and the
            // controls and palette along the bottom.
            let visible = model.viewport.visibleRect(in: model.canvasSize)
            let rect = CGRect(x: visible.midX - 130, y: visible.minY + 124 / model.viewport.scale, width: 260, height: 560)
            return [SketchSamples.box(rect, radius: 26)]
        }
        let tree = model.store.tree
        guard let screen = tree.screens.first else { return nil }
        func onScreen(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
            screen.placement.canvasRect(for: CGRect(x: x, y: y, width: width, height: height))
        }
        switch step {
        case "button":
            let rect = onScreen(28, 738, 337, 60)
            return [SketchSamples.box(rect, radius: rect.height / 2)]
        case "title":
            return [SketchSamples.wave(onScreen(150, 112, 96, 40), humps: 3)]
        case "image":
            let rect = onScreen(34, 186, 326, 364)
            return [SketchSamples.box(rect, radius: rect.width * 0.14)] + SketchSamples.cross(rect)
        case "body":
            return [SketchSamples.wave(onScreen(52, 588, 290, 28), humps: 8)]
        case "closeCall":
            // A wide box whose corners are rounder than a text field's and squarer than a
            // button's: it is read as one, and the other is offered.
            let rect = onScreen(30, 640, 330, 56)
            return [SketchSamples.box(rect, radius: rect.height * 0.22)]
        case "toggle":
            let rect = onScreen(300, 640, 56, 30)
            return [SketchSamples.box(rect, radius: rect.height / 2)]
        case "avatar":
            let rect = onScreen(30, 60, 64, 64)
            return [SketchSamples.box(rect, radius: rect.width / 2)]
        case "scratch":
            // Scrubbed back and forth over the body text.
            let rect = onScreen(120, 586, 150, 40)
            var points: [CGPoint] = []
            for pass in 0...6 {
                let y = rect.minY + rect.height * CGFloat(pass) / 6
                for step in 0...20 {
                    let t = CGFloat(step) / 20
                    points.append(CGPoint(x: pass.isMultiple(of: 2) ? rect.minX + rect.width * t : rect.maxX - rect.width * t, y: y))
                }
            }
            return [points]
        case "note":
            let frame = screen.canvasFrame(on: tree.device(of: screen))
            return [SketchSamples.box(CGRect(x: frame.maxX + 60, y: frame.minY + 40, width: 140, height: 130), radius: 6)]
        default:
            return nil
        }
    }

    private static func wait(for limit: Duration = .seconds(30), until condition: () -> Bool) async {
        let deadline = ContinuousClock.now + limit
        // Give a change time to register before checking that it has settled.
        try? await Task.sleep(for: .milliseconds(300))
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}
#endif
