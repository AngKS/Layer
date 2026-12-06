import SwiftUI

struct RotateKnob: View {
    @Environment(AppModel.self) private var model
    @State private var turn: Turn?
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
                    .onTapGesture(count: 2) { model.resetSelectionTurn() }
                    .gesture(drag)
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
            if !isDragging { finish() }
        }
        .onChange(of: model.isTurning) { _, isTurning in
            if !isTurning { turn?.isOwn = false }
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.space))
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                if turn == nil {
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
            .onEnded { _ in finish() }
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
