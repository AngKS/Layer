import CoreGraphics
import Foundation

/// The tab bar rules (spec §6; plan 4, call 17): a tab bar lives on its screen's root, pinned to the bottom and the root's
/// last child, so it is lowest, and a screen has one. `Pinning.keepToScreenRoot` runs them on every change, and
/// `TreeValidator.fixGenerated` on generated and imported trees. A tab bar on the open canvas is a draft, left loose
/// (call 19).
enum TabBars {
    /// How many tabs a bar holds: its items' maximum.
    static let maximum: Int = {
        if case .items(let maximum)? = ElementKind.tabBar.spec.property(.items)?.type { maximum } else { 5 }
    }()

    /// What keeping a root to the rules did: each bar merged into the one kept, with the titles of its that didn't fit,
    /// and whether a bar was taken out of a container below the root, which may leave that container empty or alone.
    struct Kept: Equatable {
        var merged: [Merged] = []
        var tookOutOfContainers = false

        struct Merged: Equatable {
            var bar: UUID
            var dropped: [String]
        }
    }

    /// A screen root kept to the tab bar rules (spec §6, call 17): every tab bar below the root's own children moved
    /// to the root, keeping its place on the screen; several merged into the first in reading order, each later
    /// bar's items added unless one already there has the same title (ignoring case) and symbol, up to five, and the
    /// later bars removed; the one left pinned to the bottom and the root's last child. Unread children keep their
    /// indices. Returns the titles that didn't fit. Idempotent.
    ///
    /// A bar already pinned on the root is the one kept, before any earlier in reading order: a pasted bar joins the
    /// screen's own, which stays where it is.
    @discardableResult static func keep(_ root: inout LayerNode) -> [String] {
        kept(&root).merged.flatMap(\.dropped)
    }

    /// `keep`, saying what it did.
    static func kept(_ root: inout LayerNode) -> Kept {
        guard root.children.contains(where: isOrHoldsABar) else { return Kept() }
        let atRoot = root.children.indices.filter { root.children[$0].kind == .tabBar }
        let below = root.children.contains { $0.kind != .tabBar && holdsABar($0) }
        if !below, atRoot.count == 1, atRoot[0] == root.children.count - 1, root.children[atRoot[0]].pin == .bottom {
            return Kept()
        }

        // Every bar in reading order, in the root's space, and the root's other children without them.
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

        // The one kept: the first already pinned on the root, else the first.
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

        // The bars merged away from the root go, and unread children keep their places among what is left; the one kept
        // moves to the end as the pinned ones moved, leaving theirs as they are.
        let removed = found.indices.compactMap { $0 == keeper ? nil : foundAtRoot[$0] }
        TreeRules.keepUnreadPlaces(in: &root, removing: removed)
        root.children = others + [bar]
        return kept
    }

    /// "<screen> already has a tab bar, <bar>; change its items instead.", or without ", <bar>" when nil.
    static func refusal(screen: String, bar: String?) -> String {
        "\(screen) already has a tab bar\(bar.map { ", \($0)" } ?? ""); change its items instead."
    }

    /// What an import says of a bar merged into another: "It's a second tab bar, so its tabs join the first.", then the
    /// titles that didn't fit, if any: " Help and Saved didn't fit: a tab bar holds five."
    static func mergedReport(dropped: [String]) -> String {
        let joined = "It's a second tab bar, so its tabs join the first."
        guard let last = dropped.last else { return joined }
        let titles = dropped.count == 1 ? last : dropped.dropLast().joined(separator: ", ") + " and " + last
        return joined + " \(titles) didn't fit: a tab bar holds five."
    }

    // MARK: - Finding them

    static func isOrHoldsABar(_ node: LayerNode) -> Bool {
        node.kind == .tabBar || holdsABar(node)
    }

    private static func holdsABar(_ node: LayerNode) -> Bool {
        node.children.contains(where: isOrHoldsABar)
    }

    /// The items `bar` reads as: held, else its default.
    private static func items(of bar: LayerNode, _ property: PropertySpec) -> [PropertyItem] {
        if case .items(let items)? = bar.content.value(of: property) { items } else { [] }
    }

    /// The bars inside `container`, at any depth, in reading order, each taken out and put in the space `container`
    /// sits in, where it was on the screen (`TreeRules.released`). Unread children keep their places.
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
