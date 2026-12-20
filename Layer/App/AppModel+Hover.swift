import CoreGraphics
import Foundation

extension AppModel {
    func drawing(at point: CGPoint) -> NodeRef? {
        ink?.drawing(at: point, tolerance: 14 / viewport.scale).map { .init(host: .canvas, node: $0) }
    }

    func hoverTarget(at viewPoint: CGPoint, skippingDrawings: Bool = false) -> CanvasSelection? {
        let point = viewport.canvasPoint(for: viewPoint)
        if !skippingDrawings, let drawing = drawing(at: point) { return .element(drawing) }
        let targets = store.treeTargets(entered: enteredGroups)
        if let hit = topmost(at: point, among: targets.hosts[.canvas] ?? [], on: .canvas, skippingDrawings: skippingDrawings) {
            return .element(hit)
        }
        let tree = store.tree
        let showsNames = store.canvas.showsFrameNames
        for screen in tree.screens.reversed() {
            if let hit = topmost(at: point, among: targets.hosts[.screen(screen.id)] ?? [], on: .screen(screen.id), skippingDrawings: skippingDrawings) {
                return .element(hit)
            }
            let device = tree.device(of: screen)
            if screen.canvasFrame(on: device).contains(point) || (showsNames && screen.labelFrame(on: device).contains(point)) {
                return .screen(screen.id)
            }
        }
        return nil
    }

    private func topmost(
        at point: CGPoint, among targets: [TreeTargets.Target], on host: NodeRef.Host, skippingDrawings: Bool
    ) -> NodeRef? {
        for target in targets.reversed() where target.shape.contains(point) {
            if target.isContainer {
                if let leaf = TreeTargets.leaf(at: point, in: target.id, content: store.tree, index: store.index) {
                    return .init(host: host, node: leaf)
                }
            } else if skippingDrawings, store.node(target.id)?.kind == .drawing {
                continue
            }
            return .init(host: host, node: target.id)
        }
        return nil
    }
}
