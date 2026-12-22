import Foundation

struct FlowShareState: Equatable {
    var isSheetOpen = false
    var isPublishing = false
    var published: FlowPublishedPrototype?
    var problem: String?
    var canRevoke = false
}

extension AppModel {
    func testFlowOnDevice() {
        flowShare = FlowShareState(isSheetOpen: true)
        guard FlowUploadToken.isConfigured, !store.tree.screens.isEmpty else { return }
        flowShare.isPublishing = true
        Task { await publishFlow() }
    }

    func publishFlow() async {
        flowShare.isPublishing = true
        flowShare.problem = nil
        defer { flowShare.isPublishing = false }
        do {
            var pictures: [UUID: Data] = [:]
            for id in store.tree.imageIDs {
                if let data = images.data(for: id) { pictures[id] = data }
            }
            for component in store.tree.components {
                collectImages(in: component.root, into: &pictures)
            }
            let bundle = try FlowPrototypeBundle.pack(from: store.tree, pictures: pictures)
            let published = try await FlowUploadToken.client().publish(bundle)
            FlowDeleteTokenStore.save(published.deleteToken, for: published.id)
            flowShare.published = published
            flowShare.canRevoke = true
        } catch let error as FlowShareError {
            flowShare.problem = error.notice
        } catch {
            flowShare.problem = FlowShareError.transport.notice
        }
    }

    func revokeFlow() async {
        guard let published = flowShare.published,
              let token = FlowDeleteTokenStore.token(for: published.id) else { return }
        do {
            try await FlowUploadToken.client().revoke(id: published.id, deleteToken: token)
            FlowDeleteTokenStore.remove(published.id)
            flowShare.published = nil
            flowShare.canRevoke = false
            flowShare.problem = nil
        } catch let error as FlowShareError {
            flowShare.problem = error.notice
        } catch {
            flowShare.problem = FlowShareError.transport.notice
        }
    }

    private func collectImages(in node: LayerNode, into pictures: inout [UUID: Data]) {
        if let id = node.content.imageID, pictures[id] == nil, let data = images.data(for: id) {
            pictures[id] = data
        }
        if let overrides = node.instance?.overrides {
            for override in overrides {
                if let id = override.imageID, pictures[id] == nil, let data = images.data(for: id) {
                    pictures[id] = data
                }
            }
        }
        for child in node.children { collectImages(in: child, into: &pictures) }
    }
}
