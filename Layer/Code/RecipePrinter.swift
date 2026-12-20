import CoreGraphics
import Foundation

enum RecipePrinter {
    private typealias Generator = SwiftUICodeGenerator

    static func lines(_ recipe: Recipe, for leaf: SwiftUICodeGenerator.Leaf, at target: Recipe.Target,
                      frames: [String]) -> [String] {
        lines(of: recipe.root, for: leaf, reading: RecipeReading(node: leaf.node, tokens: leaf.tokens), at: target,
              frames: frames, isPart: false)
    }

    static func isTabBar(_ recipe: Recipe) -> Bool {
        if case .tabBar = recipe.root.view { true } else { false }
    }

    private static func lines(of step: Recipe.Step, for leaf: SwiftUICodeGenerator.Leaf, reading: RecipeReading,
                              at target: Recipe.Target, frames: [String], isPart: Bool) -> [String] {
        func modifiers(_ indent: String) -> [String] {
            step.modifiers
                .filter { reading.holds($0.when, at: target) }
                .flatMap { lines(of: $0.modifier, for: leaf, reading: reading, at: target, frames: frames, isPart: isPart) }
                .map { indent + $0 }
        }
        func parts(_ steps: [Recipe.Step]) -> [String] {
            steps.filter { reading.holds($0.when, at: target) }
                .flatMap { lines(of: $0, for: leaf, reading: reading, at: target, frames: frames, isPart: true) }
                .map { "    " + $0 }
        }
        let tint = paint(.style(.tint), of: leaf, reading: reading)
        let radius: String
        if leaf.node.style.cornerRadius == nil, let token = leaf.node.style.radiusToken {
            radius = "DesignTokens.\(token.codeName)"
        } else {
            radius = Generator.number(reading.points(.style(.cornerRadius)))
        }

        switch step.view {
        case .text(let words, _), .note(let words):
            return ["Text(\(Generator.literal(reading.text(words) ?? "")))"] + modifiers("    ")

        case .image(.asset(let name, _, let fallback, _)):
            return ["Image(\(Generator.literal(Generator.assetName(reading.text(name)) ?? fallback)))"] + modifiers("    ")

        case .image(.systemName(let name, let fallback)):
            return ["Image(systemName: \(Generator.literal(SystemSymbol.resolve(reading.text(name) ?? fallback))))"]
                + modifiers("    ")

        case .button(let label, let look):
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

        case .textField(let prompt, let form):
            let words = Generator.literal(reading.text(prompt) ?? "")
            let shape = form == .search && !reading.isOwn(.cornerRadius) ? ".capsule" : ".rect(cornerRadius: \(radius))"
            let background = ["    .background(Color(.secondarySystemBackground), in: \(shape))"]
            switch form {
            case .plain:
                return ["TextField(\(words), text: .constant(\"\"))"] + modifiers("    ") + background
            case .secure:
                return ["SecureField(\(words), text: .constant(\"\"))"] + modifiers("    ") + background
            case .multiline:
                return ["TextField(\(words), text: .constant(\"\"), axis: .vertical)", "    .lineLimit(4, reservesSpace: true)"]
                    + modifiers("    ") + background
            case .search:
                return ["HStack {", "    Image(systemName: \"magnifyingglass\")", "        .foregroundStyle(.secondary)",
                        "    TextField(\(words), text: .constant(\"\"))", "}"] + modifiers("    ") + background
            }

        case .toggle(let isOn, let label):
            return ["Toggle(\(Generator.literal(reading.text(label) ?? "")), isOn: .constant(\(reading.bool(isOn))))"]
                + modifiers("    ")

        case .divider:
            return ["Divider()"] + modifiers("    ")

        case .progress(let value):
            return ["ProgressView(value: \((reading.number(value) * 100).rounded() / 100))"] + modifiers("    ")

        case .checkbox(let isOn), .radio(let isOn):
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
            return []

        case .picker(let label, let options, let selection, let style):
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
            return ["Label(\(words), systemImage: \(Generator.literal(SystemSymbol.resolve(symbol))))"] + modifiers("    ")

        case .hStack(let steps, let spacing):
            return ["HStack(spacing: \(Generator.number(spacing))) {"] + parts(steps) + ["}"] + modifiers("    ")

        case .spacer:
            return ["Spacer()"] + modifiers("    ")

        case .glyph(let name):
            return ["Image(systemName: \(Generator.literal(SystemSymbol.resolve(reading.text(name) ?? ""))))"] + modifiers("    ")

        case .tabBar(let items, let selection):
            let chosen = reading.index(selection, in: items)
            let columns = reading.items(items).enumerated().flatMap { index, item in [
                "    VStack(spacing: 2) {",
                "        Image(systemName: \(Generator.literal(SystemSymbol.resolve(item.symbol))))",
                "        Text(\(Generator.literal(item.title)))",
                "            .font(.caption2)",
                "    }",
                "        .frame(maxWidth: .infinity)",
                "        .foregroundStyle(\(index == chosen ? ".tint" : ".secondary"))",
            ]
            }
            return ["HStack(spacing: 0) {"] + columns + ["}"] + modifiers("    ")

        case .datePicker(let label, let parts):
            let shown = DateParts(reading.text(parts)).components.map { "." + $0 }.joined(separator: ", ")
            return ["DatePicker(\(Generator.literal(reading.text(label) ?? "")), selection: .constant(Date()), "
                + "displayedComponents: [\(shown)])"] + modifiers("    ")

        case .chips(let options, let selection):
            let chosen = reading.index(selection, in: options)
            let chips = reading.texts(options).enumerated().flatMap { index, words in
                ["        Button(\(Generator.literal(words))) {}"]
                    + (index == chosen ? ["            .buttonStyle(.borderedProminent)"]
                        : ["            .buttonStyle(.bordered)", "            .tint(.secondary)"])
            }
            return ["ScrollView(.horizontal, showsIndicators: false) {", "    HStack(spacing: 8) {"] + chips
                + ["    }", "        .buttonBorderShape(.capsule)", "}"] + modifiers("    ")

        case .video:
            return ["VideoPlayer(player: nil)"] + modifiers("    ")
        }
    }

    private static func decimal(_ number: Double) -> String {
        let words = NumberWords.words(number)
        return words.contains(".") ? words : words + ".0"
    }

    private static func bounds(_ range: ClosedRange<Double>) -> String {
        "\(NumberWords.words(range.lowerBound))...\(NumberWords.words(range.upperBound))"
    }

    static func sizesItself(_ recipe: Recipe, across: Bool) -> Bool {
        switch recipe.root.view {
        case .text, .toggle, .divider, .progress: true
        case .textField, .picker, .slider, .stepper, .labeledContent, .hStack, .datePicker, .chips: across
        case .note, .image, .button, .checkbox, .radio, .shape, .ink, .panel, .empty, .label, .spacer, .glyph, .tabBar, .video: false
        }
    }

    static func isWords(_ recipe: Recipe) -> Bool {
        switch recipe.root.view {
        case .text, .note: true
        case .image, .button, .textField, .toggle, .divider, .progress, .checkbox, .radio, .shape, .ink, .panel, .empty,
             .picker, .slider, .stepper, .labeledContent, .label, .hStack, .spacer, .glyph, .tabBar, .datePicker, .chips, .video:
            false
        }
    }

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
            return [".tint(\(paint(value, of: leaf, reading: reading)))"]
        case .padding(let amount, let acrossOnly):
            return [acrossOnly ? ".padding(.horizontal, \(Generator.number(amount)))" : ".padding(\(Generator.number(amount)))"]
        case .background(let fill, let radius):
            return [".background(\(paint(fill, of: leaf, reading: reading)), in: .rect(cornerRadius: \(Generator.number(reading.points(radius)))))"]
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

    private static func paint(_ value: Recipe.Value, of leaf: SwiftUICodeGenerator.Leaf, reading: RecipeReading) -> String {
        if case .role(let role) = value { return role == .secondary ? ".secondary" : ".tertiary" }
        if case .style(.tint) = value, leaf.node.style.tint == nil {
            if let token = leaf.node.style.tintToken { return "DesignTokens.\(token.codeName)" }
            if let surface = leaf.node.style.surfaceToken { return "DesignTokens.\(surface.codeName)" }
        }
        if case .style(.fill) = value, leaf.node.style.tint == nil {
            if let token = leaf.node.style.tintToken { return "DesignTokens.\(token.codeName)" }
            if let surface = leaf.node.style.surfaceToken { return "DesignTokens.\(surface.codeName)" }
        }
        guard case .style(.textColor) = value, !reading.isOwn(.textColor) else {
            if case .style(.textColor) = value, leaf.node.style.textColor == nil, let token = leaf.node.style.textColorToken {
                return "DesignTokens.\(token.codeName)"
            }
            return Generator.color(reading.colour(value))
        }
        if case .onFill = leaf.kind.spec.textColour {
            return leaf.resolvedButtonLook == .filled ? ".white" : paint(.style(.tint), of: leaf, reading: reading)
        }
        return Generator.color(reading.colour(value))
    }

    private enum TextStyleSize {
        static let largeTitle = ElementLayout.largeTitleSize
        static let title: CGFloat = 28
        static let title2 = ElementLayout.titleTwoSize
    }

    private static func font(_ form: Recipe.FontForm, of leaf: SwiftUICodeGenerator.Leaf, at target: Recipe.Target) -> String {
        if leaf.node.style.fontSize == nil, let textStyle = leaf.node.style.textStyle {
            let weight = leaf.resolvedFontWeight
            return weight == leaf.kind.spec.fontWeight ? ".\(textStyle.fontName)" : ".\(textStyle.fontName).weight(.\(weight.rawValue))"
        }
        let size = leaf.resolvedFontSize
        let weight = leaf.resolvedFontWeight
        let ownsNone = leaf.fontSize == nil && leaf.fontWeight == nil && leaf.node.style.textStyle == nil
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

    private static func systemFont(size: CGFloat, weight: FontWeightChoice) -> String {
        weight == .regular
            ? ".system(size: \(Generator.number(size)))"
            : ".system(size: \(Generator.number(size)), weight: .\(weight.rawValue))"
    }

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
