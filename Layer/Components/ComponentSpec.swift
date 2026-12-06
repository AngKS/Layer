import CoreGraphics

struct ComponentSpec: Sendable {
    var name: String
    var symbol: String
    var promptName: String
    var writtenNames: [String]
    var sketchHint: String? = nil

    var exposure: Exposure = []
    var siriName: String? = nil
    var purposeNames: [String] = []
    var modelDescription: String? = nil
    var screenRule: String? = nil
    var sample: [PropertyKey: PropertyValue] = [:]

    var properties: [PropertySpec] = []

    var belongsOnScreens = true
    var isAskedForOnScreens = true

    var size: Size
    var looseSize = LooseSize.usual
    var minimumSize = CGSize(width: 32, height: 16)
    var hasFixedHeight = false
    var staysSquare = false

    var natural: NaturalSizing
    var keepsItsShape = false
    var wordsInset: CGFloat? = nil
    var designTextSize: DesignTextSize? = nil

    var runsAcross = false
    var keepsSketchedPosition = false
    var sketchFit = SketchFit.standard
    var fillsWrittenWidth = false
    var staysPinned = false

    var tint = Theme.accent
    var fontSize = FontSize.points(17)
    var fontWeight = FontWeightChoice.regular
    var textColour = TextColour.colour(Theme.inkTint)
    var cornerRadius = Radius.none
    var textAlignment = TextAlignmentChoice.leading
    var alignsWithItsContainer = false
    var hasEffects = true
    var traits: Traits = [.border]
    var marks: Marks? = nil

    var minimumFontSize: CGFloat? = nil
    var minimumHeight: CGFloat? = nil

    var library: LibraryEntry? = nil

    var a2ui: A2UIMapping? = nil

    var recipe: Recipe
}

extension ComponentSpec {
    var siriDisplayName: String { siriName ?? name }

    var placeholder: String {
        if case .text(let words)? = property(.text)?.placeholder { words } else { "" }
    }

    func property(_ key: PropertyKey) -> PropertySpec? {
        properties.first { $0.key == key }
    }

    var wordsKey: PropertyKey {
        properties.first { $0.outline == .words }?.key ?? .text
    }

    var hasWords: Bool {
        property(wordsKey) != nil
    }
}

extension ComponentSpec {
    struct Traits: OptionSet, Sendable {
        let rawValue: Int

        static let fill = Traits(rawValue: 1 << 0)
        static let cornerRadius = Traits(rawValue: 1 << 1)
        static let border = Traits(rawValue: 1 << 2)
        static let textAlignment = Traits(rawValue: 1 << 4)
    }

    enum Size: Sendable {
        case fixed(CGSize)
        case tallAsDrawn(width: CGFloat, height: ClosedRange<CGFloat>, step: CGFloat)
        case squareAsDrawn(side: ClosedRange<CGFloat>, step: CGFloat)

        func size(sketched sketch: CGRect) -> CGSize {
            func snapped(_ value: CGFloat, within range: ClosedRange<CGFloat>, to step: CGFloat) -> CGFloat {
                (min(max(value, range.lowerBound), range.upperBound) / step).rounded() * step
            }
            switch self {
            case .fixed(let size):
                return size
            case .tallAsDrawn(let width, let height, let step):
                return CGSize(width: width, height: snapped(sketch.height, within: height, to: step))
            case .squareAsDrawn(let side, let step):
                let side = snapped(sketch.width, within: side, to: step)
                return CGSize(width: side, height: side)
            }
        }
    }

    enum LooseSize: Sendable {
        case usual
        case squareAsDrawn(ClosedRange<CGFloat>)
        case wideAsDrawn(ClosedRange<CGFloat>)

        func size(from usual: CGSize, drawn: CGSize) -> CGSize {
            switch self {
            case .usual:
                return usual
            case .squareAsDrawn(let range):
                let side = min(max(max(drawn.width, drawn.height), range.lowerBound), range.upperBound).rounded()
                return CGSize(width: side, height: side)
            case .wideAsDrawn(let range):
                return CGSize(width: min(max(drawn.width, range.lowerBound), range.upperBound).rounded(), height: usual.height)
            }
        }
    }

    enum SketchFit: Sendable {
        case standard
        case words(sizedByHeight: Bool)
        case box(narrowest: CGFloat)
    }

    enum FontSize: Sendable {
        case points(CGFloat)
        case ofHeight(CGFloat)

        func points(in frame: CGRect) -> CGFloat {
            switch self {
            case .points(let points): points
            case .ofHeight(let fraction): frame.height * fraction
            }
        }
    }

    enum TextColour: Sendable {
        case colour(RGBColor)
        case onFill
    }

    enum Radius: Sendable {
        case none
        case points(CGFloat)
        case ofHeight(CGFloat)
        case ofShorterSide(CGFloat)

        func points(in frame: CGRect) -> CGFloat {
            switch self {
            case .none: 0
            case .points(let points): points
            case .ofHeight(let fraction): frame.height * fraction
            case .ofShorterSide(let fraction): min(frame.width, frame.height) * fraction
            }
        }
    }

    enum Marks: Sendable {
        case knob
        case mark
        case shading
    }
}
