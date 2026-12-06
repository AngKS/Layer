import CoreGraphics
import Foundation

extension LayerNode.SketchIntent {
    init(sketched bounds: CGRect, on screen: CGSize?, margin: CGFloat, confidence: Double, decidedBy: LayerNode.DecidedBy) {
        if let screen, screen.width > 0, screen.height > 0 {
            self.init(
                originalBounds: bounds,
                normalizedBounds: CGRect(
                    x: bounds.minX / screen.width, y: bounds.minY / screen.height,
                    width: bounds.width / screen.width, height: bounds.height / screen.height),
                confidence: confidence, decidedBy: decidedBy,
                placement: .of(bounds, screenWidth: screen.width, margin: margin))
        } else {
            self.init(
                originalBounds: bounds, normalizedBounds: .zero,
                confidence: confidence, decidedBy: decidedBy, placement: .fixed)
        }
    }
}

extension LayerNode {
    var isArrangeable: Bool {
        if isLocked || isHidden || pin != nil || kind == .drawing { return false }
        if let rotation, rotation.isFinite, rotation != 0 { return false }
        if sketch?.structureDeclined == true { return false }
        if isContainer, sketch == nil { return false }
        return true
    }
}

extension TreeContent {
    mutating func followPlacements(since before: TreeContent, written: TreeContent) {
        let earlier = Dictionary(before.screens.map { ($0.id, $0.root) }, uniquingKeysWith: { first, _ in first })
        let wrote = Dictionary(written.screens.map { ($0.id, $0.root) }, uniquingKeysWith: { first, _ in first })
        var follower = PlacementFollower(before: before)
        for index in screens.indices {
            let screen = screens[index]
            if let was = earlier[screen.id], screen.root.isUnchanged(from: was) { continue }
            follower.device = device(of: screen)
            follower.host = .screen(screen.id)
            let now = PlacementFollower.Pose(node: screen.root, toHost: .identity)
            let was = earlier[screen.id].map { PlacementFollower.Pose(node: $0, toHost: .identity) }
            let put = wrote[screen.id].map { PlacementFollower.Pose(node: $0, toHost: .identity) }
            if let root = follower.followed(now, was: was, written: put) {
                screens[index].root = root
            }
        }
    }
}

private struct PlacementFollower {
    private struct Was {
        var host: TreeIndex.Host
        var frame: CGRect
        var kind: ElementKind
        var sketch: LayerNode.SketchIntent?
    }

    let before: TreeContent
    var host = TreeIndex.Host.canvas
    var device = DeviceFrame.iPhone
    private var everywhere: [UUID: Was]?

    init(before: TreeContent) {
        self.before = before
    }

    struct Pose {
        var node: LayerNode
        var toHost: CGAffineTransform

        var own: CGAffineTransform { node.transformToParent.concatenating(toHost) }

        func holding(_ child: LayerNode) -> Pose { Pose(node: child, toHost: own) }

        func child(_ id: UUID, at index: Int) -> Pose? {
            let children = node.children
            if children.indices.contains(index), children[index].id == id { return holding(children[index]) }
            return children.first { $0.id == id }.map(holding)
        }
    }

    mutating func followed(_ now: Pose, was: Pose?, written: Pose?) -> LayerNode? {
        let node = now.node
        let isFree = node.resolvedLayout == .free
        var held: [UUID: Int]?
        var rewritten: LayerNode?
        for index in node.children.indices {
            if node.children[index].sketch == nil, node.children[index].children.isEmpty { continue }
            var child = node.children[index]
            var then: Pose?
            if let was {
                let children = was.node.children
                if children.indices.contains(index), children[index].id == child.id {
                    then = was.holding(children[index])
                } else {
                    if held == nil {
                        held = Dictionary(children.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
                    }
                    then = held?[child.id].map { was.holding(children[$0]) }
                }
            }
            if let then, then.node == child { continue }
            let put = written?.child(child.id, at: index)
            var changed = false
            if isFree, let sketch = child.sketch {
                let placed = Self.upright(child, in: now.own)
                let prior = then.map { Was(host: host, frame: Self.upright($0.node, in: $0.toHost), kind: $0.node.kind,
                                           sketch: $0.node.sketch)
                }
                    ?? elsewhere(child.id)
                let moved = put.map { Self.upright($0.node, in: $0.toHost) } ?? placed
                let placement = LayerNode.PlacementIntent.of(placed, screenWidth: device.size.width, margin: device.margin)
                if let prior, prior.kind == child.kind, prior.sketch == sketch, placement != sketch.placement,
                   prior.host != host || !Self.isClose(prior.frame, moved) {
                    child.sketch?.placement = placement
                    changed = true
                }
            }
            if let deeper = followed(now.holding(child), was: then, written: put) {
                child = deeper
                changed = true
            }
            if changed {
                if rewritten == nil { rewritten = node }
                rewritten?.children[index] = child
            }
        }
        return rewritten
    }

    private mutating func elsewhere(_ id: UUID) -> Was? {
        if everywhere == nil {
            var found: [UUID: Was] = [:]
            func visit(_ node: LayerNode, on host: TreeIndex.Host, in toHost: CGAffineTransform) {
                let own = node.transformToParent.concatenating(toHost)
                for child in node.children where found[child.id] == nil {
                    found[child.id] = Was(host: host, frame: Self.upright(child, in: own), kind: child.kind, sketch: child.sketch)
                    visit(child, on: host, in: own)
                }
            }
            for screen in before.screens { visit(screen.root, on: .screen(screen.id), in: .identity) }
            for node in before.canvas {
                found[node.id] = found[node.id] ?? Was(host: .canvas, frame: node.frame, kind: node.kind, sketch: node.sketch)
                visit(node, on: .canvas, in: .identity)
            }
            everywhere = found
        }
        return everywhere?[id]
    }

    private static func upright(_ node: LayerNode, in parentToHost: CGAffineTransform) -> CGRect {
        let centre = CGPoint(x: node.frame.width / 2, y: node.frame.height / 2)
            .applying(node.transformToParent.concatenating(parentToHost))
        return CGRect(x: centre.x - node.frame.width / 2, y: centre.y - node.frame.height / 2,
                      width: node.frame.width, height: node.frame.height)
    }

    private static func isClose(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 0.5 && abs(a.minY - b.minY) <= 0.5 && abs(a.maxX - b.maxX) <= 0.5 && abs(a.maxY - b.maxY) <= 0.5
    }
}
