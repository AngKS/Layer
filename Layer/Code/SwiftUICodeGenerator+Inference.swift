import CoreGraphics
import Foundation

extension SwiftUICodeGenerator {
    static let spacing: CGFloat = 16
    static let navigationBarHeight: CGFloat = 96

    struct Item {
        var node: LayerNode
        var frame: CGRect
        var rotation: Double?
    }

    struct InferenceBox {
        var size: CGSize
        var top: CGFloat
        var bottom: CGFloat
        var isScreen: Bool
        var holdsTheLastRowDown = true
    }
}

extension SwiftUICodeGenerator.ScreenWriter {
    typealias Generator = SwiftUICodeGenerator

    func items(of container: LayerNode) -> [Generator.Item] {
        var found: [Generator.Item] = []
        func gather(_ children: [LayerNode], in space: TreeIndex.OwnSpace) {
            for child in children where isWritten(child) {
                let placed = space.placing(child)
                if child.kind == .group, child.resolvedLayout == .free, child.instance == nil, child.interaction == nil {
                    gather(child.children, in: placed.space)
                } else {
                    found.append(Generator.Item(node: child, frame: placed.frame, rotation: Rotation.kept(placed.degrees)))
                }
            }
        }
        gather(container.children.filter { !isInTheInset($0, of: container) }, in: .host)
        return found.sorted { $0.frame.minY < $1.frame.minY }
    }

    mutating func freeScreen(belowNavigationBar: Bool) -> [String] {
        let pinned = pinned(of: screen.root)
        var box = Generator.InferenceBox(size: device.size, top: device.safeTop + (belowNavigationBar ? Generator.navigationBarHeight : 0),
                                         bottom: device.safeBottom, isScreen: true)
        box.holdsTheLastRowDown = pinned.isEmpty
        return inferred(items(of: screen.root), in: box) + pinnedInset(pinned, spacing: 0, inColumn: false)
    }

    mutating func pinnedOnAFreeScreen(_ pinned: [LayerNode]) -> [String] {
        let width = device.size.width
        var views: [String] = []
        for child in pinned {
            if let name = Generator.comment(child.name) { views.append("// \(name)") }
            let item = Generator.Item(node: child, frame: child.frame, rotation: Rotation.kept(child.rotation ?? 0))
            views += view(for: item, margin: 0, contentWidth: width, screenWidth: width)
        }
        return ["VStack(alignment: .leading, spacing: \(gap(Pinning.spacingOnAFreeRoot(context.tokens)))) {"]
            + Generator.indented(views)
            + ["}", ".frame(maxWidth: .infinity, alignment: .leading)", ".padding(.bottom, \(Generator.number(device.margin)))"]
    }

    mutating func freeContainer(_ node: LayerNode) -> [String] {
        let found = items(of: node)
        var padded = node
        if let first = found.first?.frame {
            let held = found.dropFirst().reduce(first) { $0.union($1.frame) }
            let padding = node.padding
            padded.padding = LayerNode.Padding(top: max(0, min(padding.top, held.minY)),
                                               leading: max(0, min(padding.leading, held.minX)),
                                               bottom: max(0, min(padding.bottom, node.frame.height - held.maxY)),
                                               trailing: max(0, min(padding.trailing, node.frame.width - held.maxX)))
        }
        let inset = padded.padding
        let box = Generator.InferenceBox(size: CGSize(width: max(0, node.frame.width - inset.leading - inset.trailing),
                                                      height: max(0, node.frame.height - inset.top - inset.bottom)),
                                         top: 0, bottom: 0, isScreen: false)
        let placed = found.map { item in
            var item = item
            item.frame.origin = CGPoint(x: item.frame.minX - inset.leading, y: item.frame.minY - inset.top)
            return item
        }
        return inferred(placed, in: box)
            + padding(padded)
            + ["    .frame(width: \(Generator.number(node.frame.width)), height: \(Generator.number(node.frame.height)), alignment: .topLeading)"]
    }

    mutating func inferred(_ items: [Generator.Item], in box: Generator.InferenceBox) -> [String] {
        let rows = Generator.rows(of: items)
        let spacing = box.isScreen ? Generator.spacing : Generator.rowSpacing(of: rows)
        let width = box.size.width
        let margin = items.map { min($0.frame.minX, width - $0.frame.maxX) }.min().map { max(0, $0) } ?? 0
        let contentWidth = width - margin * 2
        let topEdge = box.top

        var body: [String] = []
        var previousBottom: CGFloat?
        var usesSpacer = false

        for (index, row) in rows.enumerated() {
            let item = row[0]
            let bounds = row.dropFirst().reduce(item.frame) { $0.union($1.frame) }
            var lines = row.count == 1
                ? view(for: item, margin: margin, contentWidth: contentWidth, screenWidth: width)
                : horizontalStack(row, margin: margin)
            if let previousBottom {
                let gap = bounds.minY - previousBottom
                let isLast = index == rows.count - 1
                let hugsBottom = box.size.height - bounds.maxY <= box.bottom + 60
                if box.isScreen, box.holdsTheLastRowDown, isLast, hugsBottom, gap > spacing * 2 {
                    body.append("Spacer()")
                    usesSpacer = true
                } else if gap - spacing >= 2 {
                    lines.append("    .padding(.top, \(Generator.number(gap - spacing)))")
                }
            }
            if row.count == 1, let name = Generator.comment(item.node.name) {
                lines.insert("// \(name)", at: 0)
            }
            body += lines
            previousBottom = bounds.maxY
        }

        guard !body.isEmpty else { return ["Color.clear"] }
        let modifier = box.isScreen ? "" : "    "
        var lines = ["VStack(alignment: .leading, spacing: \(Generator.number(spacing))) {"]
        lines += Generator.indented(body)
        lines.append("}")
        if margin > 0 { lines.append(modifier + ".padding(.horizontal, \(Generator.number(margin)))") }
        if let first = items.first, first.frame.minY - topEdge >= 1 {
            lines.append(modifier + ".padding(.top, \(Generator.number(first.frame.minY - topEdge)))")
        }
        guard box.isScreen else { return lines }
        if usesSpacer, let last = items.last {
            let inset = box.size.height - box.bottom - last.frame.maxY
            if inset >= 1 { lines.append(".padding(.bottom, \(Generator.number(inset)))") }
        } else {
            lines.append(".frame(maxHeight: .infinity, alignment: .top)")
        }
        return lines
    }

    private mutating func horizontalStack(_ row: [Generator.Item], margin: CGFloat) -> [String] {
        let spacing = zip(row, row.dropFirst()).map { $1.frame.minX - $0.frame.maxX }.min() ?? 0
        var body: [String] = []
        for (item, next) in zip(row, row.dropFirst().map { Optional($0) } + [nil]) {
            if let name = Generator.comment(item.node.name) {
                body.append("// \(name)")
            }
            body += view(for: item, margin: item.frame.minX, contentWidth: .infinity, screenWidth: .infinity)
            if let next, next.frame.minX - item.frame.maxX - spacing >= 2 {
                body.append("Spacer(minLength: \(Generator.number(next.frame.minX - item.frame.maxX - spacing)))")
            }
        }
        var lines = ["HStack(alignment: .center, spacing: \(Generator.number(spacing))) {"] + Generator.indented(body) + ["}"]
        if let first = row.first, first.frame.minX - margin >= 1 {
            lines.append("    .padding(.leading, \(Generator.number(first.frame.minX - margin)))")
        }
        return lines
    }

    private mutating func view(for item: Generator.Item, margin: CGFloat, contentWidth: CGFloat, screenWidth: CGFloat) -> [String] {
        if item.node.instance != nil {
            return Generator.decorate(instanceCall(item.node), node: item.node, typeNames: context.typeNames)
        }
        guard item.node.isContainer else {
            return Generator.inferredLeaf(
                Generator.Leaf(node: item.node, frame: item.frame, rotation: item.rotation, tokens: context.tokens, typeNames: context.typeNames),
                margin: margin,
                contentWidth: contentWidth,
                screenWidth: screenWidth
            )
        }
        let fillsWidth = item.frame.width >= contentWidth - 1
        let centered = ElementLayout.isCentered(item.frame, in: screenWidth)
        let written = container(item.node, frames: framesInFreeParent(item.node), stretched: (false, false), rotation: item.rotation)
            + Generator.placement(of: item.frame, margin: margin, fillsWidth: fillsWidth, centered: centered)
        return Generator.decorate(written, node: item.node, typeNames: context.typeNames)
    }
}

extension SwiftUICodeGenerator {
    static func rows(of items: [Item]) -> [[Item]] {
        var rows: [[Item]] = []
        for item in items {
            if let last = rows.last, last.allSatisfy({ sharesRow($0.frame, item.frame) }) {
                rows[rows.count - 1].append(item)
            } else {
                rows.append([item])
            }
        }
        return rows.map { $0.sorted { $0.frame.minX < $1.frame.minX } }
    }

    static func rowSpacing(of rows: [[Item]]) -> CGFloat {
        let bounds = rows.map { row in row.dropFirst().reduce(row[0].frame) { $0.union($1.frame) } }
        let least = zip(bounds, bounds.dropFirst()).map { $1.minY - $0.maxY }.min() ?? spacing
        return max(0, min(spacing, least))
    }

    private static func sharesRow(_ a: CGRect, _ b: CGRect) -> Bool {
        let overlap = min(a.maxY, b.maxY) - max(a.minY, b.minY)
        let apart = a.maxX <= b.minX || b.maxX <= a.minX
        return apart && overlap >= min(a.height, b.height) * 0.5
    }
}
