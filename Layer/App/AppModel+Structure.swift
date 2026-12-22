import CoreGraphics
import Foundation
import SwiftUI

struct StructureOffer: Identifiable, Equatable {
    let id: UUID
    var structure: StructureInference.Structure
    var screen: TreeScreen.ID
}

struct OfferedPlace: Equatable {
    var frame: CGRect
    var degrees: Double
    var placement: Placement
    var parent: UUID?
}

extension AppModel {
    func dropAsset(_ asset: Asset, at viewPoint: CGPoint) {
        store.asOneStep {
            if landsOnAScreen(asset), !store.canvas.keepsLayout, generation == nil,
               let screen = store.treeScreen(at: viewport.canvasPoint(for: viewPoint)) {
                store.loosen([screen.root.id])
            }
            addAsset(asset, at: viewPoint)
        }
    }

    private func landsOnAScreen(_ asset: Asset) -> Bool {
        switch asset.content {
        case .frame, .template: false
        case .component(let id): AssetLibrary.element(forComponent: id)?.kind.belongsOnScreens == true
        case .symbol, .shape, .block: true
        }
    }

    func escape() {
        guard !isPreviewing else { return }
        if isBoardMenuOpen || isDescribingScreen || isLibraryOpen {
            isBoardMenuOpen = false
            isDescribingScreen = false
            isLibraryOpen = false
        } else if let input = ink?.windowScene?.keyWindow?.focusedTextInput {
            input.resignFirstResponder()
            isEditingText = false
        } else if selection != nil || flowLink != nil {
            flowLink = nil
            selection = nil
        } else if isInspectorOpen {
            withAnimation(.smooth(duration: 0.3)) { isInspectorOpen = false }
        }
    }

    var shownStructureOffer: StructureOffer? { suggestion == nil ? structureOffer : nil }

    func structurePass(over nodes: [UUID]) {
        let receiving = receivingContainers(of: nodes)
        guard !receiving.isEmpty else { return }
        let tokens = store.tree.settings.tokens
        let started = startingPlaces(inside: receiving.map(\.id))
        var offered: StructureInference.Structure?
        var built: [UUID] = []
        keepingTheSuggestion {
            store.asOwnStep {
                for container in receiving {
                    guard let parent = store.node(container.id), let entry = store.index[container.id] else { continue }
                    let fromScreen = entry.toHost.inverted()
                    let decisions = StructureInference.infer(in: parent, new: container.new, grows: structuresThatMayGrow(),
                                                             tokens: tokens, depth: entry.depth,
                                                             started: started.mapValues { $0.applying(fromScreen) })
                    for decision in decisions {
                        switch decision {
                        case .apply(let structure):
                            if let id = store.build(structure), structure.kind != .cardColumn { built.append(id) }
                        case .offer(let structure):
                            if structure.confidence > offered?.confidence ?? -1 { offered = structure }
                        }
                    }
                }
            }
        }
        for id in built { builtStructures[id] = store.node(id) }
        if let offered { offer(offered) }
    }

    func endSketchBatch() {
        let nodes = sketchBatch
        sketchBatch = []
        guard !nodes.isEmpty else { return }
        structurePass(over: nodes)
    }

    func acceptStructureOffer() {
        guard let offer = structureOffer else { return }
        dismissStructureOffer()
        let mayGrow = structuresThatMayGrow()
        guard offer.structure.replacing.allSatisfy(mayGrow.contains) else { return }
        let edit = store.beginEdit(by: .app)
        store.name(edit, offer.structure.kind.stepName)
        let built = store.act(for: edit) { store.build(offer.structure) }
        store.endEdit(edit)
        if let built, offer.structure.kind != .cardColumn { builtStructures[built] = store.node(built) }
    }

    func rememberBuiltStructures(_ ids: [UUID]) {
        for id in ids {
            guard let node = store.node(id), node.kind == .group, node.sketch?.decidedBy == .structure else { continue }
            builtStructures[id] = node
        }
    }

    func declineStructureOffer() {
        guard let offer = structureOffer else { return }
        dismissStructureOffer()
        store.declineStructure(offer.structure.members)
    }

    func dismissStructureOffer() {
        structureOfferExpiry?.cancel()
        structureOfferExpiry = nil
        structureOffer = nil
        structureOfferPlaces = [:]
        structureOfferTimeLeft = StructureConventions.offerLifetime
        structureOfferShownSince = nil
    }

    func startStructureOfferClock() {
        guard structureOffer != nil, suggestion == nil, structureOfferExpiry == nil else { return }
        let left = structureOfferTimeLeft
        structureOfferShownSince = .now
        structureOfferExpiry = Task { [weak self] in
            try? await Task.sleep(for: left)
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.25)) { self?.dismissStructureOffer() }
        }
    }

    func pauseStructureOfferClock() {
        guard let expiry = structureOfferExpiry else { return }
        expiry.cancel()
        structureOfferExpiry = nil
        if let since = structureOfferShownSince {
            structureOfferTimeLeft = max(.zero, structureOfferTimeLeft - (ContinuousClock.now - since))
        }
        structureOfferShownSince = nil
    }

    var structureOfferIsStale: Bool {
        guard let offer = structureOffer else { return false }
        return places(of: offer.structure.members) != structureOfferPlaces
    }

    var structureOfferViewRect: CGRect? {
        guard let offer = shownStructureOffer else { return nil }
        let index = store.index, tree = store.tree
        let boxes = offer.structure.members.compactMap { index.canvasShape(of: $0, in: tree)?.bounds }
        guard let first = boxes.first else { return nil }
        return viewport.viewRect(for: boxes.dropFirst().reduce(first) { $0.union($1) })
    }

    private func receivingContainers(of nodes: [UUID]) -> [(id: UUID, new: Set<UUID>)] {
        let index = store.index, tree = store.tree
        var new: [UUID: Set<UUID>] = [:], order: [UUID] = []
        func receive(_ id: UUID, _ nodes: [UUID]) {
            guard let entry = index[id], case .screen = entry.host, !entry.isLockedWithAncestors, !entry.isHiddenWithAncestors,
                  let container = index.node(id, in: tree), container.isContainer, container.resolvedLayout == .free,
                  entry.path.isEmpty || container.sketch != nil else { return }
            if new[id] == nil { order.append(id) }
            new[id, default: []].formUnion(nodes)
        }
        for id in nodes {
            guard let entry = index[id], let node = index.node(id, in: tree) else { continue }
            if let parent = entry.parent { receive(parent, [id]) }
            if node.kind == .card { receive(id, node.children.map(\.id)) }
        }
        return order.enumerated()
            .sorted { (-(index[$0.element]?.depth ?? 0), $0.offset) < (-(index[$1.element]?.depth ?? 0), $1.offset) }
            .map { ($0.element, new[$0.element] ?? []) }
    }

    private func startingPlaces(inside containers: [UUID]) -> [UUID: CGPoint] {
        let index = store.index, tree = store.tree
        var places: [UUID: CGPoint] = [:]
        func visit(_ node: LayerNode, toScreen: CGAffineTransform) {
            for child in node.children {
                let own = child.transformToParent.concatenating(toScreen)
                places[child.id] = CGPoint.zero.applying(own)
                visit(child, toScreen: own)
            }
        }
        for id in containers {
            guard let entry = index[id], !entry.path.isEmpty, let node = index.node(id, in: tree) else { continue }
            visit(node, toScreen: entry.toHost)
        }
        return places
    }

    private func structuresThatMayGrow() -> Set<UUID> {
        Set(builtStructures.compactMap { id, value in store.node(id) == value ? id : nil })
    }

    private func offer(_ structure: StructureInference.Structure) {
        guard let entry = store.index[structure.parent], case .screen(let screen) = entry.host else { return }
        let places = places(of: structure.members)
        guard places.count == structure.members.count else { return }
        dismissStructureOffer()
        structureOffer = StructureOffer(id: UUID(), structure: structure, screen: screen)
        structureOfferPlaces = places
        startStructureOfferClock()
    }

    private func places(of ids: [UUID]) -> [UUID: OfferedPlace] {
        let index = store.index
        var places: [UUID: OfferedPlace] = [:]
        for id in ids {
            guard let placed = store.placed(id) else { continue }
            places[id] = OfferedPlace(frame: placed.frame, degrees: placed.degrees, placement: placed.placement,
                                      parent: index[id]?.parent)
        }
        return places
    }
}

private extension StructureInference.Structure.Kind {
    var stepName: String {
        switch self {
        case .row: String(localized: "Make Row")
        case .column, .cardColumn: String(localized: "Make Column")
        case .grid: String(localized: "Make Grid")
        }
    }
}

private extension UIView {
    var focusedTextInput: UIView? {
        if isFirstResponder { return self is UITextField || self is UITextView ? self : nil }
        return subviews.lazy.compactMap(\.focusedTextInput).first
    }
}
