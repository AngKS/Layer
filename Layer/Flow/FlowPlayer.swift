import SwiftUI

struct FlowPlayer: View {
    let tree: TreeContent
    @Binding var session: PreviewPlay.Session
    let onExit: () -> Void
    @State private var settledStep: Int?
    @State private var held: CGFloat?
    @State private var drag: Drag?
    @State private var awaitsDirection = false
    @State private var toggleCount = 0
    @State private var exitRequests = 0
    @State private var showsExit = false

    private enum Drag {
        case scroll(PreviewPlay.ScrollArea, from: CGFloat)
        case carry(Axis, before: PreviewPlay.Session)
        case flick(Axis, to: PreviewPlay.Session)
    }

    var body: some View {
        GeometryReader { proxy in
            let room = proxy.size
            ZStack {
                FlowStageView(tree: tree, session: session, isSettled: isSettled, held: held) { settledStep = session.stepCount }
                    .id(session.stepCount)
                FlowTouches(onPress: { press(at: $0, in: room) }, onTap: { tap(at: $0, in: room) },
                            onDragBegin: { awaitsDirection = isSettled }, onDrag: { moved($0, in: room) },
                            onDragEnd: { ended($0, isCancelled: $1, in: room) }, onThreeFingerDoubleTap: { exitRequests += 1 })
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("Flow player")
            .preferredColorScheme(statusScheme(in: room))
        }
        .background(.black)
        .ignoresSafeArea()
        .overlay(alignment: .top) {
            if showsExit {
                Button("Exit Prototype", systemImage: "xmark", action: onExit)
                    .buttonStyle(.glassProminent)
                    .tint(.black)
                    .controlSize(.large)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .task(id: exitRequests) { await offerExit() }
        .sensoryFeedback(.selection, trigger: toggleCount)
        .accessibilityAction(.escape, onExit)
    }

    private var isSettled: Bool { settledStep == session.stepCount }

    private var shownScreen: TreeScreen? { tree.screens.first { $0.id == session.shown } }

    private func statusScheme(in room: CGSize) -> ColorScheme {
        guard let screen = shownScreen, FlowStage.fills(tree.device(of: screen).size, in: room) else { return .dark }
        return screen.resolvedColorScheme == .dark ? .dark : .light
    }

    private func offerExit() async {
        guard exitRequests > 0 else { return }
        withAnimation(.smooth(duration: 0.3)) { showsExit = true }
        try? await Task.sleep(for: .seconds(5))
        guard !Task.isCancelled else { return }
        withAnimation(.smooth(duration: 0.3)) { showsExit = false }
    }

    private func spot(_ point: CGPoint, in room: CGSize) -> (screen: TreeScreen, point: CGPoint)? {
        guard isSettled, let screen = shownScreen else { return nil }
        return (screen, FlowStage.screenPoint(point, on: tree.device(of: screen).size, in: room))
    }

    private func target(at point: CGPoint, in room: CGSize) -> PreviewPlay.Target? {
        guard let spot = spot(point, in: room) else { return nil }
        return PreviewPlay.hit(spot.point, on: spot.screen, during: session, components: tree.components)
    }

    private func press(at point: CGPoint?, in room: CGSize) {
        let slot = point.flatMap { target(at: $0, in: room) }
            .map { PreviewPlay.LiveSlot(nodeID: $0.node.id, instanceID: $0.instanceID) }
        if session.pressed != slot { session.pressed = slot }
    }

    private func tap(at point: CGPoint, in room: CGSize) {
        guard let target = target(at: point, in: room) else { return }
        if PreviewPlay.isStateful(target.node) { toggleCount += 1 }
        var next = session
        next.pressed = nil
        session = PreviewPlay.tapping(target, in: next, screens: tree.screens)
    }

    private func chooseDrag(_ movement: FlowTouches.Movement, in room: CGSize) {
        guard awaitsDirection, hypot(movement.translation.width, movement.translation.height) >= 4 else { return }
        awaitsDirection = false
        let isSideways = abs(movement.translation.width) > abs(movement.translation.height)
        if isSideways, session.canPop, isFromLeadingEdge(movement.start, in: room), movement.translation.width > 0 {
            lift(to: PreviewPlay.goingBack(session), along: .horizontal)
        } else if isSideways, let spot = spot(movement.start, in: room),
                  let area = PreviewPlay.scrollArea(at: spot.point,
                                                    in: PreviewPlay.applyingLive(session, to: spot.screen, components: tree.components),
                                                    scrolled: session.scrolls, components: tree.components) {
            drag = .scroll(area, from: session.scrolls[area.slot] ?? 0)
        } else if !isSideways, session.presentsSheet, movement.translation.height > 0 {
            lift(to: PreviewPlay.closingModal(session), along: .vertical)
        }
    }

    private func isFromLeadingEdge(_ start: CGPoint, in room: CGSize) -> Bool {
        start.x - (room.width - length(of: .horizontal, in: room)) / 2 <= 28
    }

    private func lift(to next: PreviewPlay.Session, along axis: Axis) {
        guard FlowStage.followsFinger(next) else {
            drag = .flick(axis, to: next)
            return
        }
        var before = session
        before.pressed = nil
        drag = .carry(axis, before: before)
        held = 0
        session = next
    }

    private func moved(_ movement: FlowTouches.Movement, in room: CGSize) {
        chooseDrag(movement, in: room)
        switch drag {
        case .scroll(let area, let from):
            session.scrolls[area.slot] = scrolled(area, from: from, by: movement.translation.width, in: room)
        case .carry(let axis, _):
            let length = length(of: axis, in: room)
            held = length > 0 ? min(max(travel(movement.translation, axis) / length, 0), 1) : 0
        case .flick, nil:
            break
        }
    }

    private func ended(_ movement: FlowTouches.Movement, isCancelled: Bool, in room: CGSize) {
        let ending = drag
        drag = nil
        awaitsDirection = false
        switch ending {
        case .scroll(let area, let from):
            guard !isCancelled else { return }
            withAnimation(.smooth(duration: 0.4)) {
                session.scrolls[area.slot] = scrolled(area, from: from, by: movement.translation.width + movement.velocity.width * 0.2, in: room)
            }
        case .carry(let axis, let before):
            settle(before, finishing: !isCancelled && isFinished(movement, along: axis, in: room))
        case .flick(let axis, let next):
            if !isCancelled, isFinished(movement, along: axis, in: room) { session = next }
        case nil:
            break
        }
    }

    private func settle(_ before: PreviewPlay.Session, finishing: Bool) {
        withAnimation(.smooth(duration: 0.3)) {
            held = finishing ? 1 : 0
        } completion: {
            if !finishing { session = before }
            settledStep = finishing ? session.stepCount : before.stepCount
            held = nil
        }
    }

    private func isFinished(_ movement: FlowTouches.Movement, along axis: Axis, in room: CGSize) -> Bool {
        FlowStage.finishes(travel(movement.translation, axis), velocity: travel(movement.velocity, axis), across: length(of: axis, in: room))
    }

    private func travel(_ size: CGSize, _ axis: Axis) -> CGFloat { axis == .horizontal ? size.width : size.height }

    private func length(of axis: Axis, in room: CGSize) -> CGFloat {
        guard let screen = shownScreen else { return 0 }
        return travel(FlowStage.area(for: tree.device(of: screen).size, in: room), axis)
    }

    private func scrolled(_ area: PreviewPlay.ScrollArea, from start: CGFloat, by distance: CGFloat, in room: CGSize) -> CGFloat {
        let scale = shownScreen.map { FlowStage.fit(tree.device(of: $0).size, in: room) } ?? 1
        return min(max(start - distance / scale, 0), area.limit)
    }
}

private struct FlowStageView: View {
    let tree: TreeContent
    let session: PreviewPlay.Session
    let isSettled: Bool
    let held: CGFloat?
    let onSettled: () -> Void
    @State private var hasArrived = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                ForEach(FlowStage.planes(of: session, settled: isSettled)) { plane in
                    planeView(plane, room: proxy.size)
                        .accessibilityHidden(!plane.pages.contains { $0.id == topPageID })
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .onAppear(perform: play)
    }

    private var progress: CGFloat { held ?? (hasArrived ? 1 : 0) }

    private func play() {
        guard held == nil, !isSettled else { return }
        guard let step = session.step, FlowStage.movesOnScreen(step) else {
            onSettled()
            return
        }
        withAnimation(step.transition.curve) {
            hasArrived = true
        } completion: {
            onSettled()
        }
    }

    @ViewBuilder private func planeView(_ plane: FlowStage.Plane, room: CGSize) -> some View {
        let pages = plane.pages.compactMap { page in
            tree.screens.first { $0.id == page.screenID }.map { (page: page, screen: $0, device: tree.device(of: $0)) }
        }
        if let front = pages.last {
            let fills = FlowStage.fills(front.device.size, in: room)
            let size = FlowStage.area(for: front.device.size, in: room)
            let scale = FlowStage.fit(front.device.size, in: room)
            let corner = front.device.cornerRadius * scale
            let isSheet = plane.presentation == .sheet
            let pose = plane.path.pose(at: progress)
            ZStack {
                if isSheet {
                    Color.black.opacity(0.18 * plane.dims.pose(at: progress).opacity)
                }
                ZStack {
                    ForEach(pages, id: \.page.id) { item in
                        let shift = item.page.path.pose(at: progress)
                        FlowPageView(tree: tree, screen: item.screen, device: item.device, session: session, area: size, showsDevice: !fills)
                            .offset(x: shift.x * size.width, y: shift.y * size.height)
                            .opacity(shift.opacity)
                            .accessibilityHidden(item.page.id != topPageID)
                    }
                }
                .frame(width: size.width, height: size.height)
                .clipShape(PlaneShape(inset: isSheet ? FlowStage.sheetInset(on: front.device) * scale : 0,
                                      top: isSheet ? max(corner, 12) : fills ? 0 : corner, bottom: fills ? 0 : corner))
                .offset(x: pose.x * size.width, y: pose.y * size.height)
                .opacity(pose.opacity)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(.rect(cornerRadius: fills ? 0 : corner, style: .continuous))
        }
    }

    private var topPageID: Int? { session.layers.last?.entries.last?.id }
}

private struct PlaneShape: Shape {
    let inset: CGFloat
    let top: CGFloat
    let bottom: CGFloat

    func path(in rect: CGRect) -> SwiftUI.Path {
        let area = CGRect(x: rect.minX, y: rect.minY + inset, width: rect.width, height: max(rect.height - inset, 0))
        return UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom,
                                      topTrailingRadius: top, style: .continuous).path(in: area)
    }
}

private struct FlowPageView: View {
    @Environment(\.displayScale) private var displayScale
    let tree: TreeContent
    let screen: TreeScreen
    let device: DeviceFrame
    let session: PreviewPlay.Session
    let area: CGSize
    let showsDevice: Bool

    var body: some View {
        let scale = FlowStage.fit(device.size, in: area)
        ScreenView(screen: liveScreen, device: device, tokens: tree.settings.tokens, showsName: false, showsDevice: showsDevice,
                   components: tree.components)
            .environment(\.displayScale, displayScale * max(scale, 1))
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: device.size.width * scale, height: device.size.height * scale, alignment: .topLeading)
            .frame(width: area.width, height: area.height, alignment: .top)
            .background(showsDevice ? .clear : tree.settings.tokens.background(for: screen.resolvedColorScheme).color)
    }

    private var liveScreen: TreeScreen {
        var live = PreviewPlay.applyingLive(session, to: screen, components: tree.components)
        live.scale = 1
        return live
    }
}

private extension FlowTransition {
    var curve: SwiftUI.Animation {
        switch easing {
        case .spring: .spring(duration: duration)
        case .easeInOut: .easeInOut(duration: duration)
        case .easeOut: .easeOut(duration: duration)
        case .easeIn: .easeIn(duration: duration)
        case .linear: .linear(duration: duration)
        }
    }
}
