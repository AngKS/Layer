import CoreGraphics

struct Recipe: Equatable, Sendable {
    var root: Step
    var frame: Frame

    var boundProperties: Set<PropertyKey> {
        var keys = Set<PropertyKey>()
        func bind(_ value: Value) {
            if case .property(let key) = value { keys.insert(key) }
        }
        func read(_ condition: Condition) {
            switch condition {
            case .has(let key), .equals(let key, _): keys.insert(key)
            case .all(let conditions), .any(let conditions): conditions.forEach(read)
            case .always, .notLeading, .hasOwn, .differsFromKind, .only: break
            }
        }
        func walk(_ step: Step) {
            step.view.values.forEach(bind)
            step.modifiers.flatMap(\.modifier.values).forEach(bind)
            read(step.when)
            step.modifiers.map(\.when).forEach(read)
            step.view.parts.forEach(walk)
        }
        walk(root)
        return keys
    }

    var imports: Set<String> {
        func walk(_ step: Step) -> Set<String> {
            step.view.parts.reduce(step.view.imports) { $0.union(walk($1)) }
        }
        return walk(root)
    }

    struct Step: Equatable, Sendable {
        var view: ViewType
        var modifiers: [Modified] = []
        var when: Condition = .always
    }

    struct Modified: Equatable, Sendable {
        var modifier: Modifier
        var when: Condition = .always

        init(_ modifier: Modifier, when: Condition = .always) {
            self.modifier = modifier
            self.when = when
        }
    }

    enum ViewType: Equatable, Sendable {
        case text(Value, fit: TextFit)
        case note(Value)
        case image(ImageSource)
        case button(label: Value, look: Value)
        case textField(prompt: Value, form: FieldForm)
        case toggle(isOn: Value, label: Value)
        case divider
        case progress(Value)
        case checkbox(isOn: Value)
        case radio(isOn: Value)
        case shape(kind: Value, filled: Value)
        case ink
        case panel(fill: Value)
        case empty
        case picker(label: Value, options: Value, selection: Value, style: PickerForm)
        case slider(value: Value, minimum: Value, maximum: Value, step: Value)
        case stepper(label: Value, value: Value, minimum: Value, maximum: Value, step: Value)
        case labeledContent(label: Value, content: [Step])
        case label(title: Value, symbol: Value)
        case hStack([Step], spacing: CGFloat)
        case spacer
        case glyph(Value)
        case tabBar(items: Value, selection: Value)
        case datePicker(label: Value, parts: Value)
        case chips(options: Value, selection: Value)
        case video

        var values: [Value] {
            switch self {
            case .text(let value, _), .note(let value), .textField(let value, _), .progress(let value),
                 .checkbox(let value), .radio(let value), .panel(let value):
                [value]
            case .image(.systemName(let name, _)): [name]
            case .image(.asset(let name, let picture, _, _)): [name, picture]
            case .button(let label, let look): [label, look]
            case .toggle(let isOn, let label): [isOn, label]
            case .shape(let kind, let filled): [kind, filled]
            case .divider, .ink, .empty: []
            case .picker(let label, let options, let selection, _): [label, options, selection]
            case .slider(let value, let minimum, let maximum, let step): [value, minimum, maximum, step]
            case .stepper(let label, let value, let minimum, let maximum, let step): [label, value, minimum, maximum, step]
            case .labeledContent(let label, _): [label]
            case .label(let title, let symbol): [title, symbol]
            case .glyph(let name): [name]
            case .tabBar(let items, let selection): [items, selection]
            case .datePicker(let label, let parts): [label, parts]
            case .chips(let options, let selection): [options, selection]
            case .video: []
            case .hStack, .spacer: []
            }
        }

        var imports: Set<String> {
            if case .video = self { ["AVKit"] } else { [] }
        }

        var parts: [Step] {
            switch self {
            case .labeledContent(_, let content): content
            case .hStack(let steps, _): steps
            case .text, .note, .image, .button, .textField, .toggle, .divider, .progress, .checkbox, .radio, .shape, .ink,
                 .panel, .empty, .picker, .slider, .stepper, .label, .spacer, .glyph, .tabBar, .datePicker, .chips, .video:
                []
            }
        }
    }

    enum PickerForm: Equatable, Sendable {
        case segmented, menu
    }

    enum FieldForm: Equatable, Sendable {
        case plain, secure, multiline, search
    }

    enum ImageSource: Equatable, Sendable {
        case systemName(Value, fallback: String)
        case asset(name: Value, picture: Value, fallback: String, placeholder: Placeholder)
    }

    struct Placeholder: Equatable, Sendable {
        var symbol: String
        var scale: Double
    }

    enum TextFit: Equatable, Sendable {
        case oneShrinkingLine
        case centred
        case top
    }

    enum Value: Equatable, Sendable {
        case property(PropertyKey)
        case style(StyleInput)
        case name
        case literal(PropertyValue)
        case role(ColourRole)
    }

    enum ColourRole: Equatable, Sendable {
        case secondary, tertiary
    }

    enum StyleInput: Equatable, Sendable {
        case tint, fill, textColor, fontSize, fontWeight, textAlignment, cornerRadius
    }

    enum Modifier: Equatable, Sendable {
        case font(FontForm)
        case foregroundStyle(Value)
        case multilineTextAlignment(Value)
        case tint(Value)
        case padding(CGFloat, acrossOnly: Bool)
        case background(Value, cornerRadius: Value)
        case clipShape(cornerRadius: Value)
        case resizable, scaledToFit, scaledToFill, labelsHidden
        case frame
        case lineLimit(Int)

        var values: [Value] {
            switch self {
            case .foregroundStyle(let value), .multilineTextAlignment(let value), .tint(let value),
                 .clipShape(let value):
                [value]
            case .background(let fill, let radius): [fill, radius]
            case .font, .padding, .resizable, .scaledToFit, .scaledToFill, .labelsHidden, .frame, .lineLimit: []
            }
        }
    }

    enum FontForm: Equatable, Sendable {
        case titleStyles
        case textStyle(String, at: CGFloat)
        case usual(String)
    }

    enum Target: Hashable, Sendable {
        case canvas, inferred, positioned, laidOut
    }

    indirect enum Condition: Equatable, Sendable {
        case always
        case notLeading
        case hasOwn(StyleInput)
        case differsFromKind(StyleInput)
        case only(Set<Target>)
        case all([Condition])
        case any([Condition])
        case has(PropertyKey)
        case equals(PropertyKey, PropertyValue)
    }

    struct Frame: Equatable, Sendable {
        var inferred: Inferred
        var positioned: Positioned

        enum Inferred: Equatable, Sendable {
            case none
            case size
            case sizeOrFill
            case widthOrNone
            case widthOrFill
            case alignedWidth
            case title
        }

        enum Positioned: Equatable, Sendable {
            case none
            case size
            case alignedSize
            case width
        }

        static let unwritten = Frame(inferred: .none, positioned: .none)
    }
}

extension Recipe.Modified {
    static let ownTextColour = Recipe.Modified(.foregroundStyle(.style(.textColor)), when: .hasOwn(.textColor))
    static let ownTextStyle = Recipe.Modified(.font(.usual(".body")), when: .any([.hasOwn(.fontSize), .hasOwn(.fontWeight)]))
    static let tintIfNotItsKinds = Recipe.Modified(.tint(.style(.tint)), when: .differsFromKind(.tint))
    static let frame = Recipe.Modified(.frame)
}
