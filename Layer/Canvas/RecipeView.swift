import SwiftUI

struct RecipeView: View {
    let step: Recipe.Step
    let reading: RecipeReading
    let isLaidOut: Bool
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

        case .textField(let prompt, .multiline):
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Theme.fieldFill)
                .overlay(alignment: Alignment(horizontal: alignment.horizontal, vertical: .top)) {
                    label(prompt)
                        .lineLimit(1)
                        .padding(12)
                }

        case .textField(let prompt, .search):
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Theme.fieldFill)
                .overlay(alignment: .leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: reading.points(.style(.fontSize)), weight: .medium))
                            .foregroundStyle(reading.colour(.style(.textColor)).color)
                        label(prompt)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                }

        case .textField(let prompt, _):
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
            if reading.node.isLocked { InkPicture(ink: reading.node.content.ink) }

        case .panel(let fill):
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(reading.colour(fill).color)

        case .empty:
            EmptyView()

        case .toggle(let isOn, _):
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

        case .datePicker(let label, let parts):
            HStack(spacing: 6) {
                self.text(reading.text(label) ?? "")
                Spacer(minLength: 8)
                ForEach(DateParts(reading.text(parts)).sample, id: \.self) { words in
                    Text(words)
                        .font(.system(size: reading.points(.style(.fontSize))))
                        .foregroundStyle(Theme.inkTint.color)
                        .lineLimit(1)
                        .padding(.horizontal, 11)
                        .frame(height: max(min(frame.height, 34), 0))
                        .background(Theme.segmentTrack, in: .capsule)
                }
            }
            .frame(maxWidth: isPart ? nil : .infinity, maxHeight: isPart ? nil : .infinity)

        case .video:
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Theme.videoPanel)
                .overlay {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: max(min(frame.width, frame.height) * 0.28, 1)))
                        .foregroundStyle(.white.opacity(0.9))
                }

        case .chips(let options, let selection):
            ChipsStandIn(words: reading.texts(options), chosen: reading.index(selection, in: options), tint: tint,
                         size: reading.points(.style(.fontSize)))

        case .label(let title, let symbol):
            styled(labelPart(title: title, symbol: symbol))

        case .glyph(let name):
            styled(glyphPart(name))

        case .spacer:
            Spacer(minLength: 0)
        }
    }

    private func parts(_ steps: [Recipe.Step]) -> some View {
        let shown = steps.filter { reading.holds($0.when, at: .canvas) }
        return ForEach(shown.indices, id: \.self) { index in
            RecipeView(step: shown[index], reading: reading, isLaidOut: isLaidOut, isPart: true)
        }
    }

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

    private var shownModifiers: [Recipe.Modifier] {
        step.modifiers.filter { reading.holds($0.when, at: .canvas) }.map(\.modifier)
    }

    private var canvasFont: Font {
        let weight = reading.weight(.style(.fontWeight)).fontWeight
        if reading.node.usesDynamicType, let style = reading.node.style.textStyle {
            return Font.system(style.swiftUI, weight: weight)
        }
        return .system(size: reading.points(.style(.fontSize)), weight: weight)
    }

    private func styled(_ view: some View) -> some View {
        var font = canvasFont
        var colour = reading.colour(.style(.textColor)).color
        var lines = 1
        for modifier in shownModifiers {
            switch modifier {
            case .font(.textStyle(_, let size)):
                if !reading.node.usesDynamicType { font = .system(size: size) }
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

    private func text(_ words: String) -> some View {
        Text(words)
            .font(canvasFont)
            .foregroundStyle(reading.colour(.style(.textColor)).color)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private func label(_ words: Recipe.Value) -> some View {
        Text(reading.text(words) ?? "")
            .font(canvasFont)
            .foregroundStyle(reading.colour(.style(.textColor)).color)
    }
}

private extension TextStyleName {
    var swiftUI: Font.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .body: .body
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption
        case .caption2: .caption2
        }
    }
}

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

private struct StepperStandIn: View {
    let height: CGFloat

    var body: some View {
        let height = max(height, 0)
        Capsule()
            .fill(Theme.segmentTrack)
            .overlay(alignment: .leading) {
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

private struct ChipsStandIn: View {
    let words: [String]
    let chosen: Int
    let tint: Color
    let size: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let height = max(proxy.size.height, 0)
            HStack(spacing: 8) {
                ForEach(words.indices, id: \.self) { index in
                    Text(words[index])
                        .font(.system(size: size, weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(index == chosen ? Color.white : Theme.inkTint.color)
                        .padding(.horizontal, 14)
                        .frame(height: height)
                        .background(index == chosen ? tint : Theme.segmentTrack, in: .capsule)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .frame(width: proxy.size.width, height: height, alignment: .leading)
            .clipped()
        }
    }
}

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
