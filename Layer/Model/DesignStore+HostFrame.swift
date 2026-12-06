import CoreGraphics
import Foundation

enum MoveOutcome: Equatable {
    case placed
    case reordered
    case takenOut
    case resized
    case unchanged
    case refused
}

extension DesignStore {
    @discardableResult
    func move(_ id: UUID, toHostFrame frame: CGRect, size sizeOnly: Bool = false) -> MoveOutcome {
        let memo = index, tree = tree
        guard let entry = memo[id], !entry.path.isEmpty, let posed = memo.posed(id, in: tree),
              let placement = memo.placement(of: id, in: tree),
              [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite), frame.width >= 0, frame.height >= 0
        else { return .unchanged }
        let version = contentVersion
        func ifChanged(_ outcome: MoveOutcome) -> MoveOutcome { contentVersion != version ? outcome : .unchanged }

        guard let holder = posed.parent, holder.resolvedLayout != .free else {
            place(id, at: frame)
            return ifChanged(.placed)
        }
        let start = posed.node
        if sizeOnly {
            resizeLaidOut(id, to: frame.size, from: start)
            return ifChanged(.resized)
        }

        let centre = placement.canvasPoint(for: CGPoint(x: frame.midX, y: frame.midY))
        let target = TreeDrop.target(for: id, at: centre, centre: centre, in: tree, index: memo)
        if case .insert(let into, let slot, _) = target, host(of: into) == entry.host {
            let isResized = abs(frame.width - start.frame.width) > 0.5 || abs(frame.height - start.frame.height) > 0.5
            var outcome = MoveOutcome.unchanged
            asOneStep {
                let isWhereItIs = parent(of: id) == into && entry.siblingIndex == slot
                if !isWhereItIs {
                    guard move(id, to: into, at: slot) else {
                        outcome = .refused
                        return
                    }
                    outcome = .reordered
                }
                guard isResized else { return }
                let before = contentVersion
                resizeLaidOut(id, to: frame.size, from: start)
                if outcome == .unchanged, contentVersion != before { outcome = .resized }
            }
            return outcome
        }

        if case .screen(let screenID) = entry.host,
           (tree.screens.first(where: { $0.id == screenID })?.root.resolvedLayout ?? .free) != .free {
            return .refused
        }
        guard let placing = placing(id, at: frame) else { return .unchanged }
        changeTree(writing: 1) { Self.write([placing], to: &$0) }
        return placing.takenOutTo != nil ? .takenOut : .resized
    }
}
