import CoreGraphics
import Foundation

extension VoiceToolbox {
    func show(target: String) -> String {
        guard let model else { return gone }
        let word = target.lowercased().trimmingCharacters(in: .whitespaces)
        if ["all", "everything", "fit", "the whole canvas"].contains(word) {
            model.ink?.zoomToFit()
            return done("Showing everything.")
        }
        if Self.pan(named: target) != nil { return pan(direction: target) }
        if VoiceHandles.tidied(target)?.hasPrefix("S") == true {
            switch find(screen: target) {
            case .success(let screen):
                DesignActions.reveal(.screen(screen.id), in: model, selecting: scope == nil)
                return done("Showing “\(screen.name)”.")
            case .failure(let refusal):
                return failed(refusal.line)
            }
        }
        switch find(element: target) {
        case .success(let found):
            DesignActions.reveal(.element(found.ref), in: model, selecting: scope == nil)
            return done("Showing \(Self.describe(found.node)).")
        case .failure(let refusal):
            return failed(refusal.line)
        }
    }

    func pan(direction: String) -> String {
        guard let model else { return gone }
        guard let pan = Self.pan(named: direction) else {
            return failed("I can move the view up, down, left or right, not “\(direction)”.")
        }
        if model.canvasSize != .zero {
            let visible = model.viewport.visibleRect(in: model.canvasSize)
            model.ink?.glide(toCenter: Self.centre(of: visible, panned: pan.shift), scale: model.viewport.scale)
        }
        return done("Moved the view \(pan.name).")
    }

    func zoom(to level: String) -> String {
        guard let model else { return gone }
        let word = level.lowercased().trimmingCharacters(in: .whitespaces)
        switch word {
        case "in", "closer":
            model.ink?.zoom(to: model.zoomScale * 1.25)
            return done("Zoomed in.")
        case "out", "further":
            model.ink?.zoom(to: model.zoomScale / 1.25)
            return done("Zoomed out.")
        case "fit", "all", "everything":
            model.ink?.zoomToFit()
            return done("Showing everything.")
        default:
            let digits = word.hasSuffix("%") ? String(word.dropLast()) : word
            guard let percent = Double(digits.trimmingCharacters(in: .whitespaces)), percent > 0 else {
                return failed("I can zoom in, out, to fit, or to a percentage such as 150.")
            }
            let scale = min(max(CGFloat(percent) / 100, Viewport.zoomRange.lowerBound), Viewport.zoomRange.upperBound)
            model.ink?.zoom(to: scale)
            return done("Zoomed to \(Int((scale * 100).rounded()))%.")
        }
    }

    static func pan(named target: String) -> (name: String, shift: CGVector)? {
        let said = target.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let little: Set<String> = ["bit", "little", "slightly", "touch"]
        let empty: Set<String> = ["pan", "scroll", "move", "go", "the", "view", "canvas", "a", "to", "it"]
        let ways = said.filter { !little.contains($0) && !empty.contains($0) }
        guard ways.count == 1 else { return nil }
        let isLittle = said.contains(where: little.contains)
        let share: CGFloat = isLittle ? 0.3 : 0.6
        let way: String
        let shift: CGVector
        switch ways[0] {
        case "up", "upward", "upwards": (way, shift) = ("up", CGVector(dx: 0, dy: -share))
        case "down", "downward", "downwards": (way, shift) = ("down", CGVector(dx: 0, dy: share))
        case "left": (way, shift) = ("left", CGVector(dx: -share, dy: 0))
        case "right": (way, shift) = ("right", CGVector(dx: share, dy: 0))
        default: return nil
        }
        return (isLittle ? "\(way) a little" : way, shift)
    }

    static func centre(of visible: CGRect, panned shift: CGVector) -> CGPoint {
        CGPoint(x: visible.midX + shift.dx * visible.width, y: visible.midY + shift.dy * visible.height)
    }
}
