import CoreGraphics

/// A kind's size when it is laid out and nothing else decides (spec §4). `NaturalSize` measures it.
enum NaturalSizing: Equatable, Sendable {
    /// Its words, measured at its font, wrapped to the width offered.
    case measuredText
    /// Its label measured on one line at its kind's own font size and weight (not the node's), plus `padding`
    /// across, at least `minimumWidth`; `height` tall.
    case labelPlus(padding: CGFloat, minimumWidth: CGFloat, height: CGFloat)
    /// The width offered, or `ideal` when none is; `height` tall.
    case widthOffered(ideal: CGFloat, height: CGFloat)
    case fixed(CGSize)
    /// Its own frame's size: ink.
    case asDrawn

    /// Whether its natural width is the width offered: measured text and `widthOffered`.
    var takesTheWidthOffered: Bool {
        switch self {
        case .measuredText, .widthOffered: true
        case .labelPlus, .fixed, .asDrawn: false
        }
    }
}

/// Which of the design's text sizes a kind is measured and drawn at, when the node has no size of its own.
enum DesignTextSize: Equatable, Sendable {
    case title, body, text

    func points(in sizes: DesignTokens.TextSizes) -> CGFloat {
        switch self {
        case .title: sizes.title
        case .body: sizes.body
        case .text: sizes.text
        }
    }
}
