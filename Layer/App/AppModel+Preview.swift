import Foundation
import SwiftUI

extension AppModel {
    func openBoardMenu() {
        guard isCompactSizeClass, isInspectorOpen || isLayersOpen else {
            isBoardMenuOpen = true
            return
        }
        isInspectorOpen = false
        isLayersOpen = false
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            self?.isBoardMenuOpen = true
        }
    }

    func setCanvasMode(_ mode: CanvasMode) {
        canvasMode = mode
        if mode == .flow {
            tool = .select
            if let selected = selectedNode, selected.node.interaction != nil, case .screen(let screenID) = selected.ref.host {
                flowLink = FlowLink(nodeID: selected.node.id, sourceScreenID: screenID)
                isInspectorOpen = true
            }
        }
    }

    func startPreview() {
        let fromNode: UUID? = {
            guard let placed = selectedNode, case .screen(let id) = placed.ref.host else { return nil }
            return id
        }()
        guard let screenID = PreviewPlay.startScreen(in: store.tree, selectedScreenID: selectedScreenID ?? fromNode) else { return }
        previewSession = PreviewPlay.start(on: screenID)
        previewPressed = nil
        previewHotspots = false
        isPreviewing = true
    }

    func stopPreview() {
        isPreviewing = false
        previewSession = nil
        previewPressed = nil
        previewHotspots = false
    }

    func previewTapped(_ target: PreviewPlay.Target) {
        guard isPreviewing, var session = previewSession else { return }
        previewHotspots = false
        previewPressed = target.node.id
        if PreviewPlay.isStateful(target.node) {
            session = PreviewPlay.toggling(target, in: session, documentOn: target.node.content.isOn)
        }
        if let interaction = target.node.interaction {
            session = PreviewPlay.applying(interaction, to: session, screens: store.tree.screens)
        }
        previewSession = session
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(160))
            if self?.previewPressed == target.node.id { self?.previewPressed = nil }
        }
    }

    func previewTappedEmpty() {
        guard isPreviewing else { return }
        previewHotspots = true
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            self?.previewHotspots = false
        }
    }

    func previewDismissed() {
        guard isPreviewing, var session = previewSession else { return }
        session = PreviewPlay.applying(.dismiss(transition: session.transition), to: session, screens: store.tree.screens)
        previewSession = session
    }

    func selectFlowLink(_ link: FlowLink) {
        flowLink = link
        if let ref = store.ref(of: link.nodeID) {
            selection = .element(ref)
        }
        withAnimation(.smooth(duration: 0.3)) { isInspectorOpen = true }
    }

    func setStartScreen(_ id: UUID) {
        store.asOneStep { store.setStartScreen(id) }
    }

    func wireFlow(from nodeID: UUID, on sourceScreenID: UUID, to destinationID: UUID) {
        guard store.treeScreen(destinationID) != nil, store.node(nodeID) != nil else { return }
        let kept = store.node(nodeID)?.interaction?.transition ?? .default
        let next: LayerInteraction = {
            if let existing = store.node(nodeID)?.interaction, !existing.isDismiss {
                return existing.retargeted(to: destinationID).with(transition: kept)
            }
            return .push(screenID: destinationID, transition: kept)
        }()
        store.asOneStep { store.wire(nodeID, to: next) }
        selectFlowLink(FlowLink(nodeID: nodeID, sourceScreenID: sourceScreenID))
    }

    func updateFlowInteraction(_ interaction: LayerInteraction?) {
        guard let link = flowLink else { return }
        store.asOneStep { store.wire(link.nodeID, to: interaction) }
        if interaction == nil { flowLink = nil }
    }
}
