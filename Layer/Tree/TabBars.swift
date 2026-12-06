import CoreGraphics
import Foundation

enum TabBars {
    static let maximum: Int = {
        if case .items(let maximum)? = ElementKind.tabBar.spec.property(.items)?.type { maximum } else { 5 }
    }()

    struct Kept: Equatable {
        var merged: [Merged] = []
        var tookOutOfContainers = false

        struct Merged: Equatable {
            var bar: UUID
            var dropped: [String]
        }
    }

    @discardableResult static func keep(_ root: inout LayerNode) -> [String] {
        kept(&root).merged.flatMap(\.dropped)
    }

    static func kept(_ root: inout LayerNode) -> Kept {
        guard root.children.contains(where: isOrHoldsABar) else { return Kept() }
        let atRoot = root.children.indices.filter { root.children[$0].kind == .tabBar }
        let below = root.children.contains { $0.kind != .tabBar && holdsABar($0) }
        if !below, atRoot.count == 1, atRoot[0] == root.children.count - 1, root.children[atRoot[0]].pin == .bottom {
            return Kept()
        }

        var found: [LayerNode] = []
        var foundAtRoot: [Int?] = []
        var others: [LayerNode] = []
        var kept = Kept()
        for (index, child) in root.children.enumerated() {
            if child.kind == .tabBar {
                found.append(child)
                foundAtRoot.append(index)
            } else if holdsABar(child) {
                var container = child
                let taken = takeBars(outOf: &container)
                found += taken
                foundAtRoot += Array(repeating: nil, count: taken.count)
                others.append(container)
                kept.tookOutOfContainers = true
            } else {
                others.append(child)
            }
        }

        let keeper = found.indices.first { foundAtRoot[$0] != nil && found[$0].pin == .bottom } ?? 0
        var bar = found[keeper]
        guard let property = bar.kind.spec.property(.items) else { return kept }
        var items = Self.items(of: bar, property)
        var added = false
        for index in found.indices where index != keeper {
            var dropped: [String] = []
            for item in Self.items(of: found[index], property) {
                if items.contains(where: { $0.title.caseInsensitiveCompare(item.title) == .orderedSame && $0.symbol == item.symbol }) {
                    continue
                }
                if items.count < maximum {
                    items.append(item)
                    added = true
                } else {
                    dropped.append(item.title)
                }
            }
            kept.merged.append(Kept.Merged(bar: found[index].id, dropped: dropped))
        }
        if added { bar.set(.items, to: .items(items)) }
        if bar.pin != .bottom { bar.pin = .bottom }

        let removed = found.indices.compactMap { $0 == keeper ? nil : foundAtRoot[$0] }
        TreeRules.keepUnreadPlaces(in: &root, removing: removed)
        root.children = others + [bar]
        return kept
    }

    static func refusal(screen: String, bar: String?) -> String {
        "\(screen) already has a tab bar\(bar.map { ", \($0)" } ?? ""); change its items instead."
    }

    static func mergedReport(dropped: [String]) -> String {
        let joined = "It's a second tab bar, so its tabs join the first."
        guard let last = dropped.last else { return joined }
        let titles = dropped.count == 1 ? last : dropped.dropLast().joined(separator: ", ") + " and " + last
        return joined + " \(titles) didn't fit: a tab bar holds five."
    }

    static func isOrHoldsABar(_ node: LayerNode) -> Bool {
        node.kind == .tabBar || holdsABar(node)
    }

    private static func holdsABar(_ node: LayerNode) -> Bool {
        node.children.contains(where: isOrHoldsABar)
    }

    private static func items(of bar: LayerNode, _ property: PropertySpec) -> [PropertyItem] {
        if case .items(let items)? = bar.content.value(of: property) { items } else { [] }
    }

    private static func takeBars(outOf container: inout LayerNode) -> [LayerNode] {
        var taken: [LayerNode] = []
        var removed: [Int] = []
        var left: [LayerNode] = []
        for (index, child) in container.children.enumerated() {
            if child.kind == .tabBar {
                taken.append(child)
                removed.append(index)
            } else if holdsABar(child) {
                var inner = child
                taken += takeBars(outOf: &inner)
                left.append(inner)
            } else {
                left.append(child)
            }
        }
        TreeRules.keepUnreadPlaces(in: &container, removing: removed)
        container.children = left
        return taken.map { TreeRules.released($0, from: container) }
    }
}
