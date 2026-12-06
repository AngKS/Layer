import CoreGraphics
import Foundation

extension DesignStore {
    struct OwnAngle: Equatable, Sendable {
        var rotation: Double?
        var parentDegrees: Double
    }

    func ownAngle(of id: UUID) -> OwnAngle? {
        let memo = index
        guard let entry = memo[id], !entry.path.isEmpty, let posed = memo.posed(id, in: tree) else { return nil }
        return OwnAngle(rotation: posed.node.rotation, parentDegrees: posed.parentSpace.degrees)
    }

    func setCanvasAngles(_ angles: [UUID: Double], puttingBack starts: [UUID: OwnAngle] = [:]) {
        let memo = index, tree = tree
        var writes: [(host: TreeIndex.Host, path: [Int], rotation: Double?)] = []
        for (id, degrees) in angles where degrees.isFinite {
            guard let entry = memo[id], !entry.path.isEmpty, let posed = memo.posed(id, in: tree) else { continue }
            if let start = starts[id], start.parentDegrees == posed.parentSpace.degrees {
                if posed.node.rotation != start.rotation { writes.append((entry.host, entry.path, start.rotation)) }
                continue
            }
            let angle = Rotation.kept(degrees - posed.parentSpace.degrees)
            if Rotation.kept(posed.node.rotation ?? 0) != angle { writes.append((entry.host, entry.path, angle)) }
        }
        guard !writes.isEmpty else { return }
        changeTree(writing: writes.count) { tree in
            for write in writes {
                tree.changeNode(on: write.host, at: write.path) { $0.rotation = write.rotation }
            }
        }
    }

    func setCanvasPoses(_ poses: [UUID: TurnSession.Pose], puttingBack starts: [UUID: TurnSession.Start] = [:]) {
        let memo = index, tree = tree
        var writes: [(host: TreeIndex.Host, path: [Int], frame: CGRect?, rotation: Double??)] = []
        for (id, pose) in poses {
            guard let entry = memo[id], !entry.path.isEmpty, let posed = memo.posed(id, in: tree) else { continue }
            let node = posed.node
            if let start = starts[id], start.parentSpace == posed.parentSpace {
                let frame = start.frame == node.frame ? nil : start.frame
                let rotation: Double?? = start.rotation == node.rotation ? nil : .some(start.rotation)
                if frame != nil || rotation != nil { writes.append((entry.host, entry.path, frame, rotation)) }
                continue
            }
            guard pose.centre.x.isFinite, pose.centre.y.isFinite, pose.degrees.isFinite,
                  let placement = memo.placement(of: id, in: tree) else { continue }
            let angle = Rotation.kept(pose.degrees - posed.parentSpace.degrees)
            let rotation: Double?? = Rotation.kept(node.rotation ?? 0) == angle ? nil : .some(angle)
            var frame: CGRect?
            let isLaidOut = posed.parent.map { $0.resolvedLayout != .free } ?? false
            let onCanvas = placement.canvasRect(for: posed.frame)
            let current = CGPoint(x: onCanvas.midX, y: onCanvas.midY)
            if !isLaidOut, pose.centre != current {
                let centre = placement.localPoint(for: pose.centre), size = posed.frame.size
                var local = posed.parentSpace.local(of: CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2,
                                                               width: size.width, height: size.height))
                if posed.parentSpace.isUpright, node.kind != .drawing {
                    local.origin = CGPoint(x: local.minX.rounded(), y: local.minY.rounded())
                }
                if local != node.frame { frame = local }
            }
            if frame != nil || rotation != nil { writes.append((entry.host, entry.path, frame, rotation)) }
        }
        guard !writes.isEmpty else { return }
        changeTree(writing: writes.count) { tree in
            for write in writes {
                tree.changeNode(on: write.host, at: write.path) { node in
                    if let frame = write.frame { node.frame = frame }
                    if let rotation = write.rotation { node.rotation = rotation }
                }
            }
        }
    }

    func putBack(_ tree: TreeContent) {
        apply { $0 = tree }
    }

    func resizeLaidOut(_ id: UUID, to size: CGSize, from start: LayerNode) {
        guard let entry = index[id], !entry.path.isEmpty, let node = index.node(id, in: tree),
              size.width.isFinite, size.height.isFinite, size.width >= 0, size.height >= 0 else { return }
        let begun = start.frame.size
        var resized = node
        if abs(size.width - begun.width) > 0.5 {
            resized.width.mode = .fixed
            resized.frame.size.width = size.width
        } else {
            resized.width = start.width
            resized.frame.size.width = begun.width
        }
        if abs(size.height - begun.height) > 0.5 {
            resized.height.mode = .fixed
            resized.frame.size.height = size.height
        } else {
            resized.height = start.height
            resized.frame.size.height = begun.height
        }
        guard resized != node else { return }
        let (width, height, frame) = (resized.width, resized.height, resized.frame)
        changeTree(writing: 1) { tree in
            tree.changeNode(on: entry.host, at: entry.path) { node in
                (node.width, node.height, node.frame.size) = (width, height, frame.size)
            }
        }
    }

    func resize(_ id: UUID, to ownFrame: CGRect) {
        let memo = index
        guard let entry = memo[id], !entry.path.isEmpty, let posed = memo.posed(id, in: tree),
              [ownFrame.minX, ownFrame.minY, ownFrame.width, ownFrame.height].allSatisfy(\.isFinite),
              ownFrame.width >= 0, ownFrame.height >= 0 else { return }
        let frame = posed.parentSpace.local(of: ownFrame)
        guard frame != posed.node.frame else { return }
        changeTree(writing: 1) { tree in
            tree.changeNode(on: entry.host, at: entry.path) { $0.frame = frame }
        }
    }
}
