import CoreGraphics
import Foundation

struct LayerNode: Identifiable, Equatable, Sendable, Codable {
    var id = UUID()
    var kind: ElementKind
    var children: [LayerNode] = []
    var unreadChildren: [UnreadChild] = []
    var layout: Layout?
    var padding = Padding()
    var width = Sizing(.fixed)
    var height = Sizing(.fixed)
    var frame = CGRect.zero
    var rotation: Double?
    var scale: CGFloat?
    var pin: Pin?
    var content = Content()
    var style = Style()
    var name: String?
    var isLocked = false
    var isHidden = false
    var accessibility: Accessibility?
    var sketch: SketchIntent?
    var source: Source?
    var interaction: LayerInteraction?
    var controlState = ControlState.normal
    var instance: ComponentInstance?
    var unknownKeys = UnknownKeys()
    var unknownPartKeys: [String: UnknownKeys] = [:]

    init(kind: ElementKind) {
        self.kind = kind
    }

    var isContainer: Bool { kind == .group || kind == .card }

    var resolvedLayout: Layout { layout ?? .free }

    var scrolls: Bool {
        if case .stack(let stack) = resolvedLayout { stack.scrolls } else { false }
    }
}

extension LayerNode {
    enum Pin: String, Sendable, Codable, CaseIterable { case bottom }

    enum Layout: Equatable, Sendable, Codable {
        case free
        case stack(Stack)
        case grid(Grid)
        case overlay(Alignment)
    }

    struct Stack: Equatable, Sendable, Codable {
        var axis: Axis {
            didSet { if axis == .vertical { scrolls = false } }
        }
        var spacing: CGFloat
        var alignment: CrossAlignment
        var justify: Justify
        var scrolls: Bool {
            didSet { if axis == .vertical { scrolls = false } }
        }

        static let scrollingFillShare: CGFloat = 0.62

        init(axis: Axis, spacing: CGFloat = 0, alignment: CrossAlignment = .start, justify: Justify = .start,
             scrolls: Bool = false) {
            self.axis = axis
            self.spacing = spacing
            self.alignment = alignment
            self.justify = justify
            self.scrolls = axis == .horizontal && scrolls
        }
    }

    enum Axis: String, Sendable, Codable { case horizontal, vertical }
    enum CrossAlignment: String, Sendable, Codable { case start, center, end, fill }
    enum Justify: String, Sendable, Codable { case start, center, end, spaceBetween, spaceAround, spaceEvenly }

    struct Grid: Equatable, Sendable, Codable {
        var columns: Int
        var columnSpacing: CGFloat = 0
        var rowSpacing: CGFloat = 0
        var alignment = Alignment()
    }

    enum Edge3: String, Sendable, Codable { case start, center, end }

    struct Alignment: Equatable, Sendable, Codable {
        var horizontal = Edge3.center
        var vertical = Edge3.center
    }

    struct Padding: Equatable, Sendable, Codable {
        var top: CGFloat = 0
        var leading: CGFloat = 0
        var bottom: CGFloat = 0
        var trailing: CGFloat = 0

        init() {}

        init(all: CGFloat) {
            self.init(top: all, leading: all, bottom: all, trailing: all)
        }

        init(top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat) {
            (self.top, self.leading, self.bottom, self.trailing) = (top, leading, bottom, trailing)
        }
    }

    struct Sizing: Equatable, Sendable, Codable {
        enum Mode: Equatable, Sendable {
            case fit
            case fill(weight: CGFloat)
            case fixed
        }

        var mode: Mode
        var minimum: CGFloat?
        var maximum: CGFloat?

        init(_ mode: Mode, minimum: CGFloat? = nil, maximum: CGFloat? = nil) {
            self.mode = mode
            self.minimum = minimum
            self.maximum = maximum
        }
    }

    struct Content: Equatable, Sendable {
        var text = ""
        var symbol: String?
        var shape: ShapeKind?
        var imageID: UUID?
        var isOn = true
        var value: Double?
        var buttonLook: ButtonLook?
        var ink: Data?
        var others: [PropertyKey: PropertyValue] = [:]
    }

    struct Style: Equatable, Sendable, Codable {
        var tint: RGBColor?
        var fontSize: CGFloat?
        var fontWeight: FontWeightChoice?
        var textColor: RGBColor?
        var textAlignment: TextAlignmentChoice?
        var cornerRadius: CGFloat?
        var opacity: Double?
        var borderColor: RGBColor?
        var borderWidth: CGFloat?
        var hasShadow = false
        var tintToken: ColorToken?
        var textColorToken: ColorToken?
        var borderColorToken: ColorToken?
        var surfaceToken: SurfaceToken?
        var spacingToken: SpacingToken?
        var radiusToken: RadiusToken?
        var textStyle: TextStyleName?
    }

    struct Accessibility: Equatable, Sendable, Codable {
        var label: String?
        var hint: String?
    }

    enum DecidedBy: String, Sendable, Codable { case rules, handwriting, model, asked, structure }
    enum PlacementIntent: String, Sendable, Codable { case fixed, leading, trailing, centered, proportional }

    struct SketchIntent: Equatable, Sendable, Codable {
        var originalBounds: CGRect
        var normalizedBounds: CGRect
        var confidence: Double
        var decidedBy: DecidedBy
        var placement: PlacementIntent
        var structureDeclined = false
    }

    enum Origin: String, Sendable, Codable { case user, sketch, generated, imported, template }

    struct Source: Equatable, Sendable, Codable {
        var origin: Origin
        var key: String?
    }

    struct UnreadChild: Equatable, Sendable {
        var index: Int
        var raw: JSONValue
    }
}

extension LayerNode {
    var transformToParent: CGAffineTransform {
        let halfWidth = frame.size.width / 2, halfHeight = frame.size.height / 2
        let degrees = rotation.flatMap { $0.isFinite ? $0 : nil } ?? 0
        return CGAffineTransform(translationX: -halfWidth, y: -halfHeight)
            .concatenating(CGAffineTransform(rotationAngle: degrees * .pi / 180))
            .concatenating(CGAffineTransform(translationX: frame.origin.x + halfWidth, y: frame.origin.y + halfHeight))
    }
}
