#if DEBUG
import CoreGraphics
import Foundation

@MainActor
enum FlowDemo {
    static func seed(_ model: AppModel, scale: CGFloat) {
        model.tool = .select
        model.store.apply { $0.screens = screens(scale: scale) }
        model.ink?.zoomToFit()
    }

    static func screens(scale: CGFloat) -> [TreeScreen] {
        let names = ["Home", "Detail", "Sheet", "Cover", "Tab"]
        let tints: [RGBColor] = [
            RGBColor(red: 0.2, green: 0.5, blue: 0.9), RGBColor(red: 0.2, green: 0.7, blue: 0.4),
            RGBColor(red: 0.9, green: 0.6, blue: 0.2), RGBColor(red: 0.8, green: 0.3, blue: 0.4),
            RGBColor(red: 0.5, green: 0.3, blue: 0.8),
        ]
        var screens = names.indices.map { index in
            var screen = TreeScreen(name: names[index], origin: CGPoint(x: 9_000 + CGFloat(index) * 493 * scale, y: 9_500), scale: scale,
                                    deviceID: nil)
            screen.root.children = [
                node(.title, "\(names[index]) page", CGRect(x: 40, y: 80, width: 300, height: 40)),
                swatch(tints[index]),
            ]
            return screen
        }
        let slow = FlowTransition(animation: .system, duration: 1.2, easing: .linear)
        let ids = screens.map(\.id)
        screens[0].root.children += [
            node(.button, "Unlinked", CGRect(x: 40, y: 140, width: 200, height: 50)),
            node(.button, "Push", CGRect(x: 40, y: 210, width: 200, height: 50), .push(screenID: ids[1], transition: slow)),
            node(.button, "Sheet", CGRect(x: 40, y: 280, width: 200, height: 50), .presentSheet(screenID: ids[2], transition: slow)),
            node(.button, "Cover", CGRect(x: 40, y: 350, width: 200, height: 50), .fullScreenCover(screenID: ids[3], transition: slow)),
            node(.button, "Tab", CGRect(x: 40, y: 420, width: 200, height: 50), .switchTab(screenID: ids[4], transition: slow)),
            node(.toggle, "", CGRect(x: 290, y: 150, width: 52, height: 32)),
        ]
        for index in 1..<screens.count {
            screens[index].root.children.append(
                node(.button, "Close \(names[index])", CGRect(x: 40, y: 140, width: 200, height: 50), .dismiss(transition: slow))
            )
        }
        screens[2].root.children.append(
            node(.button, "Push from sheet", CGRect(x: 40, y: 210, width: 200, height: 50), .push(screenID: ids[1], transition: slow))
        )
        return screens
    }

    private static func node(_ kind: ElementKind, _ text: String, _ frame: CGRect, _ interaction: LayerInteraction? = nil) -> LayerNode {
        var node = LayerNode(kind: kind)
        node.content.text = text
        node.frame = frame
        node.interaction = interaction
        return node
    }

    private static func swatch(_ tint: RGBColor) -> LayerNode {
        var node = LayerNode(kind: .shape)
        node.content.shape = .rectangle
        node.style.tint = tint
        node.frame = CGRect(x: 40, y: 520, width: 313, height: 220)
        return node
    }
}
#endif
