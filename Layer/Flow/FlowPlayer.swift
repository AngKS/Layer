import SwiftUI

struct FlowPlayer: View {
    let tree: TreeContent
    @Binding var session: PreviewPlay.Session
    var title: String?
    var onClose: (() -> Void)?
    @State private var pressed: PreviewPlay.LiveSlot?
    @State private var pressCount = 0
    @State private var flash = 0
    @State private var showsHotspots = false

    var body: some View {
        VStack(spacing: 12) {
            chrome
            FlowStageView(tree: tree, session: $session, isPressed: pressed != nil, showsHotspots: showsHotspots,
                          onTap: tapped, onEmpty: flashHotspots)
                .id(session.stepCount)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("Flow player")
        }
        .sensoryFeedback(.impact(weight: .light), trigger: pressCount)
    }

    private var chrome: some View {
        HStack {
            Button("Back") { session = PreviewPlay.goingBack(session) }
                .frame(minWidth: 44, minHeight: 44)
                .opacity(session.canGoBack ? 1 : 0)
                .disabled(!session.canGoBack)
                .accessibilityHidden(!session.canGoBack)
            Spacer()
            if let title, !title.isEmpty {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
            }
            Spacer()
            if let onClose {
                Button("Done", action: onClose)
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        .padding(.horizontal, 20)
    }

    private func tapped(_ target: PreviewPlay.Target) {
        let slot = PreviewPlay.LiveSlot(nodeID: target.node.id, instanceID: target.instanceID)
        showsHotspots = false
        pressed = slot
        pressCount += 1
        let press = pressCount
        session = PreviewPlay.tapping(target, in: session, screens: tree.screens)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(160))
            if pressCount == press { pressed = nil }
        }
    }

    private func flashHotspots() {
        showsHotspots = true
        flash += 1
        let shown = flash
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            if flash == shown { showsHotspots = false }
        }
    }
}

private struct FlowStageView: View {
    let tree: TreeContent
    @Binding var session: PreviewPlay.Session
    let isPressed: Bool
    let showsHotspots: Bool
    let onTap: (PreviewPlay.Target) -> Void
    let onEmpty: () -> Void
    @State private var hasArrived = false
    @State private var isSettled = false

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

    private func play() {
        guard let step = session.step, FlowStage.movesOnScreen(step) else {
            isSettled = true
            return
        }
        withAnimation(step.transition.curve) {
            hasArrived = true
        } completion: {
            isSettled = true
        }
    }

    @ViewBuilder private func planeView(_ plane: FlowStage.Plane, room: CGSize) -> some View {
        let pages = plane.pages.compactMap { page in
            tree.screens.first { $0.id == page.screenID }.map { (page: page, screen: $0, device: tree.device(of: $0)) }
        }
        if let front = pages.last {
            let fit = FlowStage.fit(front.device.size, in: room)
            let size = CGSize(width: front.device.size.width * fit, height: front.device.size.height * fit)
            let pose = plane.path.pose(arrived: hasArrived)
            ZStack {
                if plane.presentation == .sheet {
                    Color.black.opacity(0.18 * plane.dims.pose(arrived: hasArrived).opacity)
                        .clipShape(.rect(cornerRadius: front.device.cornerRadius * fit, style: .continuous))
                }
                ZStack {
                    ForEach(pages, id: \.page.id) { item in
                        let shift = item.page.path.pose(arrived: hasArrived)
                        FlowPageView(tree: tree, screen: item.screen, device: item.device, session: $session,
                                     isInteractive: item.page.id == topPageID, showsHotspots: showsHotspots,
                                     onTap: onTap, onEmpty: onEmpty)
                            .scaleEffect(FlowStage.fit(item.device.size, in: room))
                            .frame(width: size.width, height: size.height)
                            .offset(x: shift.x * size.width, y: shift.y * size.height)
                            .opacity(shift.opacity)
                            .accessibilityHidden(item.page.id != topPageID)
                    }
                }
                .frame(width: size.width, height: size.height)
                .clipShape(PlaneShape(inset: plane.presentation == .sheet ? FlowStage.sheetInset(on: front.device) * fit : 0,
                                      radius: front.device.cornerRadius * fit))
                .scaleEffect(isPressed ? 0.997 : 1)
                .offset(x: pose.x * size.width, y: pose.y * size.height)
                .opacity(pose.opacity)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(.rect(cornerRadius: front.device.cornerRadius * fit, style: .continuous))
        }
    }

    private var topPageID: Int? { session.layers.last?.entries.last?.id }
}

private struct PlaneShape: Shape {
    let inset: CGFloat
    let radius: CGFloat

    func path(in rect: CGRect) -> SwiftUI.Path {
        let area = CGRect(x: rect.minX, y: rect.minY + inset, width: rect.width, height: max(rect.height - inset, 0))
        let top = inset > 0 ? max(radius, 12) : radius
        return UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: radius, bottomTrailingRadius: radius,
                                      topTrailingRadius: top, style: .continuous).path(in: area)
    }
}

private struct FlowPageView: View {
    let tree: TreeContent
    let screen: TreeScreen
    let device: DeviceFrame
    @Binding var session: PreviewPlay.Session
    let isInteractive: Bool
    let showsHotspots: Bool
    let onTap: (PreviewPlay.Target) -> Void
    let onEmpty: () -> Void
    @State private var drag: DragStart?

    private struct DragStart {
        var area: PreviewPlay.ScrollArea?
        var offset: CGFloat
    }

    var body: some View {
        let live = liveScreen
        ScreenView(screen: live, device: device, tokens: tree.settings.tokens, showsName: false, components: tree.components)
            .overlay {
                if isInteractive {
                    Color.clear
                        .contentShape(.rect)
                        .gesture(SpatialTapGesture().onEnded { tap(at: $0.location, on: live) })
                        .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { dragged($0, on: live) }.onEnded(dragEnded))
                }
            }
            .overlay(alignment: .topLeading) {
                if isInteractive, showsHotspots { FlowHotspots(screen: live, components: tree.components) }
            }
            .allowsHitTesting(isInteractive)
    }

    private var liveScreen: TreeScreen {
        var live = PreviewPlay.applyingLive(session, to: screen, components: tree.components)
        live.scale = 1
        return live
    }

    private func tap(at point: CGPoint, on live: TreeScreen) {
        if let target = PreviewPlay.hit(point, in: live.root, components: tree.components) {
            onTap(target)
        } else {
            onEmpty()
        }
    }

    private func dragged(_ value: DragGesture.Value, on live: TreeScreen) {
        if drag == nil {
            let isSideways = abs(value.translation.width) > abs(value.translation.height)
            let isFromEdge = session.canPop && value.startLocation.x <= 28
            let area = isSideways && !isFromEdge
                ? PreviewPlay.scrollArea(at: value.startLocation, in: live, scrolled: session.scrolls, components: tree.components) : nil
            drag = DragStart(area: area, offset: area.map { session.scrolls[$0.slot] ?? 0 } ?? 0)
        }
        guard let drag, let area = drag.area else { return }
        session.scrolls[area.slot] = min(max(drag.offset - value.translation.width, 0), area.limit)
    }

    private func dragEnded(_ value: DragGesture.Value) {
        let ended = drag
        drag = nil
        if let ended, let area = ended.area {
            withAnimation(.smooth(duration: 0.4)) {
                session.scrolls[area.slot] = min(max(ended.offset - value.predictedEndTranslation.width, 0), area.limit)
            }
        } else if session.canPop, PreviewPlay.swipeBack(from: value.startLocation, translation: value.translation) {
            session = PreviewPlay.goingBack(session)
        } else if session.presentsSheet, PreviewPlay.swipeDown(translation: value.translation) {
            session = PreviewPlay.closingModal(session)
        }
    }
}

private struct FlowHotspots: View {
    let screen: TreeScreen
    let components: [UserComponent]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(FlowGeometry.wiredItems(on: screen, components: components)) { item in
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.blue.opacity(0.9), lineWidth: 2)
                    .background(Color.blue.opacity(0.12), in: .rect(cornerRadius: 8, style: .continuous))
                    .frame(width: item.frame.width, height: item.frame.height)
                    .offset(x: item.frame.minX, y: item.frame.minY)
            }
        }
        .allowsHitTesting(false)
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
