import CoreGraphics
import Foundation

extension CanvasPicture {
    @MainActor
    static func capture(from model: AppModel, handles: VoiceHandles) -> CanvasPicture {
        let visible = model.canvasSize == .zero ? CGRect.null : model.viewport.visibleRect(in: model.canvasSize)
        let tree = model.store.tree
        var selectedNodes: Set<UUID> = []
        var selectedScreens: Set<TreeScreen.ID> = []
        for thing in model.selectedThings {
            switch thing {
            case .element(let ref): selectedNodes.insert(ref.node)
            case .screen(let id): selectedScreens.insert(id)
            case .several: break
            }
        }

        func picture(of placed: TreeIndex.OwnSpace.Placed, _ node: LayerNode, isOnAScreen: Bool, inLocked: Bool = false) -> Element? {
            guard node.kind != .drawing else { return nil }
            let isLocked = inLocked || node.isLocked
            var element = Element(
                handle: handles.handle(forNode: node.id), kind: node.kind.layerName.lowercased(),
                text: node.writtenWords.trimmingCharacters(in: .whitespacesAndNewlines),
                frame: isOnAScreen ? placed.frame : nil, rotation: Rotation.kept(placed.degrees) ?? 0,
                isSelected: selectedNodes.contains(node.id), isLocked: isLocked, isHidden: node.isHidden
            )
            element.isPinned = node.pin != nil
            if let block = node.block {
                element.isContainer = true
                element.kind = block.writtenNames[0]
                element.look = block.lookWords(for: node.content)
                element.children = leaves(of: node, in: placed.space).compactMap {
                    picture(of: $0.placed, $0.node, isOnAScreen: isOnAScreen, inLocked: isLocked)
                }
            } else if node.isContainer {
                element.isContainer = true
                element.layout = words(for: node.layout)
                element.children = inReadingOrder(node, in: placed.space).compactMap {
                    picture(of: $0.placed, $0.node, isOnAScreen: isOnAScreen, inLocked: isLocked)
                }
            } else {
                element.look = look(of: node)
            }
            return element
        }

        var whole = CanvasPicture()
        for screen in tree.screens {
            let device = tree.device(of: screen)
            let frame = screen.canvasFrame(on: device)
            let shown = frame.intersection(visible)
            let share = shown.isNull || frame.isEmpty ? 0 : Double(shown.width * shown.height / (frame.width * frame.height))
            let handle = handles.handle(forScreen: screen.id)
            let root = TreeIndex.OwnSpace.host.placing(screen.root).space
            whole.screens.append(Screen(
                handle: handle, name: screen.name, size: inWholePoints(device.size), visibleShare: share,
                isSelected: selectedScreens.contains(screen.id), isLocked: screen.isLocked == true,
                elements: inReadingOrder(screen.root, in: root).compactMap {
                    picture(of: $0.placed, $0.node, isOnAScreen: true, inLocked: screen.root.isLocked)
                },
                layout: words(for: screen.root.layout)
            ))
        }
        whole.loose = tree.canvas.compactMap { picture(of: TreeIndex.OwnSpace.host.placing($0), $0, isOnAScreen: false) }
        whole.devices = tree.settings.customDevices.map { "\"\($0.name)\" \($0.size.width.wholePoints)x\($0.size.height.wholePoints)" }
        return whole
    }

    static func words(for layout: LayerNode.Layout?) -> String? {
        switch layout ?? .free {
        case .free:
            return nil
        case .stack(let stack):
            let isRow = stack.axis == .horizontal
            var words = "\(stack.scrolls ? "scrolling row" : isRow ? "row" : "column"), spacing \(points(stack.spacing))"
            switch stack.alignment {
            case .start: break
            case .center: words += ", centred"
            case .end: words += isRow ? ", bottom" : ", right"
            case .fill: words += ", stretched"
            }
            return words
        case .grid(let grid):
            let spacing = grid.columnSpacing == grid.rowSpacing
                ? "spacing \(points(grid.columnSpacing))"
                : "spacing \(points(grid.columnSpacing)) across, \(points(grid.rowSpacing)) down"
            return "grid of \(grid.columns), \(spacing)"
        case .overlay:
            return "overlay"
        }
    }

    private static func leaves(of container: LayerNode, in space: TreeIndex.OwnSpace)
        -> [(node: LayerNode, placed: TreeIndex.OwnSpace.Placed)] {
        inReadingOrder(container, in: space).flatMap { child in
            child.node.isContainer ? leaves(of: child.node, in: child.placed.space) : [child]
        }
    }

    private static func inReadingOrder(_ container: LayerNode, in space: TreeIndex.OwnSpace)
        -> [(node: LayerNode, placed: TreeIndex.OwnSpace.Placed)] {
        let placed = container.children.map { (node: $0, placed: space.placing($0)) }
        guard container.resolvedLayout == .free else { return placed }
        return placed.sorted { ($0.placed.frame.minY, $0.placed.frame.minX) < ($1.placed.frame.minY, $1.placed.frame.minX) }
    }

    private static func look(of node: LayerNode) -> [String] {
        var look: [String] = []
        if node.hasFill { look.append("colour \(name(of: node.resolvedTint))") }
        if let textColour = node.style.textColor { look.append("text \(name(of: textColour))") }
        if let size = node.style.fontSize { look.append("\(points(size))pt") }
        if let weight = node.style.fontWeight, weight != .regular { look.append(weight.rawValue) }
        return look + LookWords.words(for: node)
    }

    private static func name(of colour: RGBColor) -> String {
        ColourWords.named.filter { $0.value == colour }.map(\.key).min { ($0.count, $0) < ($1.count, $1) } ?? colour.hex
    }

    private static func points(_ value: CGFloat) -> Int { value.rounded().wholePoints }

    private static func inWholePoints(_ size: CGSize) -> CGSize {
        CGSize(width: CGFloat(size.width.wholePoints), height: CGFloat(size.height.wholePoints))
    }
}
