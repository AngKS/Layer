import CoreGraphics
import Foundation

enum LayoutChoice: String, CaseIterable, Sendable {
    case free, row, column, grid, overlay

    init(_ layout: LayerNode.Layout) {
        switch layout {
        case .free: self = .free
        case .stack(let stack): self = stack.axis == .horizontal ? .row : .column
        case .grid: self = .grid
        case .overlay: self = .overlay
        }
    }

    var title: String {
        switch self {
        case .free: "Free"
        case .row: "Row"
        case .column: "Column"
        case .grid: "Grid"
        case .overlay: "Overlay"
        }
    }

    static func choices(forScreenRoot: Bool) -> [LayoutChoice] {
        forScreenRoot ? [.free, .column] : allCases
    }

    func layout(from current: LayerNode.Layout, children: [LayerNode], rhythm: [CGFloat]) -> LayerNode.Layout {
        switch self {
        case .free:
            return .free
        case .overlay:
            if case .overlay = current { return current }
            return .overlay(LayerNode.Alignment())
        case .row, .column:
            let axis: LayerNode.Axis = self == .row ? .horizontal : .vertical
            if case .stack(var stack) = current {
                stack.axis = axis
                return .stack(stack)
            }
            return TreeEdit.groupedLayout(of: children, as: self == .row ? .row : .column, rhythm: rhythm)
        case .grid:
            if case .grid = current { return current }
            return TreeEdit.groupedLayout(of: children, as: .grid, rhythm: rhythm)
        }
    }
}

enum SizingChoice: String, CaseIterable, Sendable {
    case fit, fill, fixed

    init(_ sizing: LayerNode.Sizing) {
        switch sizing.mode {
        case .fit: self = .fit
        case .fill: self = .fill
        case .fixed: self = .fixed
        }
    }

    var title: String {
        switch self {
        case .fit: "Fit"
        case .fill: "Fill"
        case .fixed: "Fixed"
        }
    }
}

extension DesignStore {
    func updateLayout(_ id: UUID, _ body: (inout LayerNode.Layout) -> Void) {
        guard let current = node(id), current.isContainer, current.resolvedLayout != .free else { return }
        var layout = current.resolvedLayout
        body(&layout)
        layout = Self.clamped(layout)
        guard layout != current.resolvedLayout else { return }
        update(id) { $0.layout = layout }
    }

    func setPadding(_ id: UUID, _ padding: LayerNode.Padding) {
        func side(_ value: CGFloat) -> CGFloat { value.isFinite && value > 0 ? value : 0 }
        guard let current = node(id), current.isContainer else { return }
        let clean = LayerNode.Padding(top: side(padding.top), leading: side(padding.leading),
                                      bottom: side(padding.bottom), trailing: side(padding.trailing))
        guard clean != current.padding else { return }
        update(id) { $0.padding = clean }
    }

    func setSizing(_ id: UUID, axis: LayerNode.Axis, _ choice: SizingChoice, points: CGFloat? = nil) {
        guard ref(of: id) != nil else { return }
        update(id) { node in
            var sizing = axis == .horizontal ? node.width : node.height
            switch choice {
            case .fit:
                sizing.mode = .fit
            case .fill:
                if case .fill = sizing.mode {} else { sizing.mode = .fill(weight: 1) }
            case .fixed:
                sizing.mode = .fixed
                if let points, points.isFinite, points >= 1 {
                    if axis == .horizontal { node.frame.size.width = points } else { node.frame.size.height = points }
                }
            }
            if axis == .horizontal { node.width = sizing } else { node.height = sizing }
        }
    }

    private static func clamped(_ layout: LayerNode.Layout) -> LayerNode.Layout {
        func spacing(_ value: CGFloat) -> CGFloat { value.isFinite && value > 0 ? value : 0 }
        switch layout {
        case .free, .overlay:
            return layout
        case .stack(var stack):
            stack.spacing = spacing(stack.spacing)
            return .stack(stack)
        case .grid(var grid):
            grid.columns = min(max(grid.columns, 1), 12)
            grid.columnSpacing = spacing(grid.columnSpacing)
            grid.rowSpacing = spacing(grid.rowSpacing)
            return .grid(grid)
        }
    }
}

extension AppModel {
    func changeNodes(_ ids: [UUID], unlockedOnly: Bool = false, where applies: (LayerNode) -> Bool, _ body: (inout LayerNode) -> Void) {
        adjusting {
            for id in ids {
                guard let found = store.placed(id), !unlockedOnly || !found.isLocked, applies(found.node) else { continue }
                store.update(id, body)
            }
        }
    }
}

extension LayerNode {
    func shownFill(tokens: DesignTokens) -> RGBColor {
        shownFill(tokens: tokens, scheme: .light)
    }

    func shownFill(tokens: DesignTokens, scheme: ColorSchemeChoice) -> RGBColor {
        resolvedFill(tokens: tokens, scheme: scheme)
    }
}
