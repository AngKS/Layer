import CoreGraphics
import Foundation

extension DesignStore {
    func root(of screenID: TreeScreen.ID) -> LayerNode? {
        tree.screens.first { $0.id == screenID }?.root
    }

    @discardableResult
    func commitGenerated(_ root: LayerNode, on screenID: TreeScreen.ID, laidOutOver base: LayerNode?) -> Bool {
        guard let current = self.root(of: screenID) else { return false }
        var landing = root
        landing.id = current.id
        let made = landing
        let isLaidOut = base.map { $0 == current } ?? false
        let committed = withLaidOutAhead(isLaidOut ? [screenID: made] : [:]) {
            reconcile(screenID) { $0 = made }
        }
        #if DEBUG
        if committed { GenerationWork.committed(on: screenID) }
        #endif
        return committed
    }

    @discardableResult
    func addLaidOutScreens(_ screens: [TreeScreen]) -> [TreeScreen.ID] {
        var taken = takenByScreens
        var added: [TreeScreen] = []
        for screen in screens where tree.device(of: screen).problems.isEmpty && accepts(newScreen: screen, besides: &taken) {
            added.append(screen)
        }
        guard !added.isEmpty else { return [] }
        let made = added
        withLaidOutAhead(Dictionary(made.map { ($0.id, $0.root) }, uniquingKeysWith: { first, _ in first })) {
            apply { $0.screens += made }
        }
        #if DEBUG
        for screen in made { GenerationWork.committed(on: screen.id) }
        #endif
        return made.map(\.id)
    }

    struct TakenByScreens {
        fileprivate var screens: Set<TreeScreen.ID>
        fileprivate var nodes: Set<UUID> = []
        fileprivate var count: Int
    }

    var takenByScreens: TakenByScreens {
        TakenByScreens(screens: Set(tree.screens.map(\.id)), count: index.count)
    }

    func accepts(newScreen screen: TreeScreen, besides taken: inout TakenByScreens) -> Bool {
        let index = index
        let ids = TreeEdit.ids(in: screen.root)
        let fresh = Set(ids)
        guard !taken.screens.contains(screen.id), fresh.count == ids.count,
              fresh.allSatisfy({ index[$0] == nil }), taken.nodes.isDisjoint(with: fresh),
              TreeEdit.levels(below: screen.root) <= TreeRules.maximumDepth,
              !TreeEdit.holds(screen.root, where: { !$0.kind.belongsOnScreens }),
              taken.count + ids.count <= TreeRules.maximumNodes else { return false }
        taken.screens.insert(screen.id)
        taken.nodes.formUnion(fresh)
        taken.count += ids.count
        return true
    }
}
