import SwiftUI

struct SqueezePalette: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let at = model.squeezePaletteAt {
            let origin = clamped(at)
            palette
                .position(origin)
                .allowsHitTesting(true)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Pencil tools")
        }
    }

    private var palette: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                pick("Magic Pen", symbol: "pencil.tip.crop.circle", active: model.tool == .draw && model.drawsWithMagicPen, .magicPen)
                pick("Sketch", symbol: "pencil", active: model.tool == .draw && !model.drawsWithMagicPen, .sketch)
                pick("Select", symbol: "arrow.up.left", active: model.tool == .select, .select)
                pick("Hand", symbol: "hand.raised", active: model.tool == .hand, .hand)
            }
            HStack(spacing: 8) {
                ForEach(AppModel.squeezeColors, id: \.self) { color in
                    Button {
                        model.takeSqueezePick(.color(color))
                    } label: {
                        Circle()
                            .fill(color.color)
                            .frame(width: 22, height: 22)
                            .overlay {
                                Circle().strokeBorder(model.inkColor == color ? Theme.accent.color : Color.primary.opacity(0.15), lineWidth: 2)
                            }
                            .frame(width: 44, height: 44)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ink \(color.hex)")
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 18, style: .continuous))
    }

    private func pick(_ label: String, symbol: String, active: Bool, _ choice: AppModel.SqueezePick) -> some View {
        Button {
            model.takeSqueezePick(choice)
        } label: {
            ToolIcon(symbol: symbol, isActive: active)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func clamped(_ point: CGPoint) -> CGPoint {
        let size = model.canvasSize
        return CGPoint(
            x: min(max(point.x, 120), max(size.width - 120, 120)),
            y: min(max(point.y - 72, model.topBarBottom + 56), max(size.height - 80, model.topBarBottom + 56))
        )
    }
}

struct HoverToolPreview: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let point = model.hoverPoint, model.squeezePaletteAt == nil, model.pen.location == nil {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent.color)
                .padding(5)
                .background(.regularMaterial, in: .circle)
                .position(x: point.x + 16, y: point.y + 16)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var symbol: String {
        if model.hoveredHandle != nil { return "arrow.up.left.and.arrow.down.right" }
        switch model.tool {
        case .draw: return model.drawsWithMagicPen ? "pencil.tip.crop.circle" : "pencil"
        case .select: return model.hovered == nil ? "arrow.up.left" : "plus.square.on.square"
        case .hand: return "hand.raised"
        }
    }
}
