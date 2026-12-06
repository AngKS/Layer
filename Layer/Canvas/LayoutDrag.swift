import SwiftUI

struct LayoutDrag: View {
    @Environment(AppModel.self) private var model
    let drags: CanvasDrags

    private static let lineWidth: CGFloat = 2

    var body: some View {
        let viewport = model.viewport
        ZStack(alignment: .topLeading) {
            if let lift = drags.lift, let placed = model.store.placed(lift.ref) {
                let frame = lift.start.offsetBy(dx: lift.translation.width, dy: lift.translation.height)
                let shape = viewport.viewShape(for: TurnedRect(rect: placed.placement.canvasRect(for: frame), degrees: placed.degrees))
                let scale = placed.placement.scale * viewport.scale
                NodeView(node: placed.node, isLaidOut: placed.isLaidOut, tokens: model.store.tree.settings.tokens)
                    .equatable()
                    .frame(width: frame.width, height: frame.height)
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: frame.width * scale, height: frame.height * scale, alignment: .topLeading)
                    .rotationEffect(.degrees(shape.degrees))
                    .opacity(0.7)
                    .position(shape.centre)
            }
            if case .insert(_, _, let line)? = drags.dropTarget, !line.rect.isEmpty {
                let shape = viewport.viewShape(for: line)
                let isUpright = shape.rect.height >= shape.rect.width
                Capsule()
                    .fill(Theme.accent.color)
                    .frame(width: isUpright ? Self.lineWidth : shape.rect.width, height: isUpright ? shape.rect.height : Self.lineWidth)
                    .rotationEffect(.degrees(shape.degrees))
                    .position(shape.centre)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
