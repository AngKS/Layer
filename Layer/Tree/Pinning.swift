import CoreGraphics
import Foundation
import os

enum Pinning {
    @discardableResult
    static func keepToScreenRoot(_ root: inout LayerNode) -> Bool {
        if root.pin != nil { root.pin = nil }
        for index in root.children.indices where holdsAPin(root.children[index]) {
            for inner in root.children[index].children.indices where isOrHoldsAPin(root.children[index].children[inner]) {
                unpinAll(&root.children[index].children[inner])
            }
        }
        keepPinnedLast(&root.children)
        let kept = TabBars.kept(&root)
        let dropped = kept.merged.flatMap(\.dropped)
        if !dropped.isEmpty {
            log.info("A tab bar merged into another had no room for \(dropped.joined(separator: ", "), privacy: .private).")
        }
        return kept.tookOutOfContainers
    }

    private static let log = Logger(subsystem: "kahshin.Layer", category: "rules")

    static func unpinAll(_ node: inout LayerNode) {
        if node.pin != nil { node.pin = nil }
        for index in node.children.indices where isOrHoldsAPin(node.children[index]) {
            unpinAll(&node.children[index])
        }
    }

    static func isOrHoldsAPin(_ node: LayerNode) -> Bool { node.pin != nil || holdsAPin(node) }

    private static func holdsAPin(_ node: LayerNode) -> Bool { node.children.contains(where: isOrHoldsAPin) }

    private static func keepPinnedLast(_ children: inout [LayerNode]) {
        guard let firstPinned = children.firstIndex(where: { $0.pin != nil }),
              children[firstPinned...].contains(where: { $0.pin == nil }) else { return }
        children = children.filter { $0.pin == nil } + children.filter { $0.pin != nil }
    }
}

extension Pinning {
    static func bottom(on device: DeviceFrame) -> CGFloat {
        device.size.height - device.safeBottom - TreeRules.margin(for: device)
    }

    static func spacingOnAFreeRoot(_ tokens: DesignTokens) -> CGFloat {
        tokens.spacing(nearest: 12)
    }

    static func placeOnFreeRoot(_ root: inout LayerNode, bottom: CGFloat, spacing: CGFloat) {
        guard root.children.contains(where: { $0.pin != nil }) else { return }
        var line = finite(bottom)
        let gap = finite(spacing) > 0 ? finite(spacing) : 0
        for index in root.children.indices.reversed() where root.children[index].pin != nil && !root.children[index].isHidden {
            let height = root.children[index].frame.size.height
            let top = snapped(line - (height.isFinite && height > 0 ? height : 0))
            if root.children[index].frame.origin.y != top { root.children[index].frame.origin.y = top }
            line = top - gap
        }
    }

    private static func snapped(_ value: CGFloat) -> CGFloat { (value + 0.5).rounded(.down) }

    private static func finite(_ value: CGFloat) -> CGFloat {
        value.isFinite ? min(max(value, -LayoutEngine.maximumLength), LayoutEngine.maximumLength) : 0
    }
}

extension Pinning {
    static func comesLoose(by translation: CGSize, height: CGFloat, staysPinned: Bool) -> Bool {
        guard !staysPinned, translation.height.isFinite else { return false }
        return -translation.height > (height.isFinite ? max(0, height) : 0)
    }
}
