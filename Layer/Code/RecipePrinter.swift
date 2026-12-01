import CoreGraphics
import Foundation

/// Writes a recipe as SwiftUI source: each view type as the native view Layer exports, and each modifier whose
/// condition holds at `target`, with `frames` (unindented) where the recipe's `.frame` is. Nothing for `ink`, `panel`
/// and `empty`. Never given `.canvas`. It switches over `Recipe.ViewType` and `Recipe.Modifier` with no `default`, so a
/// new case doesn't compile until it is written (spec §3).
///
/// What a recipe binds is read through `RecipeReading`, as the canvas reads it; what depends on where the leaf is
/// written (its frame, whether it is round) is read from the `Leaf`. Border, shadow, opacity and turn are the
/// writers' (`SwiftUICodeGenerator.finish`, `turn`), around what this writes.
enum RecipePrinter {
    private typealias Generator = SwiftUICodeGenerator

    static func lines(_ recipe: Recipe, for leaf: SwiftUICodeGenerator.Leaf, at target: Recipe.Target,
                      frames: [String]) -> [String] {
        lines(of: recipe.root, for: leaf, reading: RecipeReading(node: leaf.node, tokens: leaf.tokens), at: target,
              frames: frames, isPart: false)
    }

    /// Whether `recipe`'s root is a tab bar, which a screen's writer writes as its `TabView`.
    static func isTabBar(_ recipe: Recipe) -> Bool {
        if case .tabBar = recipe.root.view { true } else { false }
    }

    /// One step's lines: its view, then its modifiers whose condition holds, indented under it. A step's parts whose
    /// `when` holds are written inside it, each the same way.
    private static func lines(of step: Recipe.Step, for leaf: SwiftUICodeGenerator.Leaf, reading: RecipeReading,
                              at target: Recipe.Target, frames: [String], isPart: Bool) -> [String] {
        /// The modifiers whose condition holds here, each line indented by `indent`.
        func modifiers(_ indent: String) -> [String] {
            step.modifiers
                .filter { reading.holds($0.when, at: target) }
                .flatMap { lines(of: $0.modifier, for: leaf, reading: reading, at: target, frames: frames, isPart: isPart) }
                .map { indent + $0 }
        }
        /// The parts whose `when` holds, indented by four.
        func parts(_ steps: [Recipe.Step]) -> [String] {
            steps.filter { reading.holds($0.when, at: target) }
                .flatMap { lines(of: $0, for: leaf, reading: reading, at: target, frames: frames, isPart: true) }
                .map { "    " + $0 }
        }
        let tint = Generator.color(reading.colour(.style(.tint)))
        let radius = Generator.number(reading.points(.style(.cornerRadius)))

        switch step.view {
        case .text(let words, _), .note(let words):
            return ["Text(\(Generator.literal(reading.text(words) ?? "")))"] + modifiers("    ")

        case .image(.asset(let name, _, let fallback, _)):
            return ["Image(\(Generator.literal(Generator.assetName(reading.text(name)) ?? fallback)))"] + modifiers("    ")

        case .image(.systemName(let name, let fallback)):
            return ["Image(systemName: \(Generator.literal(SystemSymbol.resolve(reading.text(name) ?? fallback))))"]
                + modifiers("    ")

        case .button(let label, let look):
            // Its modifiers are its label's; its look is drawn round the label.
            var lines = ["Button {", "} label: {", "    Text(\(Generator.literal(reading.text(label) ?? "")))"] + modifiers("        ")
            switch ButtonLook(rawValue: reading.text(look) ?? "") ?? .filled {
            case .filled:
                let shape = reading.isOwn(.cornerRadius) ? ".rect(cornerRadius: \(radius))" : ".capsule"
                lines.append("        .background(\(tint), in: \(shape))")
            case .bordered:
                let shape = reading.isOwn(.cornerRadius) ? "RoundedRectangle(cornerRadius: \(radius))" : "Capsule()"
                lines += ["        .overlay {", "            \(shape)", "                .strokeBorder(\(tint), lineWidth: 1.5)", "        }"]
            case .plain:
                break
            }
            return lines + ["}"]

        case .textField(let prompt):
            // On its rounded background.
            return ["TextField(\(Generator.literal(reading.text(prompt) ?? "")), text: .constant(\"\"))"] + modifiers("    ")
                + ["    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: \(radius)))"]

        case .toggle(let isOn, let label):
            return ["Toggle(\(Generator.literal(reading.text(label) ?? "")), isOn: .constant(\(reading.bool(isOn))))"]
                + modifiers("    ")

        case .divider:
            return ["Divider()"] + modifiers("    ")

        case .progress(let value):
            // To the hundredth, which `number` would round away.
            return ["ProgressView(value: \((reading.number(value) * 100).rounded() / 100))"] + modifiers("    ")

        case .checkbox(let isOn), .radio(let isOn):
            // Drawn with the symbols iOS uses for them, in its colour when on.
            let on = reading.bool(isOn)
            let symbol = switch (step.view, on) {
            case (.checkbox, true): "checkmark.square.fill"
            case (.checkbox, false): "square"
            case (_, true): "largecircle.fill.circle"
            case (_, false): "circle"
            }
            return ["Image(systemName: \(Generator.literal(symbol)))"] + modifiers("    ")
                + ["    .foregroundStyle(\(on ? tint : ".secondary"))"]

        case .shape(let kind, let filled):
            return shape(reading.shape(kind), filled: reading.bool(filled), in: leaf.frame, paint: tint, radius: radius)
                + modifiers("    ")

        case .ink, .panel, .empty:
            // Ink is a note about the design, not part of the interface, and a card's or group's code is the
            // container walk's.
            return []

        case .picker(let label, let options, let selection, let style):
            // A tagged Text per word, the chosen one by its tag.
            let words = reading.texts(options)
            let title = reading.text(label) ?? leaf.kind.spec.name
            let chosen = reading.index(selection, in: options)
            return ["Picker(\(Generator.literal(title)), selection: .constant(\(chosen))) {"]
                + words.enumerated().map { "    Text(\(Generator.literal($0.element))).tag(\($0.offset))" }
                + ["}", "    .pickerStyle(.\(style == .segmented ? "segmented" : "menu"))"] + modifiers("    ")

        case .slider(let value, let minimum, let maximum, let step):
            let range = reading.range(minimum, maximum)
            let amount = min(max(reading.number(value), range.lowerBound), range.upperBound)
            let stepped = reading.step(step).map { ", step: \(NumberWords.words($0))" } ?? ""
            // A decimal point, so the value is a Double whatever the bounds are.
            return ["Slider(value: .constant(\(decimal(amount))), in: \(bounds(range))\(stepped))"] + modifiers("    ")

        case .stepper(let label, let value, let minimum, let maximum, let step):
            let range = reading.range(minimum, maximum)
            let amount = min(max(reading.number(value), range.lowerBound), range.upperBound)
            let every = reading.step(step) ?? 1
            let whole = [amount, range.lowerBound, range.upperBound, every].allSatisfy { $0 == $0.rounded() }
            let stepped = every == 1 ? "" : ", step: \(NumberWords.words(every))"
            let title = reading.labelWithValue(label, value, within: range)
            return ["Stepper(\(Generator.literal(title)), value: .constant(\(whole ? NumberWords.words(amount) : decimal(amount))), "
                + "in: \(bounds(range))\(stepped))"] + modifiers("    ")

        case .labeledContent(let label, let content):
            return ["LabeledContent(\(Generator.literal(reading.text(label) ?? ""))) {"] + parts(content) + ["}"]
                + modifiers("    ")

        case .label(let title, let symbol):
            let words = Generator.literal(reading.text(title) ?? "")
            guard let symbol = reading.symbol(symbol) else { return ["Text(\(words))"] + modifiers("    ") }
            // As the canvas draws it: a loose or unknown name as the symbol `SystemSymbol` finds for it.
            return ["Label(\(words), systemImage: \(Generator.literal(SystemSymbol.resolve(symbol))))"] + modifiers("    ")

        case .hStack(let steps, let spacing):
            return ["HStack(spacing: \(Generator.number(spacing))) {"] + parts(steps) + ["}"] + modifiers("    ")

        case .spacer:
            return ["Spacer()"] + modifiers("    ")

        case .glyph(let name):
            // As the canvas draws it, a name SF Symbols doesn't have as the symbol `SystemSymbol` finds for it.
            return ["Image(systemName: \(Generator.literal(SystemSymbol.resolve(reading.text(name) ?? ""))))"] + modifiers("    ")

        case .tabBar(let items, let selection):
            // Only when a writer is given one as a leaf; a screen's is its `TabView`.
            let chosen = reading.index(selection, in: items)
            let columns = reading.items(items).enumerated().flatMap { index, item in [
                "    VStack(spacing: 2) {",
                "        Image(systemName: \(Generator.literal(SystemSymbol.resolve(item.symbol))))",
                "        Text(\(Generator.literal(item.title)))",
                "            .font(.caption2)",
                "    }",
                "        .frame(maxWidth: .infinity)",
                "        .foregroundStyle(\(index == chosen ? ".tint" : ".secondary"))",
            ] }
            return ["HStack(spacing: 0) {"] + columns + ["}"] + modifiers("    ")
        }
    }

    /// A number with a decimal point: "30.0", "0.25".
    private static func decimal(_ number: Double) -> String {
        let words = NumberWords.words(number)
        return words.contains(".") ? words : words + ".0"
    }

    /// `lo...hi`.
    private static func bounds(_ range: ClosedRange<Double>) -> String {
        "\(NumberWords.words(range.lowerBound))...\(NumberWords.words(range.upperBound))"
    }

    /// Whether SwiftUI's view for `recipe` takes, by itself, the length the engine gives one that fits: text and a
    /// toggle both ways, a divider and a progress bar, and a text field, picker, slider, stepper and labeled content
    /// across.
    static func sizesItself(_ recipe: Recipe, across: Bool) -> Bool {
        switch recipe.root.view {
        case .text, .toggle, .divider, .progress: true
        case .textField, .picker, .slider, .stepper, .labeledContent, .hStack: across
        case .note, .image, .button, .checkbox, .radio, .shape, .ink, .panel, .empty, .label, .spacer, .glyph, .tabBar: false
        }
    }

    /// Whether its view is words placed by their alignment: `text` and `note`.
    static func isWords(_ recipe: Recipe) -> Bool {
        switch recipe.root.view {
        case .text, .note: true
        case .image, .button, .textField, .toggle, .divider, .progress, .checkbox, .radio, .shape, .ink, .panel, .empty,
             .picker, .slider, .stepper, .labeledContent, .label, .hStack, .spacer, .glyph, .tabBar:
            false
        }
    }

    // MARK: Modifiers

    /// One modifier's lines, unindented: `frames` for `.frame`. A part's text style is written as its style.
    private static func lines(of modifier: Recipe.Modifier, for leaf: SwiftUICodeGenerator.Leaf, reading: RecipeReading,
                              at target: Recipe.Target, frames: [String], isPart: Bool) -> [String] {
        switch modifier {
        case .font(.textStyle(let style, _)) where isPart:
            return [".font(\(style))"]
        case .font(.usual(let usual)) where isPart:
            return [".font(\(usual))"]
        case .font(let form):
            return [".font(\(font(form, of: leaf, at: target)))"]
        case .foregroundStyle(let value):
            return [".foregroundStyle(\(paint(value, of: leaf, reading: reading)))"]
        case .multilineTextAlignment(let value):
            return [".multilineTextAlignment(.\(reading.alignment(value).rawValue))"]
        case .tint(let value):
            return [".tint(\(Generator.color(reading.colour(value))))"]
        case .padding(let amount, let acrossOnly):
            return [acrossOnly ? ".padding(.horizontal, \(Generator.number(amount)))" : ".padding(\(Generator.number(amount)))"]
        case .background(let fill, let radius):
            return [".background(\(Generator.color(reading.colour(fill))), in: .rect(cornerRadius: \(Generator.number(reading.points(radius)))))"]
        case .clipShape(let radius):
            return [".clipShape(\(leaf.isCircular ? ".circle" : ".rect(cornerRadius: \(Generator.number(reading.points(radius))))"))"]
        case .resizable:
            return [".resizable()"]
        case .scaledToFit:
            return [".scaledToFit()"]
        case .scaledToFill:
            return [".scaledToFill()"]
        case .labelsHidden:
            return [".labelsHidden()"]
        case .frame:
            return frames
        case .lineLimit(let lines):
            return [".lineLimit(\(lines))"]
        }
    }

    /// A colour as `foregroundStyle` writes it. A text colour is the node's own; with none, a kind whose text is
    /// `.onFill` is `.white` on a filled look and its tint otherwise, and any other kind its kind's colour.
    private static func paint(_ value: Recipe.Value, of leaf: SwiftUICodeGenerator.Leaf, reading: RecipeReading) -> String {
        if case .role(let role) = value { return role == .secondary ? ".secondary" : ".tertiary" }
        guard case .style(.textColor) = value, !reading.isOwn(.textColor) else {
            return Generator.color(reading.colour(value))
        }
        if case .onFill = leaf.kind.spec.textColour {
            return leaf.resolvedButtonLook == .filled ? ".white" : Generator.color(reading.colour(.style(.tint)))
        }
        return Generator.color(reading.colour(value))
    }

    // MARK: Fonts

    /// The sizes SwiftUI draws its text styles at, at the standard Dynamic Type size: text drawn at one of them, in its
    /// kind's weight, is written in that style, and text at any other size at its size, so that canvas and code agree
    /// whatever a design's own text sizes are (final review B-I2). Layer's standard tokens give text these sizes (Title
    /// 28, Subheadline 15 for a body, Body 17 for text), and so does the Magic Pen (Title 2 at 22, Large Title at 34).
    private enum TextStyleSize {
        static let largeTitle = ElementLayout.largeTitleSize
        static let title: CGFloat = 28
        static let title2 = ElementLayout.titleTwoSize
    }

    /// The font modifier's argument.
    /// - `.titleStyles`: by the size it is drawn at, whatever the design's title size, in every writer: with a title's
    ///   weight, Title at 28, Title 2 at 22 and Large Title at 34; otherwise its size and weight.
    /// - `.textStyle`: laid out, the style when it is drawn at the style's size in its kind's weight; otherwise only
    ///   while it has no size or weight of its own and is drawn at the style's size, as Layer's standard tokens draw
    ///   it. Else its size and weight, as it is measured and drawn.
    /// - `.usual`: its kind's usual font unless the leaf has its own size or weight.
    private static func font(_ form: Recipe.FontForm, of leaf: SwiftUICodeGenerator.Leaf, at target: Recipe.Target) -> String {
        let size = leaf.resolvedFontSize
        let weight = leaf.resolvedFontWeight
        let ownsNone = leaf.fontSize == nil && leaf.fontWeight == nil
        switch form {
        case .titleStyles:
            if weight == leaf.kind.spec.fontWeight {
                switch size {
                case TextStyleSize.title: return ".title.bold()"
                case TextStyleSize.title2: return ".title2.bold()"
                case TextStyleSize.largeTitle: return ".largeTitle.bold()"
                default: break
                }
            }
        case .textStyle(let style, let styleSize):
            let drawnInStyle = target == .laidOut ? weight == leaf.kind.spec.fontWeight : ownsNone
            if drawnInStyle, size == styleSize { return style }
        case .usual(let usual):
            if ownsNone { return usual }
        }
        return systemFont(size: size, weight: weight)
    }

    /// The system font at a size, with its weight where it isn't regular.
    private static func systemFont(size: CGFloat, weight: FontWeightChoice) -> String {
        weight == .regular
            ? ".system(size: \(Generator.number(size)))"
            : ".system(size: \(Generator.number(size)), weight: .\(weight.rawValue))"
    }

    // MARK: Shapes

    /// A shape, filled or outlined in `paint`, without its frame. SwiftUI's own shapes where there is one; otherwise its
    /// outline as a path, at the leaf's size.
    private static func shape(_ kind: ShapeKind, filled: Bool, in frame: CGRect, paint: String, radius: String) -> [String] {
        let width = Generator.number(ShapeKind.outlineWidth)
        let builtIn: String? = switch kind {
        case .rectangle: "Rectangle()"
        case .roundedRectangle: "RoundedRectangle(cornerRadius: \(radius), style: .continuous)"
        case .ellipse: "Ellipse()"
        case .capsule: "Capsule()"
        default: nil
        }
        if let builtIn {
            return [builtIn, filled ? "    .fill(\(paint))" : "    .strokeBorder(\(paint), lineWidth: \(width))"]
        }
        // Outlined, the path is drawn inside the frame as the canvas draws it.
        let inset = filled ? 0 : ShapeKind.outlineWidth / 2
        let size = CGSize(width: frame.width - inset * 2, height: frame.height - inset * 2)
        let points = (kind.polygon(in: size) ?? []).map {
            "CGPoint(x: \(Generator.number($0.x + inset)), y: \(Generator.number($0.y + inset)))"
        }
        return [
            "Path { path in",
            "    path.addLines([\(points.joined(separator: ", "))])",
            "    path.closeSubpath()",
            "}",
            filled ? ".fill(\(paint))" : ".stroke(\(paint), style: StrokeStyle(lineWidth: \(width), lineJoin: .round))",
        ].map { $0.hasPrefix(".") ? "    " + $0 : $0 }
    }
}
