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
    @Environment(ImageLibrary.self) private var images

    init(step: Recipe.Step, reading: RecipeReading, isLaidOut: Bool) {
        self.step = step
        self.reading = reading
        self.isLaidOut = isLaidOut
    }

    var body: some View {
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
        }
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

    /// Its words in its font and text colour.
    private func label(_ words: Recipe.Value) -> some View {
        Text(reading.text(words) ?? "")
            .font(.system(size: reading.points(.style(.fontSize)), weight: reading.weight(.style(.fontWeight)).fontWeight))
            .foregroundStyle(reading.colour(.style(.textColor)).color)
    }
}
