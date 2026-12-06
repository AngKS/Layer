import CoreGraphics
import Foundation

extension DesignStore {
    @discardableResult func tidy(_ screenID: TreeScreen.ID) -> [UUID] {
        let tokens = tree.settings.tokens
        var built: [UUID] = []
        asOwnStep { keepingPlacementIntents {
            for id in tidiedContainers(on: screenID) {
                guard let parent = node(id), let depth = index[id]?.depth else { continue }
                let made = Set(parent.children.filter { $0.sketch?.decidedBy == .structure }.map(\.id))
                let decisions = StructureInference.infer(in: parent, new: [], grows: made, tokens: tokens, mode: .tidy,
                                                         depth: depth)
                let sure = decisions.compactMap { decision in
                    if case .apply(let structure) = decision { structure } else { nil }
                }
                built += build(sure, carryingRiders: true)
            }
        }
        }
        return built
    }

    private func tidiedContainers(on screenID: TreeScreen.ID) -> [UUID] {
        let index = index
        guard let root = tree.screens.first(where: { $0.id == screenID })?.root else { return [] }
        var found: [(id: UUID, depth: Int)] = []
        func look(at node: LayerNode) {
            if let entry = index[node.id], !entry.isLockedWithAncestors, !entry.isHiddenWithAncestors,
               node.resolvedLayout == .free, entry.path.isEmpty || (node.kind == .card && node.sketch != nil) {
                found.append((node.id, entry.depth))
            }
            node.children.forEach(look)
        }
        look(at: root)
        return found.enumerated().sorted { (-$0.element.depth, $0.offset) < (-$1.element.depth, $1.offset) }.map(\.element.id)
    }
}
