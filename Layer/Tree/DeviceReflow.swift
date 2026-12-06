import CoreGraphics
import Foundation

enum DeviceReflow {
    static func frames(for root: LayerNode, from old: DeviceFrame, to new: DeviceFrame,
                       tokens: DesignTokens = .standard) -> [UUID: CGRect] {
        guard root.resolvedLayout == .free, old.size != new.size, isLength(old.size.width), isLength(old.size.height),
              isLength(new.size.width), isLength(new.size.height)
        else { return [:] }
        var frames: [UUID: CGRect] = [:]
        for child in root.children where !child.isLocked {
            if let scaled = scaled(child, from: old, to: new, tokens: tokens) {
                frames.merge(scaled) { _, scaled in scaled }
                continue
            }
            guard let moved = frame(of: child, from: old, to: new), moved != child.frame else { continue }
            frames[child.id] = moved
        }
        return frames
    }

    private static func frame(of node: LayerNode, from old: DeviceFrame, to new: DeviceFrame) -> CGRect? {
        let frame = node.frame
        guard [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite) else { return nil }
        let width = old.size.width, newWidth = new.size.width
        let degrees = Rotation.normalized(node.rotation ?? 0)
        var moved = frame
        let placement = node.sketch?.placement ?? .of(frame, screenWidth: width, margin: old.margin)
        if placement == .fixed { return nil }
        if degrees == 0, node.width.mode == .fixed, frame.minX <= 0, frame.maxX >= width {
            moved.size.width = whole(newWidth + (frame.maxX - width) - frame.minX)
        } else {
            switch placement {
            case .fixed, .leading:
                break
            case .trailing:
                moved.origin.x = whole(newWidth - (width - frame.maxX) - frame.width)
            case .centered:
                moved.origin.x = whole((newWidth - frame.width) / 2 + (frame.midX - width / 2))
            case .proportional:
                let ratio = newWidth / width
                if degrees == 0, node.width.mode == .fixed {
                    moved.origin.x = whole(frame.minX * ratio)
                    moved.size.width = whole(frame.width * ratio)
                } else {
                    moved.origin.x = whole(frame.midX * ratio - frame.width / 2)
                }
            }
        }
        if degrees == 0, node.height.mode == .fixed, frame.minY <= 0, frame.maxY >= old.size.height {
            moved.size.height = whole(new.size.height + (frame.maxY - old.size.height) - frame.minY)
        }
        return kept(moved, turnedBy: degrees, inside: new.size, past: overhang(of: frame, turnedBy: degrees, on: old.size))
    }

    private static func scaled(_ node: LayerNode, from old: DeviceFrame, to new: DeviceFrame,
                               tokens: DesignTokens) -> [UUID: CGRect]? {
        let frame = node.frame
        guard node.kind == .group, node.sketch?.decidedBy == .structure, Rotation.normalized(node.rotation ?? 0) == 0,
              [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite) else { return nil }
        switch node.resolvedLayout {
        case .stack, .grid: break
        case .free, .overlay: return nil
        }
        let shown = node.children.filter { !$0.isHidden }
        let inside = frame.width - node.padding.leading - node.padding.trailing
        guard !shown.isEmpty, shown.allSatisfy({ member in
            if member.kind == .card, member.frame.width >= inside - 0.5, member.children.contains(where: fillsAcross) {
                return true
            }
            let onScreen = member.frame.offsetBy(dx: frame.minX, dy: frame.minY)
            return (member.sketch?.placement ?? .of(onScreen, screenWidth: old.size.width, margin: old.margin)) == .proportional
        }) else { return nil }
        let ratio = new.size.width / old.size.width
        var frames: [UUID: CGRect] = [:]
        var container = node
        for index in container.children.indices {
            let member = container.children[index]
            guard member.width.mode == .fixed, !member.isLocked, Rotation.normalized(member.rotation ?? 0) == 0,
                  member.frame.width.isFinite else { continue }
            container.children[index].frame.size.width = whole(member.frame.width * ratio)
            if container.children[index].frame != member.frame { frames[member.id] = container.children[index].frame }
        }
        container.frame.origin.x = whole(frame.minX * ratio)
        if container.width.mode == .fixed { container.frame.size.width = whole(frame.width * ratio) }
        var scratch = LayerNode(kind: .group)
        scratch.children = [container]
        var diagnostics: [LayoutDiagnostic] = []
        LayoutEngine.layOut(&scratch, previous: nil, measure: .shared, tokens: tokens, diagnostics: &diagnostics)
        let moved = kept(scratch.children[0].frame, turnedBy: 0, inside: new.size,
                         past: overhang(of: frame, turnedBy: 0, on: old.size))
        if moved != frame { frames[node.id] = moved }
        return frames
    }

    private struct Overhang {
        var leading: CGFloat = 0, top: CGFloat = 0, trailing: CGFloat = 0, bottom: CGFloat = 0
    }

    private static func overhang(of frame: CGRect, turnedBy degrees: Double, on size: CGSize) -> Overhang {
        let shape = degrees == 0 ? frame : TurnedRect(rect: frame, degrees: degrees).bounds
        return Overhang(leading: max(0, -shape.minX), top: max(0, -shape.minY), trailing: max(0, shape.maxX - size.width),
                        bottom: max(0, shape.maxY - size.height))
    }

    private static func kept(_ frame: CGRect, turnedBy degrees: Double, inside size: CGSize, past: Overhang) -> CGRect {
        let shape = degrees == 0 ? frame : TurnedRect(rect: frame, degrees: degrees).bounds
        let dx = shape.minX - frame.minX, dy = shape.minY - frame.minY
        let right = size.width + past.trailing, bottom = size.height + past.bottom
        var kept = frame
        if shape.maxX > right + slack { kept.origin.x = (right - shape.width - dx).rounded(.down) }
        if kept.minX + dx < -past.leading - slack { kept.origin.x = (-past.leading - dx).rounded(.up) }
        if shape.maxY > bottom + slack { kept.origin.y = (bottom - shape.height - dy).rounded(.down) }
        if kept.minY + dy < -past.top - slack { kept.origin.y = (-past.top - dy).rounded(.up) }
        return kept
    }

    private static let slack: CGFloat = 0.001

    private static func isLength(_ value: CGFloat) -> Bool { value.isFinite && value > 0 }

    private static func fillsAcross(_ node: LayerNode) -> Bool {
        guard !node.isHidden, case .fill = node.width.mode else { return false }
        return true
    }

    private static func whole(_ value: CGFloat) -> CGFloat { value.rounded(.toNearestOrEven) }
}
