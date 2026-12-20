import CoreGraphics
import Foundation
import os

struct ProposedSize: Equatable, Sendable {
    var width: CGFloat?
    var height: CGFloat?
}

struct LayoutDiagnostic: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case overflow, textTooWide }
    var node: UUID
    var kind: Kind
}

enum LayoutEngine {
    static let maximumLength: CGFloat = 1_000_000
    static let maximumGap: CGFloat = 10_000

    static func size(of node: LayerNode, proposal: ProposedSize, measure: TextMeasure,
                     tokens: DesignTokens = .standard) -> CGSize {
        var node = node
        settle(&node, previous: nil, placedByParent: true, measure: measure, tokens: tokens)
        let width = Self.width(of: node, offered: offer(proposal.width), measure: measure, tokens: tokens)
        let height = Self.height(of: node, width: width, offered: offer(proposal.height), measure: measure, tokens: tokens)
        return CGSize(width: finite(width), height: finite(height))
    }

    static func layOut(_ node: inout LayerNode, previous: LayerNode?, measure: TextMeasure,
                       tokens: DesignTokens = .standard, diagnostics: inout [LayoutDiagnostic]) {
        settle(&node, previous: previous, placedByParent: false, measure: measure, tokens: tokens)
        place(&node, previous: previous, measure: measure, tokens: tokens, diagnostics: &diagnostics)
    }

    private static func settle(_ node: inout LayerNode, previous: LayerNode?, placedByParent: Bool,
                               measure: TextMeasure, tokens: DesignTokens) {
        guard node.isContainer else { return }
        let free = node.resolvedLayout == .free
        if !isUnchanged(node, since: previous) {
            if free {
                for index in node.children.indices where !node.children[index].isContainer && !node.children[index].isHidden
                    && !node.children[index].content.others.isEmpty {
                    if let frame = node.children[index].frameKeptToItsAspect { node.children[index].frame = frame }
                }
            }
            let earlier = sameIDContainers(in: previous)
            for index in node.children.indices where node.children[index].isContainer && !node.children[index].isHidden {
                settle(&node.children[index], previous: earlier[node.children[index].id], placedByParent: !free,
                       measure: measure, tokens: tokens)
                if free, let frame = fittedInFreeParent(node.children[index], measure: measure, tokens: tokens) {
                    node.children[index].frame = frame
                }
            }
        }
        if free { hug(&node, movingItsFrame: !placedByParent, tokens: tokens) }
    }

    private static func place(_ node: inout LayerNode, previous: LayerNode?, measure: TextMeasure, tokens: DesignTokens,
                              diagnostics: inout [LayoutDiagnostic]) {
        guard node.isContainer, !isUnchanged(node, since: previous) else { return }
        #if DEBUG
        countLaidOut(node.id)
        #endif
        let visible = node.children.indices.filter { !node.children[$0].isHidden }
        let earlier = sameIDContainers(in: previous)
        let kids = visible.map { node.children[$0] }
        let placement: Placement
        switch node.resolvedLayout {
        case .free:
            for index in visible {
                place(&node.children[index], previous: earlier[node.children[index].id], measure: measure, tokens: tokens,
                      diagnostics: &diagnostics)
            }
            return
        case .stack(let stack) where stack.axis == .vertical && kids.contains(where: { $0.pin != nil }):
            placement = placeColumnWithPins(kids, stack, in: contentBox(of: node, tokens: tokens), measure: measure, tokens: tokens)
        case .stack(let stack): placement = placeStack(kids, stack, in: contentBox(of: node, tokens: tokens), measure: measure, tokens: tokens)
        case .grid(let grid): placement = placeGrid(kids, grid, in: contentBox(of: node, tokens: tokens), measure: measure, tokens: tokens)
        case .overlay(let alignment):
            placement = placeOverlay(kids, alignment, in: contentBox(of: node, tokens: tokens), measure: measure, tokens: tokens)
        }
        for (index, frame) in zip(visible, placement.frames) {
            node.children[index].frame = written(frame, for: node.children[index])
        }
        if placement.overflows { diagnostics.append(LayoutDiagnostic(node: node.id, kind: .overflow)) }
        for index in visible where hasWordTooWide(node.children[index], measure: measure, tokens: tokens) {
            diagnostics.append(LayoutDiagnostic(node: node.children[index].id, kind: .textTooWide))
        }
        for index in visible {
            place(&node.children[index], previous: earlier[node.children[index].id], measure: measure, tokens: tokens,
                  diagnostics: &diagnostics)
        }
    }

    private static func width(of node: LayerNode, offered: CGFloat?, measure: TextMeasure, tokens: DesignTokens) -> CGFloat {
        switch (node.width.mode, offered) {
        case (.fixed, _): clean(node.frame.size.width)
        case (.fill, let offered?): clamped(offered, node.width)
        default: clamped(fittingWidth(of: node, offered: offered, measure: measure, tokens: tokens), node.width)
        }
    }

    private static func height(of node: LayerNode, width: CGFloat, offered: CGFloat?, measure: TextMeasure,
                               tokens: DesignTokens) -> CGFloat {
        if let ratio = node.aspectRatio { return clamped(width > 0 && width.isFinite ? width / ratio : 0, node.height) }
        return switch (node.height.mode, offered) {
        case (.fixed, _): clean(node.frame.size.height)
        case (.fill, let offered?): clamped(offered, node.height)
        default: clamped(fittingHeight(of: node, width: width, measure: measure, tokens: tokens), node.height)
        }
    }

    private static func fittingWidth(of node: LayerNode, offered: CGFloat?, measure: TextMeasure,
                                     tokens: DesignTokens) -> CGFloat {
        guard node.isContainer else {
            let room = offered.flatMap { $0 > 0 ? $0 : nil }
            return clean(NaturalSize.of(node, width: room, measure: measure, tokens: tokens).width)
        }
        let padding = cleaned(node.laidOutPadding(tokens: tokens))
        let inner = offered.map { max(0, $0 - padding.leading - padding.trailing) }
        return contentWidth(visibleChildren(of: node), node.resolvedLayout, offered: inner, measure: measure, tokens: tokens)
            + padding.leading + padding.trailing
    }

    private static func fittingHeight(of node: LayerNode, width: CGFloat, measure: TextMeasure,
                                      tokens: DesignTokens) -> CGFloat {
        guard node.isContainer else {
            return clean(NaturalSize.of(node, width: width > 0 ? width : nil, measure: measure, tokens: tokens).height)
        }
        let padding = cleaned(node.laidOutPadding(tokens: tokens))
        let inner = max(0, width - padding.leading - padding.trailing)
        return contentHeight(visibleChildren(of: node), node.resolvedLayout, width: inner, measure: measure, tokens: tokens)
            + padding.top + padding.bottom
    }

    private static func contentWidth(_ kids: [LayerNode], _ layout: LayerNode.Layout, offered: CGFloat?,
                                     measure: TextMeasure, tokens: DesignTokens) -> CGFloat {
        guard !kids.isEmpty else { return 0 }
        switch layout {
        case .free:
            return shapesBox(of: kids)?.width ?? 0
        case .stack(let stack):
            if stack.scrolls, let offered { return offered }
            let widths = Self.widths(of: kids, in: stack, box: offered, stretching: false, measure: measure, tokens: tokens)
            return stack.axis == .vertical ? widths.max() ?? 0 : widths.reduce(0, +) + gaps(stack.spacing, kids.count)
        case .grid(let grid):
            if let offered { return offered }
            let columns = columnCount(grid)
            let widest = kids.map { width(of: $0, offered: nil, measure: measure, tokens: tokens) }.max() ?? 0
            return CGFloat(columns) * widest + gaps(grid.columnSpacing, columns)
        case .overlay:
            return kids.map { width(of: $0, offered: offered, measure: measure, tokens: tokens) }.max() ?? 0
        }
    }

    private static func contentHeight(_ kids: [LayerNode], _ layout: LayerNode.Layout, width: CGFloat,
                                      measure: TextMeasure, tokens: DesignTokens) -> CGFloat {
        guard !kids.isEmpty else { return 0 }
        switch layout {
        case .free:
            return shapesBox(of: kids)?.height ?? 0
        case .stack(let stack):
            let heights = stackSizes(kids, stack, width: width, height: nil, measure: measure, tokens: tokens).map(\.height)
            return stack.axis == .vertical ? heights.reduce(0, +) + gaps(stack.spacing, kids.count) : heights.max() ?? 0
        case .grid(let grid):
            let sizes = gridSizes(kids, grid, width: width, measure: measure, tokens: tokens)
            let rows = rowHeights(sizes, columns: columnCount(grid))
            return rows.reduce(0, +) + gaps(grid.rowSpacing, rows.count)
        case .overlay:
            return overlaySizes(kids, width: width, height: nil, measure: measure, tokens: tokens).map(\.height).max() ?? 0
        }
    }

    private static func stackSizes(_ kids: [LayerNode], _ stack: LayerNode.Stack, width: CGFloat, height: CGFloat?,
                                   measure: TextMeasure, tokens: DesignTokens) -> [CGSize] {
        let widths = Self.widths(of: kids, in: stack, box: width, stretching: true, measure: measure, tokens: tokens)
        let heights = Self.heights(of: kids, widths: widths, in: stack, box: height, measure: measure, tokens: tokens)
        return zip(widths, heights).map { CGSize(width: $0, height: $1) }
    }

    private static func gridSizes(_ kids: [LayerNode], _ grid: LayerNode.Grid, width: CGFloat,
                                  measure: TextMeasure, tokens: DesignTokens) -> [CGSize] {
        let column = columnWidth(grid, width)
        return kids.map { kid in
            let childWidth = self.width(of: kid, offered: column, measure: measure, tokens: tokens)
            return CGSize(width: childWidth,
                          height: self.height(of: kid, width: childWidth, offered: nil, measure: measure, tokens: tokens))
        }
    }

    private static func overlaySizes(_ kids: [LayerNode], width: CGFloat, height: CGFloat?,
                                     measure: TextMeasure, tokens: DesignTokens) -> [CGSize] {
        kids.map { kid in
            let childWidth = self.width(of: kid, offered: width, measure: measure, tokens: tokens)
            return CGSize(width: childWidth,
                          height: self.height(of: kid, width: childWidth, offered: height, measure: measure, tokens: tokens))
        }
    }

    private static func widths(of kids: [LayerNode], in stack: LayerNode.Stack, box: CGFloat?, stretching: Bool,
                               measure: TextMeasure, tokens: DesignTokens) -> [CGFloat] {
        if stack.scrolls {
            return kids.map { kid in
                let takesAShare = kid.width.mode.fills && !NaturalSize.measuresItsWords(kid.kind)
                let share = takesAShare ? box.map { $0 * LayerNode.Stack.scrollingFillShare } : nil
                return width(of: kid, offered: share, measure: measure, tokens: tokens)
            }
        }
        guard stack.axis == .vertical else {
            return mainSizes(of: kids, sizing: \.width, room: box, spacing: stack.spacing) {
                takesTheWidthOffered(kids[$0])
            } size: { index, offered in
                width(of: kids[index], offered: offered, measure: measure, tokens: tokens)
            }
        }
        let stretches = stretching && stack.alignment == .fill
        return kids.map { kid in
            if stretches, let box, kid.width.mode != .fixed, !NaturalSize.keepsItsShape(kid.kind) {
                return clamped(box, kid.width)
            }
            return width(of: kid, offered: box, measure: measure, tokens: tokens)
        }
    }

    private static func heights(of kids: [LayerNode], widths: [CGFloat], in stack: LayerNode.Stack, box: CGFloat?,
                                measure: TextMeasure, tokens: DesignTokens) -> [CGFloat] {
        guard stack.axis == .horizontal else {
            return mainSizes(of: kids, sizing: heightSizing(of:), room: box, spacing: stack.spacing) { _ in
                false
            } size: { index, offered in
                height(of: kids[index], width: widths[index], offered: offered, measure: measure, tokens: tokens)
            }
        }
        let stretches = stack.alignment == .fill
        return kids.indices.map { index in
            let kid = kids[index], sizing = heightSizing(of: kid)
            if stretches, let box, sizing.mode != .fixed, !NaturalSize.keepsItsShape(kid.kind) {
                return clamped(box, sizing)
            }
            return height(of: kid, width: widths[index], offered: box, measure: measure, tokens: tokens)
        }
    }

    private static func takesTheWidthOffered(_ node: LayerNode) -> Bool {
        node.isContainer || NaturalSize.takesTheWidthOffered(node.kind)
    }

    private static func mainSizes(of kids: [LayerNode], sizing: (LayerNode) -> LayerNode.Sizing, room: CGFloat?,
                                  spacing: CGFloat, takesTheRoomOffered: (Int) -> Bool,
                                  size: (Int, CGFloat?) -> CGFloat) -> [CGFloat] {
        var sizes: [CGFloat?] = kids.indices.map { index in
            switch sizing(kids[index]).mode {
            case .fixed: size(index, nil)
            case .fit: room == nil || !takesTheRoomOffered(index) ? size(index, nil) : nil
            case .fill: room == nil ? size(index, nil) : nil
            }
        }
        guard let room else { return sizes.map { $0 ?? 0 } }
        var left = max(0, room - gaps(spacing, kids.count) - sizes.compactMap(\.self).reduce(0, +))
        let sharing = kids.indices.filter { sizes[$0] == nil && sizing(kids[$0]).mode == .fit }
        let ideals = sharing.map { size($0, nil) }
        let order = sharing.indices.sorted { (ideals[$0], $0) < (ideals[$1], $1) }
        for (count, place) in order.enumerated() {
            let index = sharing[place]
            let length = size(index, left / CGFloat(order.count - count))
            sizes[index] = length
            left = max(0, left - length)
        }
        let weights = kids.map { weight(of: sizing($0)) }
        let total = weights.reduce(0, +)
        for index in kids.indices where sizes[index] == nil {
            sizes[index] = clamped(total > 0 ? left * weights[index] / total : 0, sizing(kids[index]))
        }
        return sizes.map { $0 ?? 0 }
    }

    private struct Placement {
        var frames: [CGRect]
        var overflows: Bool
    }

    private static func contentBox(of node: LayerNode, tokens: DesignTokens) -> CGRect {
        let padding = cleaned(node.laidOutPadding(tokens: tokens))
        return CGRect(
            x: padding.leading, y: padding.top,
            width: max(0, clean(node.frame.size.width) - padding.leading - padding.trailing),
            height: max(0, clean(node.frame.size.height) - padding.top - padding.bottom))
    }

    private static func placeStack(_ kids: [LayerNode], _ stack: LayerNode.Stack, in box: CGRect,
                                   measure: TextMeasure, tokens: DesignTokens) -> Placement {
        let vertical = stack.axis == .vertical
        let sizes = stackSizes(kids, stack, width: box.width, height: box.height, measure: measure, tokens: tokens)
        let along = sizes.map { vertical ? $0.height : $0.width }
        let room = vertical ? box.height : box.width
        let spacing = gap(stack.spacing)
        let needed = along.reduce(0, +) + gaps(spacing, kids.count)
        let fills = kids.contains { (vertical ? heightSizing(of: $0) : $0.width).mode.fills }
        let (lead, gap) = distribution(stack.justify, leftover: fills || stack.scrolls ? 0 : max(0, room - needed),
                                       count: kids.count, spacing: spacing)
        var position = lead
        var frames: [CGRect] = []
        for (size, length) in zip(sizes, along) {
            let cross = vertical
                ? offset(stack.alignment, room: box.width, size: size.width)
                : offset(stack.alignment, room: box.height, size: size.height)
            let origin = vertical
                ? CGPoint(x: box.minX + cross, y: box.minY + position)
                : CGPoint(x: box.minX + position, y: box.minY + cross)
            frames.append(CGRect(origin: origin, size: size))
            position += length + gap
        }
        return Placement(frames: frames, overflows: !stack.scrolls && needed > room + slack)
    }

    private static func placeColumnWithPins(_ kids: [LayerNode], _ stack: LayerNode.Stack, in box: CGRect,
                                            measure: TextMeasure, tokens: DesignTokens) -> Placement {
        let pinnedIndices = kids.indices.filter { kids[$0].pin != nil }
        let otherIndices = kids.indices.filter { kids[$0].pin == nil }
        let pinned = pinnedIndices.map { kids[$0] }, others = otherIndices.map { kids[$0] }
        let spacing = gap(stack.spacing)
        let sizes = stackSizes(pinned, stack, width: box.width, height: nil, measure: measure, tokens: tokens)
        let zone = sizes.map(\.height).reduce(0, +) + gaps(spacing, pinned.count)
        var room = box
        room.size.height = max(0, box.height - zone - (others.isEmpty ? 0 : spacing))
        let placed = placeStack(others, stack, in: room, measure: measure, tokens: tokens)
        var frames = [CGRect](repeating: .zero, count: kids.count)
        for (index, frame) in zip(otherIndices, placed.frames) { frames[index] = frame }
        var top = box.maxY - zone
        for (index, size) in zip(pinnedIndices, sizes) {
            frames[index] = CGRect(x: box.minX + offset(stack.alignment, room: box.width, size: size.width), y: top,
                                   width: size.width, height: size.height)
            top += size.height + spacing
        }
        return Placement(frames: frames, overflows: placed.overflows || zone > box.height + slack)
    }

    private static func placeGrid(_ kids: [LayerNode], _ grid: LayerNode.Grid, in box: CGRect,
                                  measure: TextMeasure, tokens: DesignTokens) -> Placement {
        let columns = columnCount(grid)
        let column = columnWidth(grid, box.width)
        let columnSpacing = gap(grid.columnSpacing)
        let rowSpacing = gap(grid.rowSpacing)
        let sizes = gridSizes(kids, grid, width: box.width, measure: measure, tokens: tokens)
        let rows = rowHeights(sizes, columns: columns)
        var frames: [CGRect] = []
        var top = box.minY
        for (row, rowHeight) in rows.enumerated() {
            for index in (row * columns)..<min((row + 1) * columns, kids.count) {
                var size = sizes[index]
                let sizing = heightSizing(of: kids[index])
                if sizing.mode.fills { size.height = clamped(rowHeight, sizing) }
                let cellX = box.minX + CGFloat(index - row * columns) * (column + columnSpacing)
                frames.append(CGRect(
                    x: cellX + offset(grid.alignment.horizontal, room: column, size: size.width),
                    y: top + offset(grid.alignment.vertical, room: rowHeight, size: size.height),
                    width: size.width, height: size.height))
            }
            top += rowHeight + rowSpacing
        }
        let needed = rows.reduce(0, +) + gaps(rowSpacing, rows.count)
        let tooWide = sizes.contains { $0.width > column + slack }
        return Placement(frames: frames, overflows: needed > box.height + slack || tooWide)
    }

    private static func placeOverlay(_ kids: [LayerNode], _ alignment: LayerNode.Alignment, in box: CGRect,
                                     measure: TextMeasure, tokens: DesignTokens) -> Placement {
        let sizes = overlaySizes(kids, width: box.width, height: box.height, measure: measure, tokens: tokens)
        let frames = sizes.map { size in
            CGRect(x: box.minX + offset(alignment.horizontal, room: box.width, size: size.width),
                   y: box.minY + offset(alignment.vertical, room: box.height, size: size.height),
                   width: size.width, height: size.height)
        }
        let overflows = sizes.contains { $0.width > box.width + slack || $0.height > box.height + slack }
        return Placement(frames: frames, overflows: overflows)
    }

    private static func distribution(_ justify: LayerNode.Justify, leftover: CGFloat, count: Int,
                                     spacing: CGFloat) -> (lead: CGFloat, gap: CGFloat) {
        let count = CGFloat(count)
        switch justify {
        case .start: return (0, spacing)
        case .center: return (leftover / 2, spacing)
        case .end: return (leftover, spacing)
        case .spaceBetween: return count > 1 ? (0, spacing + leftover / (count - 1)) : (0, spacing)
        case .spaceAround: return (leftover / count / 2, spacing + leftover / count)
        case .spaceEvenly: return (leftover / (count + 1), spacing + leftover / (count + 1))
        }
    }

    private static func offset(_ alignment: LayerNode.CrossAlignment, room: CGFloat, size: CGFloat) -> CGFloat {
        switch alignment {
        case .start, .fill: 0
        case .center: (room - size) / 2
        case .end: room - size
        }
    }

    private static func offset(_ edge: LayerNode.Edge3, room: CGFloat, size: CGFloat) -> CGFloat {
        switch edge {
        case .start: 0
        case .center: (room - size) / 2
        case .end: room - size
        }
    }

    private static func hasWordTooWide(_ node: LayerNode, measure: TextMeasure, tokens: DesignTokens) -> Bool {
        guard let wordsInset = node.kind.spec.wordsInset else { return false }
        let inset = 2 * wordsInset
        let text = node.content.text
        let width = max(0, clean(node.frame.size.width) - inset)
        let fontSize = NaturalSize.fontSize(of: node, tokens: tokens), weight = NaturalSize.fontWeight(of: node)
        guard !text.isEmpty,
              measure.size(of: text, fontSize: fontSize, weight: weight, width: nil).width > width + slack else { return false }
        return measure.widestWord(in: text, fontSize: fontSize, weight: weight) > width + slack
    }

    private static func fittedInFreeParent(_ node: LayerNode, measure: TextMeasure, tokens: DesignTokens) -> CGRect? {
        let fitsWidth = node.width.mode == .fit, fitsHeight = node.height.mode == .fit
        guard node.isContainer, node.resolvedLayout != .free, fitsWidth || fitsHeight else { return nil }
        let width = fitsWidth
            ? clean(snap(width(of: node, offered: nil, measure: measure, tokens: tokens))) : clean(node.frame.size.width)
        let height = fitsHeight
            ? clean(snap(height(of: node, width: width, offered: nil, measure: measure, tokens: tokens))) : clean(node.frame.size.height)
        return reframed(node, size: CGSize(width: width, height: height), shift: .zero)
    }

    private static func hug(_ node: inout LayerNode, movingItsFrame: Bool, tokens: DesignTokens) {
        let fitsWidth = node.width.mode == .fit, fitsHeight = node.height.mode == .fit
        guard fitsWidth || fitsHeight else { return }
        let padding = cleaned(node.laidOutPadding(tokens: tokens))
        let box = shapesBox(of: visibleChildren(of: node))
        let content = box ?? .zero
        let shift = CGVector(dx: fitsWidth && box != nil ? padding.leading - content.minX : 0,
                             dy: fitsHeight && box != nil ? padding.top - content.minY : 0)
        if shift != .zero {
            for index in node.children.indices {
                let frame = node.children[index].frame
                node.children[index].frame = CGRect(
                    x: finite(finite(frame.origin.x) + shift.dx), y: finite(finite(frame.origin.y) + shift.dy),
                    width: finite(frame.size.width), height: finite(frame.size.height))
            }
        }
        let size = CGSize(
            width: fitsWidth
                ? clean(snap(clamped(content.width + padding.leading + padding.trailing, node.width))) : clean(node.frame.size.width),
            height: fitsHeight
                ? clean(snap(clamped(content.height + padding.top + padding.bottom, node.height))) : clean(node.frame.size.height))
        if movingItsFrame, let frame = reframed(node, size: size, shift: shift) { node.frame = frame }
    }

    private static func reframed(_ node: LayerNode, size: CGSize, shift: CGVector) -> CGRect? {
        guard size != node.frame.size || shift != .zero else { return nil }
        let corner = CGPoint(x: -shift.dx, y: -shift.dy).applying(node.transformToParent)
        var resized = node
        resized.frame = CGRect(origin: .zero, size: size)
        let offset = CGPoint.zero.applying(resized.transformToParent)
        return CGRect(x: finite(corner.x - offset.x), y: finite(corner.y - offset.y), width: size.width, height: size.height)
    }

    private static func shapesBox(of kids: [LayerNode]) -> CGRect? {
        guard !kids.isEmpty else { return nil }
        var minX = CGFloat.infinity, minY = CGFloat.infinity, maxX = -CGFloat.infinity, maxY = -CGFloat.infinity
        for kid in kids {
            let frame = kid.frame
            let rect = CGRect(x: finite(frame.origin.x), y: finite(frame.origin.y),
                              width: clean(frame.size.width), height: clean(frame.size.height))
            let degrees = kid.rotation.flatMap { $0.isFinite ? $0 : nil } ?? 0
            let shape = degrees == 0 ? rect : TurnedRect(rect: rect, degrees: degrees).bounds
            (minX, minY) = (min(minX, shape.minX), min(minY, shape.minY))
            (maxX, maxY) = (max(maxX, shape.maxX), max(maxY, shape.maxY))
        }
        let left = (minX + roundingError).rounded(.down), top = (minY + roundingError).rounded(.down)
        let right = max(left, (maxX - roundingError).rounded(.up)), bottom = max(top, (maxY - roundingError).rounded(.up))
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    private static let roundingError: CGFloat = 0.001

    private static func isUnchanged(_ node: LayerNode, since previous: LayerNode?) -> Bool {
        guard let previous, node.frame.size == previous.frame.size else { return false }
        var placed = node
        placed.frame.origin = previous.frame.origin
        return placed == previous
    }

    static func laysOutAlike(_ a: LayerNode, _ b: LayerNode) -> Bool {
        guard a.id == b.id, a.kind == b.kind, a.frame == b.frame, a.rotation == b.rotation, a.layout == b.layout,
              a.padding == b.padding, a.width == b.width, a.height == b.height, a.isHidden == b.isHidden,
              a.scale == b.scale, a.pin == b.pin, a.content.text == b.content.text, a.content.others == b.content.others, a.style.fontSize == b.style.fontSize,
              a.style.fontWeight == b.style.fontWeight, a.style.textStyle == b.style.textStyle, a.style.spacingToken == b.style.spacingToken,
              a.unreadChildren == b.unreadChildren,
              a.children.count == b.children.count else { return false }
        return a.children.isShared(with: b.children) || zip(a.children, b.children).allSatisfy { laysOutAlike($0, $1) }
    }

    private static func sameIDContainers(in previous: LayerNode?) -> [UUID: LayerNode] {
        guard let previous else { return [:] }
        return Dictionary(previous.children.lazy.filter { $0.isContainer && !$0.isHidden }.map { ($0.id, $0) },
                          uniquingKeysWith: { first, _ in first })
    }

    private static func columnCount(_ grid: LayerNode.Grid) -> Int { min(12, max(1, grid.columns)) }

    static func columnWidth(_ grid: LayerNode.Grid, _ width: CGFloat) -> CGFloat {
        let columns = CGFloat(columnCount(grid))
        return max(0, (width - (columns - 1) * gap(grid.columnSpacing)) / columns)
    }

    private static func rowHeights(_ sizes: [CGSize], columns: Int) -> [CGFloat] {
        stride(from: 0, to: sizes.count, by: columns).map { start in
            sizes[start..<min(start + columns, sizes.count)].map(\.height).max() ?? 0
        }
    }

    private static let slack: CGFloat = 0.5

    private static func written(_ frame: CGRect, for node: LayerNode) -> CGRect {
        let x = finite(frame.origin.x), y = finite(frame.origin.y)
        let width = finite(frame.size.width), height = finite(frame.size.height)
        if node.kind == .drawing { return CGRect(x: x, y: y, width: width, height: height) }
        let left = snap(x), top = snap(y)
        return CGRect(x: left, y: top,
                      width: max(0, finite(snap(x + width) - left)), height: max(0, finite(snap(y + height) - top)))
    }

    private static func snap(_ value: CGFloat) -> CGFloat { (value + 0.5).rounded(.down) }

    private static func finite(_ value: CGFloat) -> CGFloat {
        value.isFinite ? min(max(value, -maximumLength), maximumLength) : 0
    }

    private static func clean(_ value: CGFloat) -> CGFloat { value.isFinite && value > 0 ? min(value, maximumLength) : 0 }

    private static func gap(_ value: CGFloat) -> CGFloat { min(clean(value), maximumGap) }

    private static func offer(_ value: CGFloat?) -> CGFloat? {
        value.flatMap { $0.isFinite ? min(max(0, $0), maximumLength) : nil }
    }

    private static func limit(_ value: CGFloat?) -> CGFloat? {
        value.flatMap { $0.isFinite && $0 >= 0 ? min($0, maximumLength) : nil }
    }

    private static func clamped(_ value: CGFloat, _ sizing: LayerNode.Sizing) -> CGFloat {
        var value = value
        if let maximum = limit(sizing.maximum) { value = min(value, maximum) }
        if let minimum = limit(sizing.minimum) { value = max(value, minimum) }
        return value
    }

    private static func heightSizing(of node: LayerNode) -> LayerNode.Sizing {
        guard node.aspectRatio != nil else { return node.height }
        return LayerNode.Sizing(.fixed, minimum: node.height.minimum, maximum: node.height.maximum)
    }

    private static func weight(of sizing: LayerNode.Sizing) -> CGFloat {
        guard case .fill(let weight) = sizing.mode else { return 0 }
        return clean(weight)
    }

    private static func gaps(_ spacing: CGFloat, _ count: Int) -> CGFloat { gap(spacing) * CGFloat(max(0, count - 1)) }

    private static func cleaned(_ padding: LayerNode.Padding) -> LayerNode.Padding {
        LayerNode.Padding(top: gap(padding.top), leading: gap(padding.leading),
                          bottom: gap(padding.bottom), trailing: gap(padding.trailing))
    }

    private static func visibleChildren(of node: LayerNode) -> [LayerNode] { node.children.filter { !$0.isHidden } }
}

private extension LayerNode.Sizing.Mode {
    var fills: Bool {
        if case .fill = self { true } else { false }
    }
}

#if DEBUG
extension LayoutEngine {
    static var containersLaidOut: Int { work.withLock { $0.total } }

    static func timesLaidOut(_ id: UUID) -> Int { work.withLock { $0.byContainer[id] ?? 0 } }

    fileprivate static func countLaidOut(_ id: UUID) {
        work.withLock { work in
            work.total += 1
            work.byContainer[id, default: 0] += 1
        }
    }

    private static let work = OSAllocatedUnfairLock(initialState: (total: 0, byContainer: [UUID: Int]()))
}
#endif
