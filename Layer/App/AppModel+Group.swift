import Foundation

extension AppModel {
    func groupSelection(as shape: GroupShape) {
        guard let selection, let container = store.group(selection, as: shape) else { return }
        self.selection = .element(container)
    }

    func canGroupSelection(as shape: GroupShape) -> Bool {
        selection.map { store.canGroup($0, as: shape) } ?? false
    }

    var groupShapesOffered: [GroupShape] {
        guard let selection else { return [] }
        return GroupShape.allCases.filter { store.canGroup(selection, as: $0) }
    }

    func lineUpSelection(_ alignment: ElementLayout.Alignment) {
        guard let selection else { return }
        store.asOneStep { store.lineUp(selection, alignment) }
    }

    func canLineUpSelection(_ alignment: ElementLayout.Alignment) -> Bool {
        guard let selection else { return false }
        if case .nothing = store.aligning(selection, alignment) { return false }
        return true
    }

    func lineUpSelection(_ distribution: ElementLayout.Distribution) {
        guard let selection, canLineUpSelection(distribution) else { return }
        store.asOneStep { store.distributeInFreeParents(selection, distribution) }
    }

    func canLineUpSelection(_ distribution: ElementLayout.Distribution) -> Bool {
        guard let selection, canDistributeSelection else { return false }
        return store.laidOutParent(of: selection) == nil && store.holdsSomethingInAFreeParent(selection)
    }

    var isSelectionLaidOut: Bool {
        selection.flatMap(store.laidOutParent(of:)) != nil
    }
}
