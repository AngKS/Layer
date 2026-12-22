import CoreGraphics
import Foundation

extension DesignStore {
    func updateComponent(_ id: UUID, _ body: (inout UserComponent) -> Void) {
        guard let index = content.components.firstIndex(where: { $0.id == id }) else { return }
        var component = content.components[index]
        body(&component)
        component.id = id
        guard component != content.components[index] else { return }
        changeTree(writing: 1) { $0.components[index] = component }
    }

    @discardableResult
    func makeComponent(from node: LayerNode, named name: String) -> UserComponent {
        var root = node
        root.instance = nil
        let component = UserComponent(name: name, root: root)
        asOneStep {
            changeTree(writing: 1) { tree in
                tree.components.append(component)
            }
            update(node.id) {
                $0.instance = ComponentInstance(componentID: component.id)
                $0.interaction = nil
            }
        }
        return component
    }

    func placeComponent(_ id: UUID, on screenID: UUID?) -> UUID? {
        guard let component = content.components.first(where: { $0.id == id }) else { return nil }
        var instance = LayerNode(kind: .group)
        instance.instance = ComponentInstance(componentID: component.id)
        instance.frame = component.root.frame == .zero ? CGRect(x: 20, y: 80, width: 200, height: 80) : component.root.frame
        instance.name = component.name
        instance.layout = component.root.layout ?? .free
        if let screenID, treeScreen(screenID) != nil {
            _ = add(instance, to: .screen(screenID))
        } else if let first = content.screens.first {
            _ = add(instance, to: .screen(first.id))
        } else {
            _ = add(instance, to: .canvas)
        }
        return instance.id
    }
}
