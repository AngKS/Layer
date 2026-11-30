import CoreGraphics
import Foundation

// Each leaf's view: its kind's recipe, printed by `RecipePrinter`, with the border, shadow, opacity
// and turn any leaf can have round it. Its frame is split off the view (F15): today's reading-order
// inference and Exact positions write the frame they always wrote, as the recipe's `Frame` says,
// and a child of a row, column, grid or overlay writes the frame its sizing asks for instead.

extension SwiftUICodeGenerator {
    /// A leaf as its code reads it: the node, the frame it is written at, and its turn, in the
    /// space its code places it in, with the design's tokens. Its look is the node's, as the canvas
    /// draws it (`LayerNode+Look.swift`); what is its own decides what the code says of it.
    struct Leaf {
        var node: LayerNode
        var frame: CGRect
        /// From 0 up to 360, nil when upright, as an element keeps it.
        var rotation: Double?
        /// The design's, for text with no size of its own.
        var tokens: DesignTokens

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
        /// Whether its recipe's root is a button: outlined, with no radius of its own, as a capsule.
        var isButton: Bool {
            if case .button = kind.spec.recipe.root.view { true } else { false }
        }
    }

    // MARK: Today's inference

    /// A leaf as today's reading-order inference writes it: its recipe at the width it has, or
    /// across the content when it is as wide as that, then placed where it sits: centred, or
    /// inset from `margin`.
    static func inferredLeaf(_ element: Leaf, margin: CGFloat, contentWidth: CGFloat, screenWidth: CGFloat) -> [String] {
        let frame = element.frame
        let fillsWidth = frame.width >= contentWidth - 1
        let centered = ElementLayout.isCentered(frame, in: screenWidth)
        let (frames, tail) = inferredFrames(element, fillsWidth: fillsWidth, centred: centered)
        let lines = RecipePrinter.lines(element.kind.spec.recipe, for: element, at: .inferred, frames: frames)
        // Ink is a note about the design, not part of the interface, and containers are written
        // by the walk: neither reaches here.
        guard !lines.isEmpty else { return [] }
        // An element is finished before it is placed, so that its border goes round it, as on
        // the canvas, rather than round the width it is centred in or the padding that insets
        // it. A turned one is turned in between, so its border and shadow turn with it.
        return lines + finish(element) + turn(element)
            + (tail ?? placement(of: frame, margin: margin, fillsWidth: fillsWidth, centered: centered))
    }

    /// The frames today's inference writes a leaf with, as its recipe's `Frame.Inferred` says,
    /// unindented, and the placement that follows its finish when it isn't `placement(of:…)`'s:
    /// a title centred across the screen is stretched across it there.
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
            // The frame form, not the kind: a title's words centred across the screen.
            if centred && (leaf.textAlignment ?? .center) == .center {
                // Stretched across the screen as it is placed: finished, and turned, before that.
                return ([".multilineTextAlignment(.center)"], ["    .frame(maxWidth: .infinity)"])
            }
            let alignment = leaf.textAlignment.map { $0.rawValue } ?? "leading"
            return ([".frame(width: \(number(frame.width)), alignment: .\(alignment))"], nil)
        }
    }

    /// Today's placement of a view the inference writes at its own width: none when it is as
    /// wide as the content, across the content when it is centred, else inset from `margin`.
    static func placement(of frame: CGRect, margin: CGFloat, fillsWidth: Bool, centered: Bool) -> [String] {
        if fillsWidth { return [] }
        if centered { return ["    .frame(maxWidth: .infinity)"] }
        let inset = frame.minX - margin
        return inset >= 1 ? ["    .padding(.leading, \(number(inset)))"] : []
    }

    // MARK: Exact positions

    /// A leaf at its place on the screen, as Exact positions has always written it.
    static func positionedLeaf(_ element: Leaf) -> [String] {
        let frame = element.frame
        let lines = RecipePrinter.lines(element.kind.spec.recipe, for: element, at: .positioned, frames: positionedFrames(element))
        guard !lines.isEmpty else { return [] }
        return lines + finish(element) + turn(element) + ["    .offset(x: \(number(frame.minX)), y: \(number(frame.minY)))"]
    }

    /// The frames Exact positions writes a leaf with, as its recipe's `Frame.Positioned` says, unindented.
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

    // MARK: In a row, column, grid or overlay

    /// A leaf in a laid-out container: its recipe, with `frames` (the frame its sizing asks for,
    /// unindented) where the recipe's frame goes. Text is drawn in the semantic font its size
    /// stands for (call 13).
    static func laidOutLeaf(_ element: Leaf, frames: [String]) -> [String] {
        let lines = RecipePrinter.lines(element.kind.spec.recipe, for: element, at: .laidOut, frames: frames)
        guard !lines.isEmpty else { return [] }
        return lines + finish(element) + turn(element)
    }

    /// The turn of a leaf, clockwise, about its centre: nothing when it is upright.
    static func turn(_ element: Leaf) -> [String] {
        element.resolvedRotation == 0 ? [] : ["    .rotationEffect(.degrees(\(number(CGFloat(element.resolvedRotation)))))"]
    }

    /// The border, shadow and opacity that any leaf can have.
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
        return lines
    }

    /// A layer's name as an asset catalogue name: "Hero Photo" becomes `hero-photo`.
    static func assetName(_ name: String?) -> String? {
        guard let name else { return nil }
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }
        return words.isEmpty ? nil : words.joined(separator: "-")
    }
}
