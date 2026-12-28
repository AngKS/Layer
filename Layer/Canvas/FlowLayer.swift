import SwiftUI

struct FlowLayer: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.canvasMode == .flow {
            let tree = model.store.tree
            let viewport = model.viewport
            ZStack(alignment: .topLeading) {
                ForEach(tree.screens) { screen in
                    startBadge(screen, tree: tree, viewport: viewport)
                }
                connectors(tree: tree, viewport: viewport)
                handle(in: tree, viewport: viewport)
                if let draft = model.flowDraft, let source = draftSource(draft, tree: tree) {
                    FlowWire(connector: FlowGeometry.connector(from: viewport.viewRect(for: source), to: draft.point),
                             selected: true, dashed: true)
                }
            }
            .coordinateSpace(.named(SelectionLayer.space))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func connectors(tree: TreeContent, viewport: Viewport) -> some View {
        ForEach(FlowGeometry.links(in: tree)) { link in
            if let target = link.target {
                let connector = FlowGeometry.connector(from: viewport.viewRect(for: link.source), to: viewport.viewRect(for: target))
                let selected = isSelected(link)
                FlowWire(connector: connector, selected: selected, dashed: false)
                    .accessibilityElement()
                    .accessibilityLabel("Flow link")
                    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { model.selectFlowLink(link) }
            } else if link.interaction.isDismiss {
                let source = viewport.viewRect(for: link.source)
                let isTight = source.height < 20
                Label("Dismiss", systemImage: "arrow.uturn.backward")
                    .labelStyle(FlowPillLabel(isTight: isTight))
                    .font(.system(size: isTight ? 8 : 11, weight: .semibold))
                    .padding(.horizontal, isTight ? 3 : 6)
                    .padding(.vertical, isTight ? 1 : 3)
                    .background(Theme.accent.color.opacity(isSelected(link) ? 0.95 : 0.7), in: .capsule)
                    .foregroundStyle(.white)
                    .fixedSize()
                    .position(x: source.maxX + (isTight ? 18 : 36), y: source.midY)
                    .onTapGesture { model.selectFlowLink(link) }
                    .accessibilityAddTraits(.isButton)
            }
        }
    }

    private func isSelected(_ link: FlowGeometry.Link) -> Bool {
        model.flowLink?.nodeID == link.nodeID && model.flowLink?.instanceID == link.instanceID
            && model.flowLink?.outerID == link.outerID
    }

    @ViewBuilder
    private func handle(in tree: TreeContent, viewport: Viewport) -> some View {
        if let link = model.flowLink, let screen = tree.screens.first(where: { $0.id == link.sourceScreenID }),
           let item = items(on: screen, tree: tree).first(where: { $0.id == link.itemID }) {
            let source = viewport.viewRect(for: FlowGeometry.nodeCanvasFrame(item.frame, on: screen))
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(Color.blue, lineWidth: 2)
                .frame(width: source.width + 6, height: source.height + 6)
                .position(x: source.midX, y: source.midY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Circle()
                .fill(Color.blue)
                .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
                .frame(width: Self.handleMark, height: Self.handleMark)
                .frame(width: SelectionLayer.handleTarget, height: SelectionLayer.handleTarget)
                .contentShape(.rect)
                .position(x: source.maxX + 3, y: source.midY)
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(SelectionLayer.space))
                    .onChanged { value in
                        model.flowDraft = draft(from: item, on: screen, at: value.location)
                    }
                    .onEnded { value in
                        model.flowDraft = nil
                        if hypot(value.translation.width, value.translation.height) < 3 {
                            let reach = hypot(value.startLocation.x - source.maxX - 3, value.startLocation.y - source.midY)
                            if reach > Self.handleMark { model.flowTapped(at: value.startLocation) }
                            return
                        }
                        guard let destination = model.store.treeScreen(at: viewport.canvasPoint(for: value.location)),
                              destination.id != screen.id else { return }
                        model.wireFlow(from: draft(from: item, on: screen, at: value.location), to: destination.id)
                    })
                .accessibilityLabel("Connect \(item.node.displayName)")
        }
    }

    private static let handleMark: CGFloat = 16

    private func draft(from item: FlowItem, on screen: TreeScreen, at point: CGPoint) -> AppModel.FlowDraft {
        AppModel.FlowDraft(nodeID: item.node.id, instanceID: item.instanceID, outerID: item.outerID, sourceScreenID: screen.id, point: point)
    }

    private func items(on screen: TreeScreen, tree: TreeContent) -> [FlowItem] {
        FlowGeometry.linkableItems(on: screen, components: tree.components)
    }

    private func startBadge(_ screen: TreeScreen, tree: TreeContent, viewport: Viewport) -> some View {
        let frame = viewport.viewRect(for: screen.canvasFrame(on: tree.device(of: screen)))
        let isStart = tree.resolvedStartScreenID == screen.id
        return Text(isStart ? "Start" : "Set Start")
            .font(.system(size: 11, weight: .bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(isStart ? Color.blue : Color.blue.opacity(0.18), in: .capsule)
            .foregroundStyle(isStart ? .white : Color.blue)
            .fixedSize()
            .frame(width: max(frame.width, 0), alignment: .trailing)
            .position(x: frame.midX, y: frame.minY - 16)
            .onTapGesture { model.setStartScreen(screen.id) }
            .gesture(DragGesture(minimumDistance: 8, coordinateSpace: .named(SelectionLayer.space)).onEnded { value in
                let canvasPoint = viewport.canvasPoint(for: value.location)
                if let destination = model.store.treeScreen(at: canvasPoint) {
                    model.setStartScreen(destination.id)
                }
            })
            .accessibilityLabel(isStart ? "Start screen \(screen.name)" : "Set \(screen.name) as start")
    }

    private func draftSource(_ draft: AppModel.FlowDraft, tree: TreeContent) -> CGRect? {
        guard let screen = tree.screens.first(where: { $0.id == draft.sourceScreenID }) else { return nil }
        return items(on: screen, tree: tree)
            .first { $0.node.id == draft.nodeID && $0.instanceID == draft.instanceID && $0.outerID == draft.outerID }
            .map { FlowGeometry.nodeCanvasFrame($0.frame, on: screen) }
    }
}

private struct FlowWire: View {
    let connector: FlowGeometry.Connector
    var selected: Bool
    var dashed: Bool

    var body: some View {
        let color = selected ? Color.blue : Color.blue.opacity(0.72)
        ZStack {
            Path { path in
                path.move(to: connector.start)
                path.addCurve(to: connector.end, control1: connector.control1, control2: connector.control2)
            }
            .stroke(color, style: StrokeStyle(lineWidth: selected ? 3 : 2, lineCap: .round, dash: dashed ? [7, 5] : []))
            Path { path in
                let arrow = FlowGeometry.arrow(at: connector.end, from: connector.control2)
                guard let first = arrow.first else { return }
                path.move(to: first)
                for point in arrow.dropFirst() { path.addLine(to: point) }
                path.closeSubpath()
            }
            .fill(color)
        }
        .allowsHitTesting(false)
    }
}

private struct FlowPillLabel: LabelStyle {
    let isTight: Bool

    func makeBody(configuration: Configuration) -> some View {
        if isTight { configuration.icon } else { configuration.title }
    }
}
