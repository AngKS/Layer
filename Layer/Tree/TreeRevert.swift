import CoreGraphics
import Foundation

extension LayerNode {
    static func reverting(_ current: LayerNode, after: LayerNode, to before: LayerNode) -> LayerNode {
        func reverted(_ node: LayerNode) -> LayerNode {
            var back = FieldsBack(result: node, after: after, before: before)
            visitRevertedFields(&back)
            return back.result
        }
        var result = reverted(after).withoutChildren == before.withoutChildren ? reverted(current) : before
        result.children = current.children
        return result
    }

    static let revertedFields: Set<String> = {
        var names = FieldNames<LayerNode>()
        LayerNode.visitRevertedFields(&names)
        return names.names
    }()

    var withoutChildren: LayerNode {
        var node = self
        node.children = []
        return node
    }

    fileprivate static func visitRevertedFields(_ visitor: inout some RevertedFieldVisitor<LayerNode>) {
        visitor.visit("id", \.id)
        visitor.visit("kind", \.kind)
        visitor.visit("unreadChildren", \.unreadChildren)
        visitor.visit("layout", \.layout)
        visitor.visit("padding", \.padding)
        visitor.visit("width", \.width)
        visitor.visit("height", \.height)
        visitor.visit("frame", \.frame)
        visitor.visit("rotation", \.rotation)
        visitor.visit("scale", \.scale)
        visitor.visit("pin", \.pin)
        visitor.visit("content.text", \.content.text)
        visitor.visit("content.symbol", \.content.symbol)
        visitor.visit("content.shape", \.content.shape)
        visitor.visit("content.imageID", \.content.imageID)
        visitor.visit("content.isOn", \.content.isOn)
        visitor.visit("content.value", \.content.value)
        visitor.visit("content.buttonLook", \.content.buttonLook)
        visitor.visit("content.ink", \.content.ink)
        visitor.visitByKey("content.others", \.content.others)
        visitor.visit("style.tint", \.style.tint)
        visitor.visit("style.fontSize", \.style.fontSize)
        visitor.visit("style.fontWeight", \.style.fontWeight)
        visitor.visit("style.textColor", \.style.textColor)
        visitor.visit("style.textAlignment", \.style.textAlignment)
        visitor.visit("style.cornerRadius", \.style.cornerRadius)
        visitor.visit("style.opacity", \.style.opacity)
        visitor.visit("style.borderColor", \.style.borderColor)
        visitor.visit("style.borderWidth", \.style.borderWidth)
        visitor.visit("style.hasShadow", \.style.hasShadow)
        visitor.visit("style.tintToken", \.style.tintToken)
        visitor.visit("style.textColorToken", \.style.textColorToken)
        visitor.visit("style.borderColorToken", \.style.borderColorToken)
        visitor.visit("style.surfaceToken", \.style.surfaceToken)
        visitor.visit("style.spacingToken", \.style.spacingToken)
        visitor.visit("style.radiusToken", \.style.radiusToken)
        visitor.visit("style.textStyle", \.style.textStyle)
        visitor.visit("name", \.name)
        visitor.visit("isLocked", \.isLocked)
        visitor.visit("isHidden", \.isHidden)
        visitor.visit("accessibility", \.accessibility)
        visitor.visit("sketch", \.sketch)
        visitor.visit("source", \.source)
        visitor.visit("interaction", \.interaction)
        visitor.visit("controlState", \.controlState)
        visitor.visit("instance", \.instance)
        visitor.visit("unknownKeys", \.unknownKeys)
        visitor.visit("unknownPartKeys", \.unknownPartKeys)
    }
}

private protocol RevertedFieldVisitor<Root> {
    associatedtype Root
    mutating func visit<Value: Equatable>(_ name: String, _ field: WritableKeyPath<Root, Value>)
    mutating func visitByKey<Key: Hashable, Value: Equatable>(_ name: String, _ field: WritableKeyPath<Root, [Key: Value]>)
}

private struct FieldsBack<Root>: RevertedFieldVisitor {
    var result: Root
    let after: Root
    let before: Root

    mutating func visit<Value: Equatable>(_ name: String, _ field: WritableKeyPath<Root, Value>) {
        if after[keyPath: field] != before[keyPath: field] { result[keyPath: field] = before[keyPath: field] }
    }

    mutating func visitByKey<Key: Hashable, Value: Equatable>(_ name: String, _ field: WritableKeyPath<Root, [Key: Value]>) {
        let left = after[keyPath: field], was = before[keyPath: field]
        guard left != was else { return }
        for key in Set(left.keys).union(was.keys) where left[key] != was[key] {
            result[keyPath: field][key] = was[key]
        }
    }
}

private struct FieldNames<Root>: RevertedFieldVisitor {
    var names: Set<String> = []

    mutating func visit<Value: Equatable>(_ name: String, _ field: WritableKeyPath<Root, Value>) {
        names.insert(name)
    }

    mutating func visitByKey<Key: Hashable, Value: Equatable>(_ name: String, _ field: WritableKeyPath<Root, [Key: Value]>) {
        names.insert(name)
    }
}

extension TreeScreen {
    static func reverting(_ current: TreeScreen, after: TreeScreen, to before: TreeScreen) -> TreeScreen {
        func reverted(_ screen: TreeScreen) -> TreeScreen {
            var back = FieldsBack(result: screen, after: after, before: before)
            visitRevertedFields(&back)
            var result = back.result
            result.root = LayerNode.reverting(screen.root, after: after.root, to: before.root)
            return result
        }
        var result = reverted(after).withoutRootChildren == before.withoutRootChildren ? reverted(current) : before
        result.root.children = current.root.children
        return result
    }

    static let revertedFields: Set<String> = {
        var names = FieldNames<TreeScreen>()
        visitRevertedFields(&names)
        return names.names.union(["root"])
    }()

    fileprivate static func visitRevertedFields(_ visitor: inout some RevertedFieldVisitor<TreeScreen>) {
        visitor.visit("id", \.id)
        visitor.visit("name", \.name)
        visitor.visit("origin", \.origin)
        visitor.visit("scale", \.scale)
        visitor.visit("deviceID", \.deviceID)
        visitor.visit("isLocked", \.isLocked)
        visitor.visit("colorScheme", \.colorScheme)
        visitor.visit("unknownKeys", \.unknownKeys)
    }

    var withoutRootChildren: TreeScreen {
        var screen = self
        screen.root.children = []
        return screen
    }
}

extension TreeContent {
    func reverting(_ after: TreeContent, to before: TreeContent) -> TreeContent {
        if self == after { return before }
        var result = self
        if after.title != before.title, title == after.title { result.title = before.title }
        if after.settings != before.settings { result.settings = before.settings }
        if after.components != before.components { result.components = before.components }
        if after.unknownKeys != before.unknownKeys { result.unknownKeys = before.unknownKeys }
        if after.manifestUnknownKeys != before.manifestUnknownKeys { result.manifestUnknownKeys = before.manifestUnknownKeys }
        if after.unreadCanvas != before.unreadCanvas { result.unreadCanvas = before.unreadCanvas }
        if after.unreadScreens != before.unreadScreens { result.unreadScreens = before.unreadScreens }
        guard after.screens != before.screens || after.canvas != before.canvas else { return result }

        let untouched = TreeRecords.hosts(alikeIn: [self, after, before])
        let now = TreeRecords(self, leavingWhole: untouched)
        let left = TreeRecords(after, leavingWhole: untouched)
        let was = TreeRecords(before, leavingWhole: untouched)
        let shared = now.shared.union(left.shared).union(was.shared)
        var undone = now
        undone.screens = Self.reverting(now.screens, after: left.screens, before: was.screens, id: \.id, fields: TreeScreen.reverting)

        for id in left.order where was.records[id] == nil && !shared.contains(id) { undone.records[id] = nil }
        var posed: [UUID: TreeRecords.Posed] = [:]
        for id in was.order where !shared.contains(id) {
            guard let b = was.records[id] else { continue }
            guard let a = left.records[id] else {
                undone.restore(b, id: id)
                continue
            }
            guard !a.isSame(as: b), let c = undone.records[id] else { continue }
            var merged = c
            merged.node = LayerNode.reverting(c.node, after: a.node, to: b.node)
            merged.parent = a.parent != b.parent ? b.parent : c.parent
            posed[id] = TreeRecords.Posed(now: c, after: a, before: b)
            undone.records[id] = merged
        }

        let orphans = undone.takeOutOrphans(placedFrom: now, else: was, posed: &posed, in: self, else: before)
        undone.putInOrder(after: left, before: was, orphans: orphans, leaving: shared)
        undone.rebuild(into: &result, posed: posed)
        return result
    }

    mutating func takeBack(_ after: TreeContent, to before: TreeContent) {
        if before.title != after.title, title == after.title { title = before.title }
        if before.settings != after.settings, settings == after.settings { settings = before.settings }
        if before.components != after.components, components == after.components { components = before.components }
        if before.unknownKeys != after.unknownKeys, unknownKeys == after.unknownKeys { unknownKeys = before.unknownKeys }
        if before.manifestUnknownKeys != after.manifestUnknownKeys, manifestUnknownKeys == after.manifestUnknownKeys {
            manifestUnknownKeys = before.manifestUnknownKeys
        }
        if before.unreadCanvas != after.unreadCanvas, unreadCanvas == after.unreadCanvas { unreadCanvas = before.unreadCanvas }
        if before.unreadScreens != after.unreadScreens, unreadScreens == after.unreadScreens { unreadScreens = before.unreadScreens }
        guard after.screens != before.screens || after.canvas != before.canvas else { return }

        let untouched = TreeRecords.hosts(alikeIn: [self, after, before])
        let was = TreeRecords(before, leavingWhole: untouched)
        let left = TreeRecords(after, leavingWhole: untouched)
        var now = TreeRecords(self, leavingWhole: untouched)
        let shared = now.shared.union(left.shared).union(was.shared)

        let screensLeft = Dictionary(left.screens.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (index, screen) in was.screens.enumerated() {
            if let leftScreen = screensLeft[screen.id] {
                if leftScreen != screen, let here = now.screens.firstIndex(where: { $0.id == screen.id }), now.screens[here] == leftScreen {
                    now.screens[here] = screen
                }
            } else if !now.screens.contains(where: { $0.id == screen.id }) {
                now.screens.insert(screen, at: min(index, now.screens.count))
            }
        }

        var posed: [UUID: TreeRecords.Posed] = [:]
        for id in was.order where !shared.contains(id) {
            guard let b = was.records[id] else { continue }
            if let a = left.records[id] {
                guard !a.isSame(as: b), let c = now.records[id], c.isSame(as: a) else { continue }
                if a.parent == b.parent {
                    now.records[id]?.node = b.node
                    posed[id] = TreeRecords.Posed(at: b)
                } else if now.holds(b.parent), !now.isWithin(b.parent, of: id) {
                    now.take(id)
                    now.put(b, id: id, at: was.index(of: id))
                }
            } else if now.records[id] == nil, now.holds(b.parent) {
                now.put(b, id: id, at: was.index(of: id))
            }
        }

        for id in left.order.reversed() where was.records[id] == nil && !shared.contains(id) {
            guard let c = now.records[id], let a = left.records[id], c.isSame(as: a), now.isEmpty(.node(id)) else { continue }
            now.take(id)
        }
        let screensBefore = Set(was.screens.map(\.id))
        let emptyAdded = Set(now.screens.filter { screen in
            !screensBefore.contains(screen.id) && screensLeft[screen.id] == screen && now.isEmpty(.node(screen.root.id))
        }.map(\.id))
        now.screens.removeAll { emptyAdded.contains($0.id) }

        for (parent, order) in was.lists {
            let leftOrder = left.lists[parent] ?? []
            guard order != leftOrder, Set(order) == Set(leftOrder), now.lists[parent] == leftOrder else { continue }
            now.lists[parent] = order
        }

        now.rebuild(into: &self, posed: posed)
    }

    private static func reverting<Item: Equatable, ID: Hashable>(
        _ current: [Item], after: [Item], before: [Item], id: (Item) -> ID,
        fields: (_ current: Item, _ after: Item, _ before: Item) -> Item
    ) -> [Item] {
        guard after != before else { return current }
        let beforeIDs = Set(before.map(id))
        var kept: [ID: Item] = [:]
        for item in after where kept[id(item)] == nil { kept[id(item)] = item }
        var result = current

        let added = Set(kept.keys).subtracting(beforeIDs)
        if !added.isEmpty { result.removeAll { added.contains(id($0)) } }

        let moved = TreeRecords.moved(from: before.map(id), to: after.map(id))
        for (index, item) in before.enumerated() {
            let key = id(item)
            let afterwards = kept[key]
            let altered = afterwards.map { $0 != item } ?? true
            let isMoved = moved.contains(key)
            guard altered || isMoved else { continue }
            let at = result.firstIndex { id($0) == key }
            func restored(_ now: Item) -> Item { afterwards.map { fields(now, $0, item) } ?? item }
            if let at, !isMoved {
                result[at] = restored(result[at])
                continue
            }
            if at == nil, afterwards != nil { continue }
            let value = at.map { altered ? restored(result[$0]) : result[$0] } ?? item
            if let at { result.remove(at: at) }
            var place = 0
            for earlier in before[..<index].reversed() {
                let earlierID = id(earlier)
                if let found = result.firstIndex(where: { id($0) == earlierID }) {
                    place = found + 1
                    break
                }
            }
            result.insert(value, at: place)
        }
        return result
    }
}
