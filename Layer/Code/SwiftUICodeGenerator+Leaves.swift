import CoreGraphics
import Foundation

extension SwiftUICodeGenerator {
    struct Leaf {
        var node: LayerNode
        var frame: CGRect
        var rotation: Double?
        var tokens: DesignTokens
        var typeNames: [UUID: String] = [:]

        var kind: ElementKind { node.kind }
        var text: String { node.content.text }
        var name: String? { node.name }
        var symbol: String? { node.content.symbol }
        var shape: ShapeKind? { node.content.shape }
        var isOn: Bool { node.content.isOn }
        var tint: RGBColor { node.resolvedTint }
        var fontSize: CGFloat? { node.style.fontSize }
        var fontWeight: FontWeightChoice? { node.style.fontWeight }
        var textColor: RGBColor? { node.style.textColor }
        var textAlignment: TextAlignmentChoice? { node.style.textAlignment }
        var cornerRadius: CGFloat? { node.style.cornerRadius }
        var hasShadow: Bool { node.style.hasShadow }

        var resolvedFontSize: CGFloat { node.resolvedFontSize(tokens: tokens) }
        var resolvedFontWeight: FontWeightChoice { node.resolvedFontWeight }
        var resolvedCornerRadius: CGFloat { node.resolvedCornerRadius(tokens: tokens) }
        var resolvedOpacity: Double { node.resolvedOpacity }
        var resolvedButtonLook: ButtonLook { node.resolvedButtonLook }
        var resolvedValue: Double { node.resolvedValue }
        var resolvedTextAlignment: TextAlignmentChoice { node.resolvedTextAlignment }
        var resolvedBorderWidth: CGFloat { node.resolvedBorderWidth }
        var resolvedBorderColor: RGBColor { node.resolvedBorderColor }
        var resolvedRotation: Double { rotation ?? 0 }
        var hasCornerRadius: Bool { node.hasCornerRadius }
        var hasBorder: Bool { node.hasBorder }
        var isCircular: Bool {
            hasCornerRadius && resolvedCornerRadius >= min(frame.width, frame.height) / 2 - 0.5 && abs(frame.width - frame.height) < 1
        }
        var isButton: Bool {
            if case .button = kind.spec.recipe.root.view { true } else { false }
        }
    }

    static func inferredLeaf(_ element: Leaf, margin: CGFloat, contentWidth: CGFloat, screenWidth: CGFloat) -> [String] {
        let frame = element.frame
        let fillsWidth = frame.width >= contentWidth - 1
        let centered = ElementLayout.isCentered(frame, in: screenWidth)
        let (frames, tail) = inferredFrames(element, fillsWidth: fillsWidth, centred: centered)
        let lines = RecipePrinter.lines(element.kind.spec.recipe, for: element, at: .inferred, frames: frames)
        guard !lines.isEmpty else { return [] }
        return decorate(lines + finish(element) + turn(element)
            + (tail ?? placement(of: frame, margin: margin, fillsWidth: fillsWidth, centered: centered)),
                        node: element.node, typeNames: element.typeNames)
    }

    static func inferredFrames(_ leaf: Leaf, fillsWidth: Bool, centred: Bool) -> (frames: [String], tail: [String]?) {
        let frame = leaf.frame
        let size = ".frame(width: \(number(frame.width)), height: \(number(frame.height)))"
        let width = ".frame(width: \(number(frame.width)))"
        switch leaf.kind.spec.recipe.frame.inferred {
        case .none:
            return ([], nil)
        case .size:
            return ([size], nil)
        case .sizeOrFill:
            return ([fillsWidth ? ".frame(maxWidth: .infinity, minHeight: \(number(frame.height)))" : size], nil)
        case .widthOrNone:
            return (fillsWidth ? [] : [width], nil)
        case .widthOrFill:
            return ([fillsWidth ? ".frame(maxWidth: .infinity)" : width], nil)
        case .alignedWidth:
            return ([".frame(width: \(number(frame.width)), alignment: .\(leaf.resolvedTextAlignment.rawValue))"], nil)
        case Recipe.Frame.Inferred.title:
            if centred, (leaf.textAlignment ?? .center) == .center {
                return ([".multilineTextAlignment(.center)"], ["    .frame(maxWidth: .infinity)"])
            }
            let alignment = leaf.textAlignment.map(\.rawValue) ?? "leading"
            return ([".frame(width: \(number(frame.width)), alignment: .\(alignment))"], nil)
        }
    }

    static func placement(of frame: CGRect, margin: CGFloat, fillsWidth: Bool, centered: Bool) -> [String] {
        if fillsWidth { return [] }
        if centered { return ["    .frame(maxWidth: .infinity)"] }
        let inset = frame.minX - margin
        return inset >= 1 ? ["    .padding(.leading, \(number(inset)))"] : []
    }

    static func positionedLeaf(_ element: Leaf) -> [String] {
        let frame = element.frame
        let lines = RecipePrinter.lines(element.kind.spec.recipe, for: element, at: .positioned, frames: positionedFrames(element))
        guard !lines.isEmpty else { return [] }
        return decorate(lines + finish(element) + turn(element) + ["    .offset(x: \(number(frame.minX)), y: \(number(frame.minY)))"],
                        node: element.node, typeNames: element.typeNames)
    }

    static func positionedFrames(_ leaf: Leaf) -> [String] {
        let frame = leaf.frame
        let size = "width: \(number(frame.width)), height: \(number(frame.height))"
        switch leaf.kind.spec.recipe.frame.positioned {
        case .none: return []
        case .size: return [".frame(\(size))"]
        case .alignedSize: return [".frame(\(size), alignment: .\(leaf.resolvedTextAlignment.rawValue))"]
        case .width: return [".frame(width: \(number(frame.width)))"]
        }
    }

    static func laidOutLeaf(_ element: Leaf, frames: [String]) -> [String] {
        let lines = RecipePrinter.lines(element.kind.spec.recipe, for: element, at: .laidOut, frames: frames)
        guard !lines.isEmpty else { return [] }
        return decorate(lines + finish(element) + turn(element), node: element.node, typeNames: element.typeNames)
    }

    static func turn(_ element: Leaf) -> [String] {
        element.resolvedRotation == 0 ? [] : ["    .rotationEffect(.degrees(\(number(CGFloat(element.resolvedRotation)))))"]
    }

    private static func finish(_ element: Leaf) -> [String] {
        var lines: [String] = []
        if element.hasBorder, element.resolvedBorderWidth > 0 {
            let shape = element.isCircular
                ? "Circle()"
                : element.isButton && element.cornerRadius == nil
                    ? "Capsule()"
                    : "RoundedRectangle(cornerRadius: \(number(element.hasCornerRadius ? element.resolvedCornerRadius : 0)))"
            lines += [
                "    .overlay {",
                "        \(shape)",
                "            .strokeBorder(\(color(element.resolvedBorderColor)), lineWidth: \(number(element.resolvedBorderWidth)))",
                "    }",
            ]
        }
        if element.hasShadow {
            lines.append("    .shadow(color: .black.opacity(0.18), radius: 10, y: 5)")
        }
        if element.resolvedOpacity < 1 {
            lines.append("    .opacity(\(number(element.resolvedOpacity)))")
        }
        lines += controlStateModifiers(element.node)
        return lines
    }

    static func assetName(_ name: String?) -> String? {
        guard let name else { return nil }
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }
        return words.isEmpty ? nil : words.joined(separator: "-")
    }
}
