import Foundation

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

    func startPreview() {
        let fromNode: UUID? = {
            guard let placed = selectedNode, case .screen(let id) = placed.ref.host else { return nil }
            return id
        }()
        guard let screenID = selectedScreenID ?? fromNode ?? store.tree.screens.first?.id else { return }
        previewSession = PreviewPlay.start(on: screenID)
        isPreviewing = true
    }

    func stopPreview() {
        isPreviewing = false
        previewSession = nil
    }

    func previewTapped(_ node: LayerNode) {
        guard isPreviewing, var session = previewSession else { return }
        let interaction = node.interaction ?? PreviewPlay.interaction(at: node, in: node)
        guard let interaction else { return }
        session = PreviewPlay.applying(interaction, to: session, screens: store.tree.screens)
        previewSession = session
    }
}
