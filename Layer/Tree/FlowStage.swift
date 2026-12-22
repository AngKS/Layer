import CoreGraphics
import Foundation

enum FlowStage {
    struct Pose: Equatable, Sendable {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var opacity: Double = 1

        static let rest = Pose()
    }

    struct Path: Equatable, Sendable {
        var from = Pose.rest
        var to = Pose.rest

        func pose(arrived: Bool) -> Pose { arrived ? to : from }
    }

    struct Page: Equatable, Sendable, Identifiable {
        var id: Int
        var screenID: UUID
        var path = Path()
    }

    struct Plane: Equatable, Sendable, Identifiable {
        var id: Int
        var presentation: PreviewPlay.Presentation
        var path = Path()
        var dims = Path()
        var pages: [Page]
    }

    static func planes(of session: PreviewPlay.Session, settled: Bool = false) -> [Plane] {
        guard !settled, let step = session.step, movesOnScreen(step) else { return session.layers.map(resting) }
        switch step.move {
        case .push:
            return changingTop(of: session.layers, from: step.from, moving: forward(step.transition.animation, slidesTogether: true), leavesOnTop: false)
        case .pop:
            return changingTop(of: session.layers, from: step.from, moving: backward(step), leavesOnTop: true)
        case .present:
            var planes = session.layers.map(resting)
            planes[planes.count - 1].path = Path(from: forward(step.transition.animation, slidesTogether: false).enters)
            planes[planes.count - 1].dims = Path(from: Pose(opacity: 0))
            return planes
        case .dismiss:
            var planes = step.from.map(resting)
            planes[planes.count - 1].path = Path(to: leavingModal(step))
            planes[planes.count - 1].dims = Path(to: Pose(opacity: 0))
            return planes
        case .replace:
            let motion = forward(step.transition.animation, slidesTogether: true)
            return step.from.map { layer in
                var plane = resting(layer)
                plane.path = Path(to: motion.leaves)
                return plane
            } + session.layers.map { layer in
                var plane = resting(layer)
                plane.path = Path(from: motion.enters)
                return plane
            }
        }
    }

    static func movesOnScreen(_ step: PreviewPlay.Step) -> Bool {
        if step.undoesArrival { return step.arrival.animation != .instant }
        return step.transition.animation != .instant && !(step.move == .replace && step.transition.animation == .system)
    }

    private struct Motion {
        var enters: Pose
        var leaves: Pose
    }

    private static func resting(_ layer: PreviewPlay.Layer) -> Plane {
        Plane(id: layer.id, presentation: layer.presentation,
              pages: layer.entries.suffix(1).map { Page(id: $0.id, screenID: $0.screenID) })
    }

    private static func changingTop(of layers: [PreviewPlay.Layer], from old: [PreviewPlay.Layer], moving motion: Motion,
                                    leavesOnTop: Bool) -> [Plane] {
        var planes = layers.map(resting)
        guard let leaving = old.last?.entries.last, var arriving = planes.last?.pages.first else { return planes }
        arriving.path = Path(from: motion.enters)
        let left = Page(id: leaving.id, screenID: leaving.screenID, path: Path(to: motion.leaves))
        planes[planes.count - 1].pages = leavesOnTop ? [arriving, left] : [left, arriving]
        return planes
    }

    private static func forward(_ animation: FlowTransition.Animation, slidesTogether: Bool) -> Motion {
        switch animation {
        case .system: Motion(enters: slidesTogether ? Pose(x: 1) : Pose(y: 1), leaves: slidesTogether ? Pose(x: -0.3) : .rest)
        case .slideLeft: Motion(enters: Pose(x: 1), leaves: Pose(x: -1))
        case .slideRight: Motion(enters: Pose(x: -1), leaves: Pose(x: 1))
        case .slideUp: Motion(enters: Pose(y: 1), leaves: .rest)
        case .dissolve: Motion(enters: Pose(opacity: 0), leaves: .rest)
        case .instant: Motion(enters: .rest, leaves: .rest)
        }
    }

    private static func backward(_ step: PreviewPlay.Step) -> Motion {
        if step.undoesArrival {
            let motion = forward(step.arrival.animation, slidesTogether: true)
            return Motion(enters: motion.leaves, leaves: motion.enters)
        }
        switch step.transition.animation {
        case .slideUp: return Motion(enters: .rest, leaves: Pose(y: -1))
        case .dissolve: return Motion(enters: .rest, leaves: Pose(opacity: 0))
        default: return forward(step.transition.animation, slidesTogether: true)
        }
    }

    private static func leavingModal(_ step: PreviewPlay.Step) -> Pose {
        if step.undoesArrival { return forward(step.arrival.animation, slidesTogether: false).enters }
        return switch step.transition.animation {
        case .slideLeft: Pose(x: -1)
        case .slideRight: Pose(x: 1)
        case .slideUp: Pose(y: -1)
        case .dissolve: Pose(opacity: 0)
        case .system, .instant: Pose(y: 1)
        }
    }

    static func fit(_ size: CGSize, in room: CGSize) -> CGFloat {
        guard size.width > 0, size.height > 0, room.width > 0, room.height > 0 else { return 1 }
        return min(room.width / size.width, room.height / size.height, 1)
    }

    static func sheetInset(on device: DeviceFrame) -> CGFloat {
        max(device.safeTop, 20)
    }
}
