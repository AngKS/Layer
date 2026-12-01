import SwiftUI

/// A leaf's recipe drawn on the canvas, filling the frame it is given: each view type as Layer's stand-in, in the
/// node's resolved look (call 5). Read when the node's view is built, never per frame. It switches over
/// `Recipe.ViewType` with no `default`, so a new view type doesn't compile until it is drawn.
///
/// The modifiers are what the code writes around a view; the canvas draws each view type from its arguments and the
/// node's look, read through `reading` as the printer reads it. Border, shadow and opacity are `ElementView`'s.
struct RecipeView: View {
    let step: Recipe.Step
    let reading: RecipeReading
    /// Its parent lays it out: text is drawn whole and top-aligned, never shrunk (My call 18).
    let isLaidOut: Bool
    /// A step inside another (plan 4): drawn at its own size, not filling the node's frame.
    let isPart: Bool
    @Environment(ImageLibrary.self) private var images

    init(step: Recipe.Step, reading: RecipeReading, isLaidOut: Bool, isPart: Bool = false) {
        self.step = step
        self.reading = reading
        self.isLaidOut = isLaidOut
        self.isPart = isPart
    }

    var body: some View {
        if isPart { part } else { whole }
    }

    /// A part, at its own size, in the font, colour and line limit its modifiers give (plan 4, call 11). A control as a
    /// part is drawn as a whole one is, at its own size.
    @ViewBuilder private var part: some View {
        switch step.view {
        case .text(let words, _):
            styled(Text(reading.text(words) ?? ""))
        case .label(let title, let symbol):
            styled(labelPart(title: title, symbol: symbol))
        case .glyph(let name):
            styled(glyphPart(name))
        case .spacer:
            Spacer(minLength: 0)
        default:
            whole
        }
    }

    /// The step filling the frame it is given, from the node's resolved look.
    @ViewBuilder private var whole: some View {
        let radius = reading.points(.style(.cornerRadius))
        let tint = reading.colour(.style(.tint)).color
        let frame = reading.node.frame
        switch step.view {
        case .text(let words, let fit):
            let fit = ElementView.textFit(fit, isLaidOut: isLaidOut)
            label(words)
                .lineLimit(fit.lineLimit)
                .minimumScaleFactor(fit.shrinks ? 0.4 : 1)
                .multilineTextAlignment(textAlignment)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment(horizontal: alignment.horizontal, vertical: fit.vertical))

        case .image(.asset(_, let picture, _, let placeholder)):
            if let picture = images.image(reading.image(picture)) {
                Color.clear
                    .overlay { Image(uiImage: picture).resizable().scaledToFill() }
                    .clipShape(.rect(cornerRadius: radius, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.imageTop, Theme.imageBottom], startPoint: .top, endPoint: .bottom))
                    .overlay {
                        Image(systemName: placeholder.symbol)
                            .font(.system(size: min(frame.width, frame.height) * placeholder.scale, weight: .medium))
                            .foregroundStyle(.white)
                    }
            }

        case .image(.systemName(let name, let fallback)):
            Image(systemName: SystemSymbol.resolve(reading.text(name) ?? fallback))
                .resizable()
                .scaledToFit()
                .foregroundStyle(tint)

        case .button(let words, let look):
            let shape = RoundedRectangle(cornerRadius: radius)
            Group {
                switch ButtonLook(rawValue: reading.text(look) ?? "") ?? .filled {
                case .filled: shape.fill(tint)
                case .bordered: shape.strokeBorder(tint, lineWidth: 1.5)
                case .plain: Color.clear
                }
            }
            .overlay {
                label(words)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 16)
            }

        case .textField(let prompt):
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Theme.fieldFill)
                .overlay(alignment: alignment) {
                    label(prompt)
                        .lineLimit(1)
                        .padding(.horizontal, 16)
                }

        case .divider:
            Rectangle()
                .fill(Theme.dividerLine)

        case .shape(let kind, let filled):
            ShapeElementView(kind: reading.shape(kind), color: tint, isFilled: reading.bool(filled), cornerRadius: radius)

        case .note(let words):
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(tint)
                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
                .overlay(alignment: alignment) {
                    label(words)
                        .multilineTextAlignment(textAlignment)
                        .padding(12)
                }

        case .checkbox(let isOn):
            let on = reading.bool(isOn)
            let side = min(frame.width, frame.height)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(on ? tint : .clear)
                .strokeBorder(on ? tint : Theme.controlOutline, lineWidth: max(1.5, side * 0.08))
                .overlay {
                    if on {
                        Image(systemName: "checkmark")
                            .font(.system(size: side * 0.55, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }

        case .radio(let isOn):
            let on = reading.bool(isOn)
            let side = min(frame.width, frame.height)
            Circle()
                .strokeBorder(on ? tint : Theme.controlOutline, lineWidth: max(1.5, side * 0.08))
                .overlay {
                    if on {
                        Circle()
                            .fill(tint)
                            .padding(side * 0.25)
                    }
                }

        case .progress(let value):
            let fraction = reading.number(value)
            Capsule()
                .fill(Theme.dividerLine)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(tint)
                            .frame(width: proxy.size.width * CGFloat(fraction))
                    }
                }
                .clipShape(.capsule)

        case .ink:
            // A drawing that can be drawn on is on the ink canvas, where PencilKit draws
            // it. Locked, it is off that canvas, out of the eraser's reach, and drawn here.
            if reading.node.isLocked { InkPicture(ink: reading.node.content.ink) }

        case .panel(let fill):
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(reading.colour(fill).color)

        case .empty:
            // A group draws nothing of its own: `NodeView` draws what it holds.
            EmptyView()

        case .toggle(let isOn, _):
            // Drawn rather than a live `Toggle`, so that it scales with its frame. Its label is written, not drawn.
            let on = reading.bool(isOn)
            Capsule()
                .fill(on ? tint : Theme.dividerLine)
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle()
                        .fill(.white)
                        .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                        .padding(frame.height * 0.07)
                }

        case .picker(_, let options, let selection, .segmented):
            SegmentedStandIn(words: reading.texts(options), chosen: reading.index(selection, in: options))

        case .picker(_, let options, let selection, .menu):
            // The chosen option and the menu's chevrons, in its tint, trailing.
            let words = reading.texts(options)
            let size = reading.points(.style(.fontSize))
            HStack(spacing: 4) {
                Text(words.isEmpty ? "" : words[reading.index(selection, in: options)])
                    .font(.system(size: size))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: size * 0.75, weight: .semibold))
            }
            .foregroundStyle(tint)
            .frame(maxWidth: isPart ? nil : .infinity, maxHeight: isPart ? nil : .infinity, alignment: .trailing)

        case .slider(let value, let minimum, let maximum, _):
            let range = reading.range(minimum, maximum)
            let amount = min(max(reading.number(value), range.lowerBound), range.upperBound)
            let span = range.upperBound - range.lowerBound
            SliderStandIn(share: span > 0 ? (amount - range.lowerBound) / span : 0, tint: tint)

        case .stepper(let label, let value, let minimum, let maximum, _):
            let range = reading.range(minimum, maximum)
            HStack(spacing: 0) {
                self.text(reading.labelWithValue(label, value, within: range))
                Spacer(minLength: 8)
                StepperStandIn(height: min(frame.height, 32))
            }
            .frame(maxWidth: isPart ? nil : .infinity, maxHeight: isPart ? nil : .infinity)

        case .labeledContent(let label, let content):
            HStack(spacing: 0) {
                self.text(reading.text(label) ?? "")
                Spacer(minLength: 8)
                parts(content)
            }
            .frame(maxWidth: isPart ? nil : .infinity, maxHeight: isPart ? nil : .infinity)

        case .hStack(let steps, let spacing):
            HStack(spacing: spacing) {
                parts(steps)
            }
            .frame(maxWidth: isPart ? nil : .infinity, maxHeight: isPart ? nil : .infinity)

        case .tabBar(let items, let selection):
            TabBarStandIn(items: reading.items(items), chosen: reading.index(selection, in: items), tint: tint)

        case .label(let title, let symbol):
            styled(labelPart(title: title, symbol: symbol))

        case .glyph(let name):
            styled(glyphPart(name))

        case .spacer:
            Spacer(minLength: 0)
        }
    }

    /// The steps whose `when` holds on the canvas, each as a part.
    private func parts(_ steps: [Recipe.Step]) -> some View {
        let shown = steps.filter { reading.holds($0.when, at: .canvas) }
        return ForEach(shown.indices, id: \.self) { index in
            RecipeView(step: shown[index], reading: reading, isLaidOut: isLaidOut, isPart: true)
        }
    }

    /// A symbol, as `SystemSymbol.resolve` draws it, then its title, 8 apart.
    private func labelPart(title: Recipe.Value, symbol: Recipe.Value) -> some View {
        HStack(spacing: 8) {
            if let symbol = reading.symbol(symbol) {
                Image(systemName: SystemSymbol.resolve(symbol))
            }
            Text(reading.text(title) ?? "")
        }
    }

    private func glyphPart(_ name: Recipe.Value) -> some View {
        Image(systemName: SystemSymbol.resolve(reading.text(name) ?? ""))
    }

    /// The modifiers of this step whose condition holds on the canvas.
    private var shownModifiers: [Recipe.Modifier] {
        step.modifiers.filter { reading.holds($0.when, at: .canvas) }.map(\.modifier)
    }

    /// In a part's font, colour and line limit: its own where its modifiers give one, else the node's font and text
    /// colour, on one line.
    private func styled(_ view: some View) -> some View {
        var font = Font.system(size: reading.points(.style(.fontSize)), weight: reading.weight(.style(.fontWeight)).fontWeight)
        var colour = reading.colour(.style(.textColor)).color
        var lines = 1
        for modifier in shownModifiers {
            switch modifier {
            case .font(.textStyle(_, let size)): font = .system(size: size)
            case .foregroundStyle(let value): colour = reading.colour(value).color
            case .lineLimit(let limit): lines = limit
            default: break
            }
        }
        return view.font(font).foregroundStyle(colour).lineLimit(lines)
    }

    private var alignment: Alignment {
        switch reading.alignment(.style(.textAlignment)) {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    private var textAlignment: TextAlignment {
        switch reading.alignment(.style(.textAlignment)) {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    /// Words leading a control: in the node's font and text colour, on one line that shrinks to 0.6.
    private func text(_ words: String) -> some View {
        Text(words)
            .font(.system(size: reading.points(.style(.fontSize)), weight: reading.weight(.style(.fontWeight)).fontWeight))
            .foregroundStyle(reading.colour(.style(.textColor)).color)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    /// Its words in its font and text colour.
    private func label(_ words: Recipe.Value) -> some View {
        Text(reading.text(words) ?? "")
            .font(.system(size: reading.points(.style(.fontSize)), weight: reading.weight(.style(.fontWeight)).fontWeight))
            .foregroundStyle(reading.colour(.style(.textColor)).color)
    }
}

// MARK: - Plan 4's stand-ins

/// A segmented picker: a rounded track in `Theme.segmentTrack`, equal segments, the chosen one a white pill inset 2 with a
/// shadow, each word 13 pt in `Theme.inkTint`, the chosen one semibold, on one line that shrinks to 0.6.
private struct SegmentedStandIn: View {
    let words: [String]
    let chosen: Int

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let radius = max(min(9, size.height / 2), 0)
            let width = words.isEmpty ? 0 : size.width / CGFloat(words.count)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Theme.segmentTrack)
                if words.indices.contains(chosen) {
                    RoundedRectangle(cornerRadius: max(radius - 2, 0), style: .continuous)
                        .fill(.white)
                        .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                        .frame(width: max(width - 4, 0), height: max(size.height - 4, 0))
                        .offset(x: width * CGFloat(chosen) + 2, y: 2)
                }
                HStack(spacing: 0) {
                    ForEach(words.indices, id: \.self) { index in
                        Text(words[index])
                            .font(.system(size: 13, weight: index == chosen ? .semibold : .regular))
                            .foregroundStyle(Theme.inkTint.color)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .padding(.horizontal, 4)
                            .frame(width: width, height: size.height)
                    }
                }
            }
        }
    }
}

/// A slider: a track 4 tall in `Theme.dividerLine`, tinted from its start to the knob's middle, and a white knob as
/// tall as it is, up to 28, with the toggle knob's shadow. The knob's middle is `share` of the way between its two ends.
private struct SliderStandIn: View {
    let share: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let knob = max(min(size.height, 28), 0)
            let middle = knob / 2 + CGFloat(min(max(share, 0), 1)) * max(size.width - knob, 0)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.dividerLine)
                    .frame(width: size.width, height: min(4, size.height))
                Capsule()
                    .fill(tint)
                    .frame(width: max(min(middle, size.width), 0), height: min(4, size.height))
                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                    .frame(width: knob, height: knob)
                    .offset(x: middle - knob / 2)
            }
            .frame(width: size.width, height: size.height)
        }
    }
}

/// A stepper's buttons: a capsule 94 wide in `Theme.segmentTrack`, a line in `Theme.controlOutline` at its middle half
/// as tall, and a minus and a plus, 15 pt medium in `Theme.inkTint`, in the middle of each half.
private struct StepperStandIn: View {
    let height: CGFloat

    var body: some View {
        let height = max(height, 0)
        Capsule()
            .fill(Theme.segmentTrack)
            .overlay(alignment: .leading) {
                // From the middle, so a whole point of it falls on the middle's pixel.
                Rectangle()
                    .fill(Theme.controlOutline)
                    .frame(width: 1, height: height / 2)
                    .offset(x: 47)
            }
            .overlay {
                HStack(spacing: 0) {
                    Image(systemName: "minus").frame(maxWidth: .infinity)
                    Image(systemName: "plus").frame(maxWidth: .infinity)
                }
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.inkTint.color)
            }
            .frame(width: 94, height: height)
    }
}

/// A tab bar: a rounded rectangle of radius half its height in `Theme.panel`, outlined in `Theme.dividerLine`, with a
/// shadow; equal columns, each its symbol at 0.36 of the height over its title at 10 pt, both medium, 2 apart; the chosen
/// one in the tint and the others in `Theme.label`, each title on one line that shrinks to 0.6.
private struct TabBarStandIn: View {
    let items: [PropertyItem]
    let chosen: Int
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            let height = max(proxy.size.height, 0)
            ZStack {
                RoundedRectangle(cornerRadius: height / 2, style: .continuous)
                    .fill(Theme.panel)
                    .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
                RoundedRectangle(cornerRadius: height / 2, style: .continuous)
                    .strokeBorder(Theme.dividerLine, lineWidth: 1)
                HStack(spacing: 0) {
                    ForEach(items.indices, id: \.self) { index in
                        VStack(spacing: 2) {
                            Image(systemName: SystemSymbol.resolve(items[index].symbol))
                                .font(.system(size: height * 0.36, weight: .medium))
                            Text(items[index].title)
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                        .foregroundStyle(index == chosen ? tint : Theme.label)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }
}
