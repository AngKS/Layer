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
            if let selected = selectedNode, case .screen(let screenID) = selected.ref.host {
                let source = store.linkSource(of: selected.node)
                if source.interaction != nil {
                    flowLink = FlowLink(nodeID: source.nodeID, instanceID: source.instanceID, outerID: source.instanceID, sourceScreenID: screenID)
                    isInspectorOpen = true
                }
            }
        }
    }

    func startPreview() {
        let fromNode: UUID? = {
            guard let placed = selectedNode, case .screen(let id) = placed.ref.host else { return nil }
            return id
        }()
        guard let screenID = PreviewPlay.startScreen(in: store.tree, selectedScreenID: selectedScreenID ?? fromNode) else { return }
        if isCompactSizeClass {
            isInspectorOpen = false
            isLayersOpen = false
        }
        previewSession = PreviewPlay.start(on: screenID)
    }

    func stopPreview() {
        previewSession = nil
    }

    func flowTapped(at viewPoint: CGPoint) {
        let tree = store.tree
        let links = FlowGeometry.links(in: tree)
        if let link = links.last(where: { isOnWire($0, at: viewPoint) }) {
            selectFlowLink(link)
            return
        }
        let point = viewport.canvasPoint(for: viewPoint)
        flowLink = nil
        guard let screen = store.treeScreen(at: point) else {
            selection = nil
            return
        }
        let local = CGPoint(x: (point.x - screen.origin.x) / screen.scale, y: (point.y - screen.origin.y) / screen.scale)
        let items = FlowItem.all(in: screen.root, components: tree.components).filter { $0.node.id != screen.root.id && $0.contains(local) }
        if let linked = items.last(where: { $0.node.interaction != nil }),
           let link = links.first(where: { $0.id == linked.id && $0.sourceScreenID == screen.id }) {
            selectFlowLink(link)
        } else if let item = items.last, let ref = store.ref(of: item.outerID ?? item.node.id) {
            selection = .element(ref)
            if !isCompactSizeClass { withAnimation(.smooth(duration: 0.3)) { isInspectorOpen = true } }
        } else {
            selection = .screen(screen.id)
            withAnimation(.smooth(duration: 0.3)) { isInspectorOpen = true }
        }
    }

    private func isOnWire(_ link: FlowGeometry.Link, at viewPoint: CGPoint) -> Bool {
        guard let target = link.target else { return false }
        let connector = FlowGeometry.connector(from: viewport.viewRect(for: link.source), to: viewport.viewRect(for: target))
        return FlowGeometry.distance(from: viewPoint, to: connector) <= 12
    }

    func selectFlowLink(_ link: FlowGeometry.Link) {
        selectFlowLink(FlowLink(nodeID: link.nodeID, instanceID: link.instanceID, outerID: link.outerID, sourceScreenID: link.sourceScreenID))
    }

    func flowNode(_ link: FlowLink) -> LayerNode? {
        store.flowNode(link.nodeID, inInstance: link.instanceID)
    }

    var flowNodeWithoutLink: LayerNode? {
        guard flowLink.flatMap(flowNode)?.interaction == nil, let placed = selectedNode, case .screen = placed.ref.host,
              placed.node.interaction == nil else { return nil }
        return placed.node
    }

    func selectFlowLink(_ link: FlowLink) {
        flowLink = link
        if let ref = store.ref(of: link.outerID ?? link.nodeID) {
            selection = .element(ref)
        }
        withAnimation(.smooth(duration: 0.3)) { isInspectorOpen = true }
    }

    func setStartScreen(_ id: UUID) {
        store.asOneStep { store.setStartScreen(id) }
    }

    func wireFlow(from source: FlowDraft, to destinationID: UUID) {
        guard source.sourceScreenID != destinationID, store.treeScreen(destinationID) != nil,
              let node = store.flowNode(source.nodeID, inInstance: source.instanceID) else { return }
        let next: LayerInteraction = node.interaction.map { $0.retargeted(to: destinationID) } ?? .push(screenID: destinationID)
        store.asOneStep { store.wire(source.nodeID, inInstance: source.instanceID, to: next) }
        selectFlowLink(FlowLink(nodeID: source.nodeID, instanceID: source.instanceID, outerID: source.outerID, sourceScreenID: source.sourceScreenID))
    }

    func updateFlowInteraction(_ interaction: LayerInteraction?) {
        guard let link = flowLink else { return }
        store.asOneStep { store.wire(link.nodeID, inInstance: link.instanceID, to: interaction) }
        if interaction == nil { flowLink = nil }
    }

    func slideFlowDuration(to duration: Double) {
        guard let link = flowLink, let interaction = flowNode(link)?.interaction else { return }
        var transition = interaction.transition
        transition.duration = FlowTransition.clamped(duration)
        let edit = flowDurationEdit ?? store.beginEditOfItsOwn(by: .app)
        flowDurationEdit = edit
        store.act(for: edit) { store.wire(link.nodeID, inInstance: link.instanceID, to: interaction.with(transition: transition)) }
        flowDurationPause?.cancel()
        flowDurationPause = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { self?.finishSlidingFlowDuration() }
        }
    }

    func finishSlidingFlowDuration() {
        flowDurationPause?.cancel()
        flowDurationPause = nil
        guard let edit = flowDurationEdit else { return }
        flowDurationEdit = nil
        store.endEdit(edit)
    }
}
