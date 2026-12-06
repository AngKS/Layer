import Foundation

@MainActor
final class GenerationWriter {
    struct Prepared: Sendable {
        let generated: LayerNode
        let base: LayerNode
        let merge: TreeReconciler.Merge
        let laidOut: LayerNode
        let unfixed: [UnfixedIssue: [UUID]]
        fileprivate let deviceID: String?
        fileprivate let settings: CanvasSettings
    }

    let screenID: TreeScreen.ID
    private(set) var reconciler: TreeReconciler

    #if DEBUG
    var beforeCommit: (@MainActor () -> Void)?
    #endif

    init(screenID: TreeScreen.ID, reconciler: TreeReconciler = TreeReconciler()) {
        self.screenID = screenID
        self.reconciler = reconciler
    }

    func prepare(_ generated: LayerNode, from store: DesignStore) async -> Prepared? {
        guard let screen = store.tree.screens.first(where: { $0.id == screenID }) else { return nil }
        let base = screen.root, deviceID = screen.deviceID, settings = store.tree.settings
        let reconciler = reconciler
        let prepared = await Task.detached(priority: .userInitiated) {
            let merge = reconciler.merged(generated, over: base)
            let made = TreeRules.laidOutReporting(merge.root, deviceID: deviceID, settings: settings, previous: base)
            let unfixed = UnfixedIssue.found(in: made.root, on: settings.device(named: deviceID),
                                             diagnostics: made.diagnostics, among: merge.generatedIDs)
            return Prepared(generated: generated, base: base, merge: merge, laidOut: made.root, unfixed: unfixed,
                            deviceID: deviceID, settings: settings)
        }.value
        #if DEBUG
        beforeCommit?()
        #endif
        return prepared
    }

    @discardableResult
    func commit(_ prepared: Prepared, to store: DesignStore) -> Bool {
        guard let screen = store.tree.screens.first(where: { $0.id == screenID }) else { return false }
        let isAsLaidOut = screen.root == prepared.base && screen.deviceID == prepared.deviceID
            && store.tree.settings == prepared.settings
        let merge = isAsLaidOut ? prepared.merge : reconciler.merged(prepared.generated, over: screen.root)
        guard store.commitGenerated(isAsLaidOut ? prepared.laidOut : merge.root, on: screenID,
                                    laidOutOver: isAsLaidOut ? prepared.base : nil),
              let committed = store.root(of: screenID) else { return false }
        reconciler.record(merge, committed: committed)
        return true
    }

    func write(_ generated: LayerNode, to store: DesignStore, in edit: DesignStore.Edit?) async -> Bool {
        guard let prepared = await prepare(generated, from: store) else { return false }
        return store.act(for: edit) { commit(prepared, to: store) }
    }
}
