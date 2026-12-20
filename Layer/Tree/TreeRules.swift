import CoreGraphics
import Foundation

enum TreeRules {
    static let maximumDepth = 32
    static let maximumNodes = 5_000

    @discardableResult
    static func apply(to content: inout TreeContent, after previous: TreeContent?, kept: TreeContent? = nil,
                      measure: TextMeasure = .shared) -> [LayoutDiagnostic] {
        let screensKept = kept.map { unchangedScreens(in: content, since: $0) }
        for index in content.screens.indices where screensKept?[index] != true {
            keepToDevice(&content.screens[index], on: content.device(of: content.screens[index]))
        }
        let canvasKept = kept.map { KeptNodes($0.canvas) }
        moveToCanvas(&content, screensKept: screensKept, canvasKept: canvasKept)
        for index in content.screens.indices where screensKept?[index] != true {
            tidyInside(&content.screens[index].root)
            if Pinning.keepToScreenRoot(&content.screens[index].root) {
                tidyInside(&content.screens[index].root)
                Pinning.keepToScreenRoot(&content.screens[index].root)
            }
            if content.screens[index].root.needsBlockValuesKept { content.screens[index].root.keepBlockValuesInside() }
        }
        let count = content.canvas.count
        let removed = tidy(&content.canvas, besides: canvasKept)
        keepUnreadPlaces(&content.unreadCanvas, among: count, removing: removed)
        unpinCanvas(&content.canvas, besides: canvasKept)
        for index in content.canvas.indices where content.canvas[index].needsBlockValuesKept
            && canvasKept?.holds(content.canvas, at: index) != true {
            content.canvas[index].keepBlockValuesInside()
        }
        for index in content.components.indices {
            tidyInside(&content.components[index].root)
        }
        return layOut(&content, after: previous, kept: kept, measure: measure)
    }

    private static func unchangedScreens(in content: TreeContent, since kept: TreeContent) -> [Bool] {
        let earlier = Dictionary(kept.screens.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return content.screens.map { screen in
            guard let before = earlier[screen.id] else { return false }
            return screen.root.isUnchanged(from: before.root) && kept.device(of: before) == content.device(of: screen)
        }
    }

    private final class KeptNodes {
        let nodes: [LayerNode]
        private lazy var byID = Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        init(_ nodes: [LayerNode]) {
            self.nodes = nodes
        }

        func holds(_ list: [LayerNode], at index: Int) -> Bool {
            let node = list[index]
            if nodes.indices.contains(index), nodes[index].id == node.id {
                return node.isUnchanged(from: nodes[index])
            }
            return byID[node.id].map(node.isUnchanged(from:)) ?? false
        }
    }

    private final class LaidOut {
        let content: TreeContent
        let tokens: DesignTokens
        private lazy var screens = Dictionary(content.screens.map { ($0.id, $0) },
                                              uniquingKeysWith: { first, _ in first })
        private lazy var canvas = Dictionary(content.canvas.map { ($0.id, $0) },
                                             uniquingKeysWith: { first, _ in first })

        init(_ content: TreeContent, laidOutWith tokens: DesignTokens) {
            self.content = content
            self.tokens = tokens
        }

        func laysOutAlike(_ screen: TreeScreen, in design: TreeContent) -> Bool {
            guard let own = screens[screen.id], content.device(of: own) == design.device(of: screen) else {
                return false
            }
            if Pinning.spacingOnAFreeRoot(content.settings.tokens) != Pinning.spacingOnAFreeRoot(tokens),
               screen.root.resolvedLayout == .free, screen.root.children.count(where: { $0.pin != nil && !$0.isHidden }) > 1 {
                return false
            }
            return LayoutEngine.laysOutAlike(screen.root, own.root) && isMeasuredAlike(screen.root)
        }

        func laysOutAlike(_ node: LayerNode) -> Bool {
            guard let own = canvas[node.id] else { return false }
            return LayoutEngine.laysOutAlike(node, own) && isMeasuredAlike(node)
        }

        private func isMeasuredAlike(_ node: LayerNode) -> Bool {
            let earlier = content.settings.tokens
            return earlier.textSizes == tokens.textSizes
                || !TreeEdit.holds(node) { NaturalSize.isMeasuredDifferently($0, with: earlier, and: tokens) }
        }
    }

    static func margin(for device: DeviceFrame) -> CGFloat { device.margin }

    private static func keepToDevice(_ screen: inout TreeScreen, on device: DeviceFrame) {
        screen.keepRootToDevice(device)
        screen.root.padding = padding(for: screen.root.resolvedLayout, on: device)
    }

    private static func padding(for layout: LayerNode.Layout, on device: DeviceFrame) -> LayerNode.Padding {
        guard layout != .free else { return LayerNode.Padding() }
        let margin = margin(for: device)
        var leading = device.safeLeading + margin, trailing = device.safeTrailing + margin
        if let widest = device.maxContentWidth {
            let extra = device.size.width - leading - trailing - widest
            if extra > 0 {
                leading += extra / 2
                trailing += extra / 2
            }
        }
        return LayerNode.Padding(top: device.safeTop + margin, leading: leading,
                                 bottom: device.safeBottom + margin, trailing: trailing)
    }

    private static func moveToCanvas(_ content: inout TreeContent, screensKept: [Bool]?, canvasKept: KeptNodes?) {
        var moved: [LayerNode] = []
        for index in content.screens.indices where screensKept?[index] != true {
            let screen = content.screens[index]
            let scale = screen.scale.isFinite && screen.scale > 0 ? screen.scale : 1
            for var node in takeOut(from: &content.screens[index].root, where: isOffScreen) {
                node = inParent(node, of: screen.root)
                node.frame.origin.x += screen.origin.x / scale
                node.frame.origin.y += screen.origin.y / scale
                node.scale = scale
                moved.append(node)
            }
        }
        let canvas = content.canvas
        let looked = canvasKept.map { kept in
            canvas.isShared(with: kept.nodes) ? [] : canvas.indices.filter { !kept.holds(canvas, at: $0) }
        }
        for index in looked ?? Array(canvas.indices) where holds(content.canvas[index], where: isDrawing) {
            let top = content.canvas[index]
            for var node in takeOut(from: &content.canvas[index], where: isDrawing) {
                node = inParent(node, of: top)
                node.scale = top.scale
                moved.append(node)
            }
        }
        content.canvas += moved
    }

    private static func isOffScreen(_ node: LayerNode) -> Bool { node.kind == .drawing || node.kind == .stickyNote }

    private static func isDrawing(_ node: LayerNode) -> Bool { node.kind == .drawing }

    private static func takeOut(from node: inout LayerNode, where isTaken: (LayerNode) -> Bool) -> [LayerNode] {
        guard holds(node, where: isTaken) else { return [] }
        var taken: [LayerNode] = [], kept: [LayerNode] = [], removed: [Int] = []
        for (index, var child) in node.children.enumerated() {
            let inside = takeOut(from: &child, where: isTaken).map { inParent($0, of: child) }
            if isTaken(child) {
                removed.append(index)
                taken.append(child)
            } else {
                kept.append(child)
            }
            taken += inside
        }
        keepUnreadPlaces(in: &node, removing: removed)
        node.children = kept
        return taken
    }

    private static func holds(_ node: LayerNode, where isTaken: (LayerNode) -> Bool) -> Bool {
        node.children.contains { isTaken($0) || holds($0, where: isTaken) }
    }

    private static func unpinCanvas(_ nodes: inout [LayerNode], besides unchanged: KeptNodes?) {
        let list = nodes
        if let unchanged, list.isShared(with: unchanged.nodes) { return }
        for index in list.indices where Pinning.isOrHoldsAPin(list[index]) {
            if let unchanged, unchanged.holds(list, at: index) { continue }
            Pinning.unpinAll(&nodes[index])
        }
    }

    private static func tidy(_ nodes: inout [LayerNode], besides unchanged: KeptNodes? = nil) -> [Int] {
        let list = nodes
        if let unchanged {
            guard !list.isShared(with: unchanged.nodes),
                  list.indices.contains(where: { !unchanged.holds(list, at: $0) && needsTidying(list[$0]) })
            else { return [] }
        }
        guard nodes.contains(where: needsTidying) else { return [] }
        var kept: [LayerNode] = [], removed: [Int] = []
        for (index, var node) in nodes.enumerated() {
            tidyInside(&node)
            if isEmptyGroup(node) {
                removed.append(index)
            } else if isFreeGroupOfOne(node) {
                kept.append(dissolved(node))
            } else {
                kept.append(node)
            }
        }
        nodes = kept
        return removed
    }

    private static func tidyInside(_ node: inout LayerNode) {
        guard node.children.contains(where: needsTidying) else { return }
        var children = node.children
        let removed = tidy(&children)
        keepUnreadPlaces(in: &node, removing: removed)
        node.children = children
    }

    private static func needsTidying(_ node: LayerNode) -> Bool {
        isEmptyGroup(node) || isFreeGroupOfOne(node) || node.children.contains(where: needsTidying)
    }

    private static func isEmptyGroup(_ node: LayerNode) -> Bool {
        node.instance == nil && node.kind == .group && node.resolvedLayout == .free && node.children.isEmpty && node.unreadChildren.isEmpty
    }

    private static func isFreeGroupOfOne(_ node: LayerNode) -> Bool {
        node.instance == nil && node.kind == .group && node.resolvedLayout == .free && node.children.count == 1 && node.unreadChildren.isEmpty
    }

    private static func dissolved(_ group: LayerNode) -> LayerNode {
        released(group.children[0], from: group)
    }

    static func released(_ child: LayerNode, from container: LayerNode) -> LayerNode {
        var child = inParent(child, of: container)
        child.rotation = child.rotation.flatMap(Rotation.kept)
        child.isLocked = child.isLocked || container.isLocked
        child.isHidden = child.isHidden || container.isHidden
        child.scale = container.scale
        return child
    }

    private static func inParent(_ node: LayerNode, of parent: LayerNode) -> LayerNode {
        var node = node
        let turn = degrees(of: parent)
        guard turn != 0 else {
            node.frame.origin.x += parent.frame.origin.x
            node.frame.origin.y += parent.frame.origin.y
            return node
        }
        let centre = CGPoint(x: node.frame.midX, y: node.frame.midY).applying(parent.transformToParent)
        node.frame.origin = CGPoint(x: centre.x - node.frame.width / 2, y: centre.y - node.frame.height / 2)
        node.rotation = degrees(of: node) + turn
        return node
    }

    private static func degrees(of node: LayerNode) -> Double {
        node.rotation.flatMap { $0.isFinite ? $0 : nil } ?? 0
    }

    static func keepUnreadPlaces(in node: inout LayerNode, removing removed: [Int]) {
        keepUnreadPlaces(&node.unreadChildren, among: node.children.count, removing: removed)
    }

    static func keepUnreadPlaces(_ unread: inout [LayerNode.UnreadChild], among count: Int, removing removed: [Int]) {
        guard !unread.isEmpty, !removed.isEmpty else { return }
        let taken = Set(unread.map(\.index))
        var places: [Int] = [], place = 0
        for _ in 0..<count {
            while taken.contains(place) { place += 1 }
            places.append(place)
            place += 1
        }
        let gone = removed.map { places[$0] }
        for index in unread.indices {
            let place = unread[index].index
            unread[index].index = place - gone.count { $0 < place }
        }
    }

    private static func layOut(_ content: inout TreeContent, after previous: TreeContent?, kept: TreeContent?,
                               measure: TextMeasure) -> [LayoutDiagnostic] {
        var diagnostics: [LayoutDiagnostic] = []
        let tokens = content.settings.tokens
        let earlier = previous.flatMap { $0.settings.tokens == tokens ? $0 : nil }
        let screens = Dictionary((earlier?.screens ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let laidOut = kept.map { LaidOut($0, laidOutWith: tokens) }
        for index in content.screens.indices {
            let screen = content.screens[index], before = screens[screen.id]
            if let before, let earlier, earlier.device(of: before) == content.device(of: screen),
               before.root == screen.root { continue }
            if let laidOut, laidOut.laysOutAlike(screen, in: content) { continue }
            LayoutEngine.layOut(&content.screens[index].root, previous: before?.root, measure: measure, tokens: tokens,
                                diagnostics: &diagnostics)
            if content.screens[index].root.resolvedLayout == .free {
                Pinning.placeOnFreeRoot(&content.screens[index].root, bottom: Pinning.bottom(on: content.device(of: screen)),
                                        spacing: Pinning.spacingOnAFreeRoot(tokens))
            }
        }
        for index in content.canvas.indices where !content.canvas[index].content.others.isEmpty
            && !content.canvas[index].isContainer {
            if let frame = content.canvas[index].frameKeptToItsAspect { content.canvas[index].frame = frame }
        }
        let canvas = Dictionary((earlier?.canvas ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for index in content.canvas.indices where content.canvas[index].isContainer {
            let before = canvas[content.canvas[index].id]
            if before == content.canvas[index] { continue }
            if let laidOut, laidOut.laysOutAlike(content.canvas[index]) { continue }
            fitOnCanvas(&content.canvas[index], measure: measure, tokens: tokens)
            LayoutEngine.layOut(&content.canvas[index], previous: before, measure: measure, tokens: tokens,
                                diagnostics: &diagnostics)
        }
        return diagnostics
    }

    private static func fitOnCanvas(_ node: inout LayerNode, measure: TextMeasure, tokens: DesignTokens) {
        let fitsWidth = node.width.mode == .fit, fitsHeight = node.height.mode == .fit
        guard node.resolvedLayout != .free, fitsWidth || fitsHeight else { return }
        var held = node
        if !fitsWidth { held.width = LayerNode.Sizing(.fixed) }
        if !fitsHeight { held.height = LayerNode.Sizing(.fixed) }
        let fitting = LayoutEngine.size(of: held, proposal: ProposedSize(width: nil, height: nil), measure: measure,
                                        tokens: tokens)
        let size = CGSize(width: fitsWidth ? snapped(fitting.width) : fitting.width,
                          height: fitsHeight ? snapped(fitting.height) : fitting.height)
        guard size != node.frame.size else { return }
        let corner = CGPoint.zero.applying(node.transformToParent)
        var resized = node
        resized.frame = CGRect(origin: .zero, size: size)
        let offset = CGPoint.zero.applying(resized.transformToParent)
        node.frame = CGRect(x: finite(corner.x - offset.x), y: finite(corner.y - offset.y),
                            width: size.width, height: size.height)
    }

    private static func snapped(_ value: CGFloat) -> CGFloat { (value + 0.5).rounded(.down) }

    private static func finite(_ value: CGFloat) -> CGFloat { value.isFinite ? value : 0 }
}
