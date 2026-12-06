import CoreGraphics
import Foundation

extension TreeRules {
    static func laidOut(_ root: LayerNode, deviceID: String?, settings: CanvasSettings, previous: LayerNode?,
                        measure: TextMeasure = .shared) -> LayerNode {
        laidOutReporting(root, deviceID: deviceID, settings: settings, previous: previous, measure: measure).root
    }

    static func laidOutReporting(_ root: LayerNode, deviceID: String?, settings: CanvasSettings, previous: LayerNode?,
                                 measure: TextMeasure = .shared) -> (root: LayerNode, diagnostics: [LayoutDiagnostic]) {
        #if DEBUG
        GenerationWork.laidOutAhead(root.id, onMainThread: Thread.isMainThread)
        #endif
        var content = TreeContent()
        content.settings = settings
        content.screens = [TreeScreen(name: "", origin: .zero, scale: 1, deviceID: deviceID, root: root)]
        var before: TreeContent?
        if let previous {
            var earlier = content
            earlier.screens[0].root = previous
            before = earlier
        }
        let diagnostics = apply(to: &content, after: before, measure: measure)
        return (content.screens[0].root, diagnostics)
    }
}
