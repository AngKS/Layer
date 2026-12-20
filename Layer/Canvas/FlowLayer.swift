import SwiftUI

struct FlowLayer: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.canvasMode == .flow, !model.isPreviewing {
            let tree = model.store.tree
            let viewport = model.viewport
            ZStack(alignment: .topLeading) {
                FlowCanvasCatcher()
                ForEach(tree.screens) { screen in
                    startBadge(screen, tree: tree, viewport: viewport)
                    handles(on: screen, tree: tree, viewport: viewport)
                }
                connectors(tree: tree, viewport: viewport)
                if let draft = model.flowDraft, let source = draftSource(draft, tree: tree) {
                    FlowWire(connector: FlowGeometry.connector(from: viewport.viewRect(for: source), to: draft.point),
                             selected: true, dashed: true)
                }
            }
            .coordinateSpace(.named(SelectionLayer.space))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(true)
        }
    }

    private func connectors(tree: TreeContent, viewport: Viewport) -> some View {
        ForEach(FlowGeometry.links(in: tree)) { link in
            if let target = link.target {
                let connector = FlowGeometry.connector(from: viewport.viewRect(for: link.source), to: viewport.viewRect(for: target))
                let selected = model.flowLink?.nodeID == link.nodeID
                FlowWire(connector: connector, selected: selected, dashed: false)
                    .contentShape(FlowWireHit(connector: connector))
                    .onTapGesture {
                        model.selectFlowLink(AppModel.FlowLink(nodeID: link.nodeID, sourceScreenID: link.sourceScreenID))
                    }
                    .accessibilityLabel("Flow link")
                    .accessibilityAddTraits(selected ? .isSelected : [])
            } else if link.interaction.isDismiss {
                let source = viewport.viewRect(for: link.source)
                Text("Dismiss")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Theme.accent.color.opacity(model.flowLink?.nodeID == link.nodeID ? 0.95 : 0.7), in: .capsule)
                    .foregroundStyle(.white)
                    .position(x: source.maxX + 28, y: source.midY)
                    .onTapGesture {
                        model.selectFlowLink(AppModel.FlowLink(nodeID: link.nodeID, sourceScreenID: link.sourceScreenID))
                    }
            }
        }
    }

    private func handles(on screen: TreeScreen, tree: TreeContent, viewport: Viewport) -> some View {
        ForEach(FlowGeometry.tappableNodes(on: screen, components: tree.components)) { item in
            let canvas = FlowGeometry.nodeCanvasFrame(item.frame, on: screen)
            let handle = viewport.viewRect(for: FlowGeometry.handle(on: canvas))
            Circle()
                .fill(Color.blue)
                .overlay { Circle().strokeBorder(.white, lineWidth: 1.5) }
                .frame(width: max(handle.width, 14), height: max(handle.height, 14))
                .position(x: handle.midX, y: handle.midY)
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(SelectionLayer.space))
                    .onChanged { value in
                        model.flowDraft = AppModel.FlowDraft(nodeID: item.node.id, sourceScreenID: screen.id, point: value.location)
                    }
                    .onEnded { value in
                        model.flowDraft = nil
                        let canvasPoint = viewport.canvasPoint(for: value.location)
                        if let destination = model.store.treeScreen(at: canvasPoint) {
                            model.wireFlow(from: item.node.id, on: screen.id, to: destination.id)
                        } else if item.node.interaction != nil {
                            model.selectFlowLink(AppModel.FlowLink(nodeID: item.node.id, sourceScreenID: screen.id))
                        }
                    })
                .accessibilityLabel("Connect \(item.node.displayName)")
        }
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
            .position(x: frame.minX + 36, y: frame.minY - 16)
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
        return FlowGeometry.tappableNodes(on: screen, components: tree.components)
            .first { $0.node.id == draft.nodeID }
            .map { FlowGeometry.nodeCanvasFrame($0.frame, on: screen) }
    }
}

private struct FlowCanvasCatcher: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Color.clear
            .contentShape(.rect)
            .gesture(SpatialTapGesture().onEnded { event in
                let point = model.viewport.canvasPoint(for: event.location)
                if let link = hitLink(at: event.location) {
                    model.selectFlowLink(AppModel.FlowLink(nodeID: link.nodeID, sourceScreenID: link.sourceScreenID))
                    return
                }
                for screen in model.store.tree.screens {
                    let local = CGPoint(x: (point.x - screen.origin.x) / screen.scale, y: (point.y - screen.origin.y) / screen.scale)
                    if let hit = PreviewPlay.hit(local, in: screen.root, components: model.store.tree.components),
                       hit.node.interaction != nil {
                        model.selectFlowLink(AppModel.FlowLink(nodeID: hit.node.id, sourceScreenID: screen.id))
                        return
                    }
                }
                if let screen = model.store.treeScreen(at: point) {
                    model.selection = .screen(screen.id)
                    model.flowLink = nil
                    model.isInspectorOpen = true
                } else {
                    model.flowLink = nil
                    model.selection = nil
                }
            })
    }

    private func hitLink(at viewPoint: CGPoint) -> FlowGeometry.Link? {
        let tree = model.store.tree
        let viewport = model.viewport
        return FlowGeometry.links(in: tree).last { link in
            guard let target = link.target else { return false }
            let connector = FlowGeometry.connector(from: viewport.viewRect(for: link.source), to: viewport.viewRect(for: target))
            return FlowGeometry.distance(from: viewPoint, to: connector) <= 12
        }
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
        .allowsHitTesting(!dashed)
    }
}

private struct FlowWireHit: Shape {
    let connector: FlowGeometry.Connector

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: connector.start)
        path.addCurve(to: connector.end, control1: connector.control1, control2: connector.control2)
        return path.strokedPath(StrokeStyle(lineWidth: 18, lineCap: .round))
    }
}
