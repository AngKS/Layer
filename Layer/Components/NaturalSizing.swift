import CoreGraphics

enum NaturalSizing: Equatable, Sendable {
    case measuredText
    case labelPlus(padding: CGFloat, minimumWidth: CGFloat, height: CGFloat)
    case widthOffered(ideal: CGFloat, height: CGFloat)
    case fixed(CGSize)
    case asDrawn

    var takesTheWidthOffered: Bool {
        switch self {
        case .measuredText, .widthOffered: true
        case .labelPlus, .fixed, .asDrawn: false
        }
    }

    var measuresItsWords: Bool {
        switch self {
        case .measuredText, .labelPlus: true
        case .widthOffered, .fixed, .asDrawn: false
        }
    }
}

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
