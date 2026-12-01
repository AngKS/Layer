import CoreGraphics

/// How a kind is drawn on the canvas and written as SwiftUI, as plain data (spec §3). The canvas (`RecipeView`) draws
/// each view type as Layer's stand-in and the printer (`RecipePrinter`) writes it as the native view, both reading the
/// node's values through `RecipeReading`, so the two agree by construction. What differs between the code writers is
/// data too: how the inferred and positioned writers frame it, and a condition on each modifier.
struct Recipe: Equatable, Sendable {
    var root: Step
    var frame: Frame

    /// Every property its values bind, and the conditions on its steps and modifiers read, its parts' too: for tests,
    /// and plan 4's agreement checks.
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

    /// A view and the modifiers written around it, in order.
    struct Step: Equatable, Sendable {
        var view: ViewType
        var modifiers: [Modified] = []
        /// Where a part is drawn and written at all: a list row's detail only when it has one. A root is always.
        var when: Condition = .always
    }

    /// A modifier, and where it is written.
    struct Modified: Equatable, Sendable {
        var modifier: Modifier
        var when: Condition = .always

        init(_ modifier: Modifier, when: Condition = .always) {
            self.modifier = modifier
            self.when = when
        }
    }

    enum ViewType: Equatable, Sendable {
        /// Title, body and text.
        case text(Value, fit: TextFit)
        /// A sticky note: its paper and its words.
        case note(Value)
        /// Symbol, image and avatar.
        case image(ImageSource)
        /// Its modifiers apply to its label.
        case button(label: Value, look: Value)
        case textField(prompt: Value)
        case toggle(isOn: Value, label: Value)
        case divider
        case progress(Value)
        case checkbox(isOn: Value)
        case radio(isOn: Value)
        case shape(kind: Value, filled: Value)
        /// A drawing, drawn when locked; never written.
        case ink
        /// A card's fill; its code is the container walk's.
        case panel(fill: Value)
        /// A group: nothing of its own.
        case empty
        /// A choice of `options`' words, `selection` the one chosen; labelled by `label`, else the kind's name.
        case picker(label: Value, options: Value, selection: Value, style: PickerForm)
        /// A number between two others, moved by `step` when there is one.
        case slider(value: Value, minimum: Value, maximum: Value, step: Value)
        /// Its label says its value: "Guests: 2".
        case stepper(label: Value, value: Value, minimum: Value, maximum: Value, step: Value)
        /// A label leading and its content, drawn as parts, trailing.
        case labeledContent(label: Value, content: [Step])
        /// A symbol and a title; a Text when the symbol is none.
        case label(title: Value, symbol: Value)
        /// Parts in a row, each drawn and written when its `when` holds.
        case hStack([Step], spacing: CGFloat)
        case spacer
        /// An SF Symbol set in text, sized by its font.
        case glyph(Value)
        /// Titled symbols in equal columns, `selection` the one chosen. Written as a row of items only when a writer is
        /// given one as a leaf: a screen's is its `TabView` (plan 4, Task 10).
        case tabBar(items: Value, selection: Value)

        /// The values it binds, in order, not its parts'.
        var values: [Value] {
            switch self {
            case .text(let value, _), .note(let value), .textField(let value), .progress(let value),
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
            case .hStack, .spacer: []
            }
        }

        /// The steps inside it, drawn and written as parts.
        var parts: [Step] {
            switch self {
            case .labeledContent(_, let content): content
            case .hStack(let steps, _): steps
            case .text, .note, .image, .button, .textField, .toggle, .divider, .progress, .checkbox, .radio, .shape, .ink,
                 .panel, .empty, .picker, .slider, .stepper, .label, .spacer, .glyph, .tabBar:
                []
            }
        }
    }

    /// How a picker shows its choices.
    enum PickerForm: Equatable, Sendable {
        case segmented, menu
    }

    enum ImageSource: Equatable, Sendable {
        case systemName(Value, fallback: String)
        /// Drawn from `picture`, else `placeholder`; written as the asset `name` gives, else `fallback`.
        case asset(name: Value, picture: Value, fallback: String, placeholder: Placeholder)
    }

    /// The SF Symbol drawn on an image with no picture, at `scale` of its shorter side.
    struct Placeholder: Equatable, Sendable {
        var symbol: String
        var scale: Double
    }

    /// How the canvas fits words to a frame it isn't laid out in. Laid out, words are whole and top-aligned.
    enum TextFit: Equatable, Sendable {
        /// One line that shrinks to fit, centred: a title.
        case oneShrinkingLine
        case centred
        /// From the top: a text.
        case top
    }

    enum Value: Equatable, Sendable {
        /// What the node holds, else its spec's default.
        case property(PropertyKey)
        /// The node's resolved style.
        case style(StyleInput)
        /// The node's own name; none when empty.
        case name
        case literal(PropertyValue)
        /// A colour by its role, as the system's hierarchy names it.
        case role(ColourRole)
    }

    /// Secondary and tertiary: words and marks less than the primary.
    enum ColourRole: Equatable, Sendable {
        case secondary, tertiary
    }

    enum StyleInput: Equatable, Sendable {
        case tint, fill, textColor, fontSize, fontWeight, textAlignment, cornerRadius
    }

    /// A modifier the code writes around a view (call 5).
    enum Modifier: Equatable, Sendable {
        case font(FontForm)
        /// A text colour value is written as the node's own colour; for a kind whose `textColour` is `.onFill`
        /// with none of its own, `.white` on a filled look and its tint otherwise.
        case foregroundStyle(Value)
        case multilineTextAlignment(Value)
        case tint(Value)
        /// `.padding(12)`, `.padding(.horizontal, 16)`.
        case padding(CGFloat, acrossOnly: Bool)
        /// In `.rect(cornerRadius:)`.
        case background(Value, cornerRadius: Value)
        /// `.circle` when the leaf is circular.
        case clipShape(cornerRadius: Value)
        case resizable, scaledToFit, scaledToFill, labelsHidden
        /// Where the writer's frame goes: one per recipe.
        case frame
        case lineLimit(Int)

        /// The values it binds, in order.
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
        /// Title, Title 2 or Large Title by the size drawn, in the kind's weight.
        case titleStyles
        /// `.subheadline` at 15, `.body` at 17.
        case textStyle(String, at: CGFloat)
        /// `.headline`, unless the node has its own size or weight.
        case usual(String)
    }

    /// Where a recipe is read: drawn, or written by one of the three code writers.
    enum Target: Hashable, Sendable {
        case canvas, inferred, positioned, laidOut
    }

    indirect enum Condition: Equatable, Sendable {
        case always
        /// Its resolved text alignment isn't leading.
        case notLeading
        /// The node has its own value, not its kind's.
        case hasOwn(StyleInput)
        /// Its resolved value isn't its kind's.
        case differsFromKind(StyleInput)
        case only(Set<Target>)
        case all([Condition])
        case any([Condition])
        /// It holds a value for the property that isn't empty.
        case has(PropertyKey)
        /// The property reads as this value.
        case equals(PropertyKey, PropertyValue)
    }

    /// How the inferred and positioned writers frame it. Laid out, `sizingFrames` frames it.
    struct Frame: Equatable, Sendable {
        var inferred: Inferred
        var positioned: Positioned

        enum Inferred: Equatable, Sendable {
            /// Nothing (toggle, sticky note).
            case none
            /// `.frame(width:height:)`.
            case size
            /// Filling: `.frame(maxWidth: .infinity, minHeight: h)`; else `.frame(width:height:)`.
            case sizeOrFill
            /// Filling: nothing; else `.frame(width:)`.
            case widthOrNone
            /// Filling: `.frame(maxWidth: .infinity)`; else `.frame(width:)`.
            case widthOrFill
            /// `.frame(width:, alignment: <resolved>)`.
            case alignedWidth
            /// Centred and centre-aligned: `.multilineTextAlignment(.center)` now and `.frame(maxWidth: .infinity)`
            /// after the finish; else `.frame(width:, alignment: <own, else leading>)`.
            case title
        }

        enum Positioned: Equatable, Sendable {
            case none
            /// `.frame(width:height:)`.
            case size
            /// `.frame(width:height:alignment: <resolved>)`.
            case alignedSize
            /// `.frame(width:)`.
            case width
        }

        /// Never written: ink, a card's panel and a group.
        static let unwritten = Frame(inferred: .none, positioned: .none)
    }
}

// MARK: - What several recipes share

extension Recipe.Modified {
    /// The node's own text colour, written only when it has one.
    static let ownTextColour = Recipe.Modified(.foregroundStyle(.style(.textColor)), when: .hasOwn(.textColor))
    /// Body text, written only when the node has its own size or weight: a control's words otherwise take the system's.
    static let ownTextStyle = Recipe.Modified(.font(.usual(".body")), when: .any([.hasOwn(.fontSize), .hasOwn(.fontWeight)]))
    /// Its tint, written only when it isn't its kind's.
    static let tintIfNotItsKinds = Recipe.Modified(.tint(.style(.tint)), when: .differsFromKind(.tint))
    static let frame = Recipe.Modified(.frame)
}
