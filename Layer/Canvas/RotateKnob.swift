import SwiftUI

struct RotateKnob: View {
    @Environment(AppModel.self) private var model
    let drags: CanvasDrags
    @State private var turn: Turn?
    @State private var owner = CanvasDrags.Owner()
    @GestureState private var isDragging = false

    private struct Turn {
        var pivot: CGPoint
        var angle: Double
        var total: Double
        var isOwn: Bool
    }

    private static let space = "RotateKnob"

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let knob = model.knobViewPoint, let canvas = model.selectionShape, !model.isAdjusting || model.isTurning {
                let shape = model.viewport.viewShape(for: canvas)
                let half = shape.rect.height / 2
                Path { path in
                    path.move(to: CGPoint(x: shape.centre.x + shape.down.dx * half, y: shape.centre.y + shape.down.dy * half))
                    path.addLine(to: knob)
                }
                .stroke(Theme.accent.color, lineWidth: 1.5)
                .allowsHitTesting(false)

                Circle()
                    .fill(Theme.chrome)
                    .overlay { Circle().strokeBorder(Theme.accent.color, lineWidth: 1.5) }
                    .frame(width: 13, height: 13)
                    .frame(width: AppModel.knobTarget, height: AppModel.knobTarget)
                    .contentShape(Circle())
                    .accessibilityElement()
                    .accessibilityLabel("Rotate")
                    .accessibilityIdentifier("Rotate")
                    .position(knob)
                    .simultaneousGesture(SpatialTapGesture(count: 2, coordinateSpace: .named(Self.space)).onEnded { value in
                        if Self.touchArea(of: knob).contains(value.location) { model.resetSelectionTurn() }
                    })
                    .gesture(drag(from: knob))
                    .onStillTouch(in: Self.space) { point in
                        let area = Self.touchArea(of: knob)
                        if !area.contains(point) { model.handleTapped(at: point, on: area) }
                    }
                    .onDisappear { finish() }

                if model.isTurning, let degrees = model.selectionTurn {
                    let side: CGFloat = knob.x > shape.centre.x + 1 ? 1 : -1
                    readout(degrees)
                        .position(x: knob.x + side * AppModel.knobTarget, y: knob.y)
                }
            }
        }
        .coordinateSpace(.named(Self.space))
        .onChange(of: isDragging) { _, isDragging in
            if !isDragging {
                drags.cancel(owner, model: model)
                finish()
            }
        }
        .onChange(of: model.isTurning) { _, isTurning in
            if !isTurning { turn?.isOwn = false }
        }
    }

    private static func touchArea(of knob: CGPoint) -> TurnedRect {
        let reach = AppModel.knobTarget / 2
        return TurnedRect(rect: CGRect(x: knob.x - reach, y: knob.y - reach, width: reach * 2, height: reach * 2), degrees: 0)
    }

    private func drag(from knob: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.space))
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                if turn == nil {
                    if drags.movesElement(under: value.startLocation, besides: Self.touchArea(of: knob), by: value.translation,
                                          owner: owner, model: model) { return }
                    guard let canvas = model.selectionShape else { return }
                    let pivot = model.viewport.viewShape(for: canvas).centre
                    let angle = Self.direction(of: value.startLocation, from: pivot)
                    turn = Turn(pivot: pivot, angle: angle, total: 0, isOwn: model.beginTurn())
                }
                guard var current = turn, current.isOwn else { return }
                let angle = Self.direction(of: value.location, from: current.pivot)
                current.total += Rotation.shortestTurn(from: current.angle, to: angle)
                current.angle = angle
                turn = current
                model.turnSelection(by: current.total, snaps: true)
            }
            .onEnded { value in
                if !drags.dropsElement(under: value.startLocation, owner: owner, model: model) { finish() }
            }
    }

    private func finish() {
        guard let finished = turn else { return }
        turn = nil
        if finished.isOwn { model.endTurn() }
    }

    private static func direction(of point: CGPoint, from pivot: CGPoint) -> Double {
        atan2(point.y - pivot.y, point.x - pivot.x) * 180 / .pi
    }

    private func readout(_ degrees: Double) -> some View {
        Text("\(Int(Rotation.normalized(degrees.rounded())))°")
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Theme.accent.color, in: .capsule)
            .fixedSize()
            .allowsHitTesting(false)
    }
}
