@_weakLinked import AppIntents
import CoreGraphics

extension AppModel {
    func onscreenEntities(_ context: AppEntityUIElementsContext) -> [AppEntityUIElement] {
        let visibleRects = context.requests.compactMap { request -> CGRect? in
            if case .visible(let rect) = request { return rect }
            return nil
        }
        return onscreenEntities(wantsSelected: context.requests.contains(.selected), visible: visibleRects)
    }

    func onscreenEntities(wantsSelected: Bool, visible visibleRects: [CGRect]) -> [AppEntityUIElement] {
        guard let snapshot = DesignActions.snapshot(of: self) else { return [] }
        let tree = snapshot.content, index = store.index

        func isWanted(_ viewFrame: CGRect, selected: Bool) -> Bool {
            (wantsSelected && selected) || visibleRects.contains { $0.intersects(viewFrame) }
        }

        func element(_ leaf: LayerNode, on host: TreeIndex.Host, called hostName: String) -> AppEntityUIElement? {
            guard let entry = index[leaf.id], !entry.isHiddenWithAncestors,
                  let shape = index.canvasShape(of: leaf.id, in: tree) else { return nil }
            let frame = viewport.viewRect(for: shape.bounds)
            let selected = store.ref(of: leaf.id).map { selection == .element($0) } ?? false
            guard isWanted(frame, selected: selected) else { return nil }
            let entity = ElementEntity(design: snapshot.id, host: host, hostName: hostName, node: leaf,
                                       isLocked: entry.isLockedWithAncestors, isHidden: false)
            return AppEntityUIElement(entity, bounds: frame, state: .init(isSelected: selected))
        }

        var found: [AppEntityUIElement] = []
        for screen in tree.screens {
            let screenFrame = viewport.viewRect(for: screen.canvasFrame(on: tree.device(of: screen)))
            let children = screen.root.leaves.compactMap { element($0, on: .screen(screen.id), called: screen.name) }
            let selected = selection == .screen(screen.id)
            guard isWanted(screenFrame, selected: selected) || !children.isEmpty else { continue }
            let entity = ScreenEntity(design: snapshot.id, designName: snapshot.name, screen: screen, settings: tree.settings)
            found.append(AppEntityUIElement(entity, bounds: screenFrame, state: .init(isSelected: selected), subelements: children))
        }
        found += tree.canvasLeaves.compactMap { element($0, on: .canvas, called: "Canvas") }
        return found
    }

    var designEntityIdentifier: EntityIdentifier? {
        designID.map { EntityIdentifier(for: DesignEntity.self, identifier: $0) }
    }
}
